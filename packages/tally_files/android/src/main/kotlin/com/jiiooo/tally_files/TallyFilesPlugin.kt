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
import kotlin.concurrent.thread

private const val REQUEST_SAVE = 7401

/**
 * Menyimpan berkas lewat ACTION_CREATE_DOCUMENT: pengguna memilih tempatnya,
 * tanpa izin penyimpanan dan tanpa salinan di cache.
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

    override fun onAttachedToEngine(flutter: FlutterPlugin.FlutterPluginBinding) {
        context = flutter.applicationContext
        channel = MethodChannel(flutter.binaryMessenger, "tally/files")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(flutter: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "save") return result.notImplemented()
        if (pending != null) return result.error("busy", null, null)
        val activity = binding?.activity ?: return result.error("no_picker", null, null)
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

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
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
    }
}
