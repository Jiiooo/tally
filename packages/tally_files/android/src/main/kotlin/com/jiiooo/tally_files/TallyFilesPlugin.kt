package com.jiiooo.tally_files

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.ByteArrayOutputStream
import kotlin.concurrent.thread

private const val REQUEST_SAVE = 7401
private const val REQUEST_OPEN = 7402

/** Sama dengan `maxImportBytes` di aplikasi. */
private const val MAX_OPEN_BYTES = 5 * 1024 * 1024

/** Penyedia berkas sering salah menebak jenis CSV; isinya diperiksa aplikasi. */
private val CSV_TYPES = arrayOf(
    "text/csv",
    "text/comma-separated-values",
    "text/plain",
    "application/vnd.ms-excel",
    "application/octet-stream",
)

/**
 * Menyimpan berkas lewat ACTION_CREATE_DOCUMENT dan membacanya lewat
 * ACTION_OPEN_DOCUMENT: pengguna memilih berkasnya, tanpa izin penyimpanan,
 * tanpa salinan di cache, dan tanpa akses yang disimpan.
 */
class TallyFilesPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    ActivityAware,
    PluginRegistry.ActivityResultListener {

    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private var binding: ActivityPluginBinding? = null
    private var pending: Pair<ByteArray, MethodChannel.Result>? = null
    private var opening: MethodChannel.Result? = null

    override fun onAttachedToEngine(flutter: FlutterPlugin.FlutterPluginBinding) {
        context = flutter.applicationContext
        channel = MethodChannel(flutter.binaryMessenger, "tally/files")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(flutter: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "save" && call.method != "open") return result.notImplemented()
        if (pending != null || opening != null) return result.error("busy", null, null)
        val activity = binding?.activity ?: return result.error("no_picker", null, null)
        if (call.method == "open") return pick(activity, result)
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(call.argument<String>("mimeType")!!)
            .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name")!!)
        pending = call.argument<ByteArray>("bytes")!! to result
        try {
            activity.startActivityForResult(intent, REQUEST_SAVE)
        } catch (_: ActivityNotFoundException) {
            pending = null
            result.error("no_picker", null, null)
        }
    }

    private fun pick(activity: Activity, result: MethodChannel.Result) {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .putExtra(Intent.EXTRA_MIME_TYPES, CSV_TYPES)
        opening = result
        try {
            activity.startActivityForResult(intent, REQUEST_OPEN)
        } catch (_: ActivityNotFoundException) {
            opening = null
            result.error("no_picker", null, null)
        }
    }

    /** Proses yang dibuat ulang tidak punya penunggu: berkasnya tidak dibaca. */
    private fun onPicked(resultCode: Int, data: Intent?) {
        val result = opening ?: return
        opening = null
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (uri == null) {
            result.success(null)
        } else if (uri.scheme != "content") {
            result.error("read_failed", null, null)
        } else {
            read(uri, result)
        }
    }

    private fun read(uri: Uri, result: MethodChannel.Result) {
        val main = Handler(Looper.getMainLooper())
        thread {
            var bytes: ByteArray? = null
            var error = "read_failed"
            try {
                context.contentResolver.openInputStream(uri)!!.use { input ->
                    val out = ByteArrayOutputStream()
                    val chunk = ByteArray(64 * 1024)
                    while (true) {
                        val n = input.read(chunk)
                        if (n < 0) {
                            bytes = out.toByteArray()
                            break
                        }
                        if (out.size() + n > MAX_OPEN_BYTES) {
                            error = "too_large"
                            break
                        }
                        out.write(chunk, 0, n)
                    }
                }
            } catch (_: Exception) {
                bytes = null
            }
            main.post {
                val read = bytes
                if (read != null) result.success(read) else result.error(error, null, null)
            }
        }
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode == REQUEST_OPEN) {
            onPicked(resultCode, data)
            return true
        }
        if (requestCode != REQUEST_SAVE) return false
        val current = pending
        pending = null
        val uri = if (resultCode == Activity.RESULT_OK) data?.data else null
        if (current == null) {
            // Proses dibuat ulang selagi pemilih terbuka: isinya sudah hilang,
            // jadi berkas kosong yang baru dibuat dibuang.
            if (uri != null) thread { discardIfEmpty(uri) }
        } else if (uri == null) {
            current.second.success(false)
        } else if (uri.scheme != "content") {
            // Alamat file:// bisa menunjuk ke data aplikasi ini sendiri.
            current.second.error("write_failed", null, null)
        } else {
            write(uri, current.first, current.second)
        }
        return true
    }

    private fun write(uri: Uri, bytes: ByteArray, result: MethodChannel.Result) {
        val main = Handler(Looper.getMainLooper())
        thread {
            var opened = false
            val ok = try {
                context.contentResolver.openOutputStream(uri, "wt")!!.use {
                    opened = true
                    it.write(bytes)
                }
                true
            } catch (_: Exception) {
                // Berkas setengah jadi tidak ditinggalkan. Kalau belum sempat
                // dibuka, isinya mungkin berkas lama yang dipilih untuk ditimpa.
                if (opened) discard(uri) else discardIfEmpty(uri)
                false
            }
            main.post {
                if (ok) result.success(true) else result.error("write_failed", null, null)
            }
        }
    }

    /** Pemilih bisa mengembalikan berkas lama milik user; yang berisi dibiarkan. */
    private fun discardIfEmpty(uri: Uri) {
        val size = try {
            context.contentResolver.openFileDescriptor(uri, "r")?.use { it.statSize }
        } catch (_: Exception) {
            null
        }
        if (size == 0L) discard(uri)
    }

    private fun discard(uri: Uri) {
        try {
            DocumentsContract.deleteDocument(context.contentResolver, uri)
        } catch (_: Exception) {
            // Penyedia berkas tidak mendukung hapus; tidak ada lagi yang bisa dilakukan.
        }
    }

    override fun onAttachedToActivity(activityBinding: ActivityPluginBinding) {
        binding = activityBinding
        activityBinding.addActivityResultListener(this)
    }

    /** Activity dibuat ulang: permintaan tetap menunggu hasilnya. */
    override fun onDetachedFromActivityForConfigChanges() {
        binding?.removeActivityResultListener(this)
        binding = null
    }

    override fun onReattachedToActivityForConfigChanges(activityBinding: ActivityPluginBinding) =
        onAttachedToActivity(activityBinding)

    override fun onDetachedFromActivity() {
        onDetachedFromActivityForConfigChanges()
        pending?.second?.success(false)
        pending = null
        opening?.success(null)
        opening = null
    }
}
