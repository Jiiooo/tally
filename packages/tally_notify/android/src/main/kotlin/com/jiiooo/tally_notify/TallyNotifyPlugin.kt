package com.jiiooo.tally_notify

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry

private const val EXTRA_TARGET = "tally_open"
private const val ACTION_OPEN = "com.jiiooo.tally_notify.OPEN"
private const val REQUEST_PERMISSION = 7301
private const val POST_NOTIFICATIONS = "android.permission.POST_NOTIFICATIONS"
private const val SITE = "https://jiiooo.github.io/tally-site/"

/** Halaman yang boleh dibuka lewat notifikasi; selain ini diabaikan. */
private val TARGETS = setOf("dashboard", "transactions", "review", "settings")

/**
 * Halaman auto-start tiap pabrikan, dicoba berurutan hanya pada HP pabrikan itu.
 * Bukan API resmi: nama kelas bisa berubah antar versi, jadi semuanya usaha terbaik.
 * Transsion sudah dicoba di TECNO (Android 12).
 */
private val AUTO_START: List<Pair<List<String>, () -> Intent>> = run {
    val transsion = listOf("tecno", "infinix", "itel")
    val xiaomi = listOf("xiaomi", "redmi", "poco")
    val oppo = listOf("oppo", "realme")
    val vivo = listOf("vivo", "iqoo")
    val huawei = listOf("huawei", "honor")
    fun page(makers: List<String>, pkg: String, cls: String): Pair<List<String>, () -> Intent> =
        makers to { Intent().setComponent(ComponentName(pkg, cls)) }
    listOf(
        transsion to {
            Intent("com.cyin.himgr.applicationmanager.view.activities.AUTO_START_ACTIVITY")
                .setPackage("com.transsion.phonemaster")
        },
        page(transsion, "com.transsion.phonemaster", "com.cyin.himgr.autostart.AutoStartActivity"),
        page(
            xiaomi,
            "com.miui.securitycenter",
            "com.miui.permcenter.autostart.AutoStartManagementActivity",
        ),
        page(
            oppo,
            "com.coloros.safecenter",
            "com.coloros.safecenter.permission.startup.StartupAppListActivity",
        ),
        page(
            oppo,
            "com.coloros.safecenter",
            "com.coloros.safecenter.startupapp.StartupAppListActivity",
        ),
        page(oppo, "com.oppo.safe", "com.oppo.safe.permission.startup.StartupAppListActivity"),
        page(
            vivo,
            "com.vivo.permissionmanager",
            "com.vivo.permissionmanager.activity.BgStartUpManagerActivity",
        ),
        page(vivo, "com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.BgStartUpManager"),
        page(vivo, "com.iqoo.secure", "com.iqoo.secure.ui.phoneoptimize.AddWhiteListActivity"),
        page(
            huawei,
            "com.huawei.systemmanager",
            "com.huawei.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
        ),
        page(
            huawei,
            "com.huawei.systemmanager",
            "com.huawei.systemmanager.optimize.process.ProtectActivity",
        ),
        page(
            huawei,
            "com.hihonor.systemmanager",
            "com.hihonor.systemmanager.startupmgr.ui.StartupNormalAppListActivity",
        ),
    )
}

/**
 * Notifikasi lokal tanpa pustaka pihak ketiga, karena layar kunci butuh versi
 * publik tanpa nominal (setPublicVersion). Tidak diteruskan ke perangkat lain
 * (setLocalOnly).
 */
class TallyNotifyPlugin :
    FlutterPlugin,
    MethodChannel.MethodCallHandler,
    ActivityAware,
    PluginRegistry.NewIntentListener,
    PluginRegistry.RequestPermissionsResultListener {

    private lateinit var context: Context
    private lateinit var channel: MethodChannel
    private var binding: ActivityPluginBinding? = null
    private val activity: Activity? get() = binding?.activity
    private var launchTarget: String? = null
    private var pendingPermission: MethodChannel.Result? = null

    private val manager: NotificationManager
        get() = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    override fun onAttachedToEngine(flutter: FlutterPlugin.FlutterPluginBinding) {
        context = flutter.applicationContext
        channel = MethodChannel(flutter.binaryMessenger, "tally/notify")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(flutter: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "show" -> result.success(show(call))
            "enabled" -> result.success(manager.areNotificationsEnabled())
            "requestPermission" -> requestPermission(result)
            "cancelAll" -> {
                manager.cancelAll()
                result.success(null)
            }
            "openAppSettings" -> result.success(openAppSettings())
            "openAutoStart" -> result.success(openAutoStart())
            "appVersion" -> result.success(appVersion())
            "openWeb" -> result.success(openWeb(call.argument<String>("url")))
            "launchTarget" -> {
                result.success(launchTarget)
                launchTarget = null
            }
            else -> result.notImplemented()
        }
    }

    private fun show(call: MethodCall): Boolean {
        if (!manager.areNotificationsEnabled()) return false
        val id = call.argument<Int>("id")!!
        val channelId = call.argument<String>("channelId")!!
        val title = call.argument<String>("title")!!
        val body = call.argument<String>("body")!!
        val lines = call.argument<List<String>>("lines")!!
        val publicTitle = call.argument<String>("publicTitle")!!
        val tap = tapIntent(id, call.argument<String>("target")!!)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(
                    channelId,
                    call.argument<String>("channelName")!!,
                    NotificationManager.IMPORTANCE_DEFAULT,
                ),
            )
            // Saluran yang dimatikan pengguna tetap mati walau dibuat ulang.
            val importance = manager.getNotificationChannel(channelId)?.importance
            if (importance == NotificationManager.IMPORTANCE_NONE) return false
        }

        // Versi layar kunci tanpa nominal dan merchant. Android memakainya bila HP
        // diatur menyembunyikan isi sensitif di layar kunci.
        val public = builder(channelId, publicTitle, tap).build()
        val private = builder(channelId, title, tap)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(public)
        if (body.isNotEmpty()) private.setContentText(body)
        if (lines.isNotEmpty()) {
            val style = Notification.InboxStyle()
            lines.forEach { style.addLine(it) }
            private.setStyle(style)
        }
        manager.notify(id, private.build())
        return true
    }

    private fun builder(channelId: String, title: String, tap: PendingIntent): Notification.Builder {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        return builder
            .setSmallIcon(R.drawable.ic_stat_tally)
            .setContentTitle(title)
            .setContentIntent(tap)
            .setAutoCancel(true)
            .setLocalOnly(true)
    }

    /** Eksplisit ke activity utama aplikasi ini, dan tidak bisa diubah penerima. */
    private fun tapIntent(id: Int, target: String): PendingIntent {
        val launcher = context.packageManager.getLaunchIntentForPackage(context.packageName)!!
        val intent = Intent(ACTION_OPEN)
            .setComponent(launcher.component)
            .putExtra(EXTRA_TARGET, target)
            .addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP,
            )
        return PendingIntent.getActivity(
            context,
            id,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    /** Membaca tujuan sekali; dibuka ulang dari "Terakhir" tidak mengulanginya. */
    private fun take(intent: Intent?): String? {
        if (intent == null) return null
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return null
        val target = intent.getStringExtra(EXTRA_TARGET) ?: return null
        intent.removeExtra(EXTRA_TARGET)
        return target.takeIf { it in TARGETS }
    }

    override fun onNewIntent(intent: Intent): Boolean {
        val target = take(intent) ?: return false
        channel.invokeMethod("open", target)
        return true
    }

    private fun requestPermission(result: MethodChannel.Result) {
        val current = activity
        if (Build.VERSION.SDK_INT < 33 || current == null ||
            current.checkSelfPermission(POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED ||
            pendingPermission != null
        ) {
            result.success(manager.areNotificationsEnabled())
            return
        }
        pendingPermission = result
        current.requestPermissions(arrayOf(POST_NOTIFICATIONS), REQUEST_PERMISSION)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_PERMISSION) return false
        pendingPermission?.success(manager.areNotificationsEnabled())
        pendingPermission = null
        return true
    }

    private fun openAppSettings(): Boolean = open(
        Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", context.packageName, null),
        ),
    )

    private fun openAutoStart(): Boolean {
        val maker = "${Build.MANUFACTURER} ${Build.BRAND}".lowercase()
        return AUTO_START.any { (makers, page) -> makers.any { it in maker } && open(page()) } ||
            openAppSettings()
    }

    @Suppress("DEPRECATION")
    private fun appVersion(): Map<String, Any?> {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            info.versionCode.toLong()
        }
        return mapOf("build" to code.toInt(), "name" to info.versionName)
    }

    /**
     * Hanya halaman situs Tally, diperiksa lagi di sini walau Dart sudah memeriksa:
     * alamatnya berasal dari berkas di internet.
     */
    private fun openWeb(url: String?): Boolean {
        if (url == null || !url.startsWith(SITE) || url.contains("..")) return false
        if (url.any { it <= ' ' || it > '~' || it == '%' || it == '\\' }) return false
        val uri = Uri.parse(url)
        if (uri.scheme != "https" || uri.encodedAuthority != "jiiooo.github.io") return false
        if (uri.encodedPath?.startsWith("/tally-site/") != true) return false
        return open(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
    }

    private fun open(intent: Intent): Boolean = try {
        context.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }

    override fun onAttachedToActivity(activityBinding: ActivityPluginBinding) {
        binding = activityBinding
        activityBinding.addOnNewIntentListener(this)
        activityBinding.addRequestPermissionsResultListener(this)
        launchTarget = take(activityBinding.activity.intent) ?: launchTarget
    }

    override fun onDetachedFromActivity() {
        binding?.removeOnNewIntentListener(this)
        binding?.removeRequestPermissionsResultListener(this)
        binding = null
        pendingPermission?.success(false)
        pendingPermission = null
    }

    override fun onReattachedToActivityForConfigChanges(activityBinding: ActivityPluginBinding) =
        onAttachedToActivity(activityBinding)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()
}
