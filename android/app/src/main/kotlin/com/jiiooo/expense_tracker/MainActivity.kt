package com.jiiooo.expense_tracker

import android.content.ActivityNotFoundException
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        // Splash sistem dibuang tanpa pudar: frame pertama Flutter menggambar senar yang
        // sama di tempat yang sama, dan pudarnya menutupi awal animasi.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            splashScreen.setOnExitAnimationListener { it.remove() }
        }
        super.onCreate(savedInstanceState)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Panduan paket suara offline (lib/features/quick_entry/voice_guide.dart).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "tally/voice_settings")
            .setMethodCallHandler { call, result ->
                if (call.method != "open") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                // Balasan: halaman mana yang terbuka, agar langkah di layar cocok.
                result.success(
                    when {
                        open(Settings.ACTION_VOICE_INPUT_SETTINGS) -> "voice_input"
                        open(Settings.ACTION_SETTINGS) -> "settings"
                        else -> "none"
                    },
                )
            }
    }

    private fun open(action: String): Boolean = try {
        // Task terpisah: ikon Tally tetap membuka Tally, bukan halaman pengaturan.
        // CLEAR_TASK: Pengaturan yang masih terbuka di halaman lain tidak muncul lagi,
        // jadi yang tampil selalu cocok dengan langkah 1 di panduan.
        startActivity(
            Intent(action).addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK,
            ),
        )
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }
}
