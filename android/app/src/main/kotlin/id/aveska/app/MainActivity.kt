package id.aveska.app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// local_auth shows the biometric prompt through a FragmentActivity.
class MainActivity : FlutterFragmentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        createAlertChannels()
    }

    // lib/data/platform/secure_screen.dart turns FLAG_SECURE on while a
    // private key is on screen, so it stays out of screenshots and the
    // recent-apps preview.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "id.aveska.app/screen")
            .setMethodCallHandler { call, result ->
                if (call.method != "secure") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (call.arguments == true) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                }
                result.success(null)
            }
    }

    // The watcher sends critical alerts on "critical" and everything else on
    // "default" (docs/02-kontrak-data.md). A channel must exist before a push
    // can use it; creating an existing one again changes nothing the user set.
    private fun createAlertChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(NotificationManager::class.java) ?: return
        manager.createNotificationChannel(
            NotificationChannel("critical", "Alert kritis", NotificationManager.IMPORTANCE_HIGH).apply {
                description = "VPS atau app mati. Diulang tiap 30 menit selama masih mati."
            },
        )
        manager.createNotificationChannel(
            NotificationChannel("default", "Alert lain", NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = "Peringatan resource, SSL, pesan pulih, dan notifikasi uji."
            },
        )
    }
}
