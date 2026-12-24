package app.bountytrail.bounty_trail

import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.VibrationEffect
import android.os.Vibrator
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        createAlertChannel()
        // Appelé par lib/services/vibration_service.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.bountytrail/vibration")
            .setMethodCallHandler { call, result ->
                if (call.method == "vibrate") {
                    val pattern = (call.arguments as List<*>).map { (it as Number).toLong() }.toLongArray()
                    vibrate(pattern)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        // Appelé par lib/services/device_service.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app.bountytrail/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "manufacturer" -> result.success(Build.MANUFACTURER)
                    "openLaunchSettings" -> {
                        openLaunchSettings()
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /** Canal des alertes de détresse (même identifiant que functions/distress.js). */
    private fun createAlertChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel("alerte", "Alertes de détresse", NotificationManager.IMPORTANCE_HIGH)
        channel.enableVibration(true)
        getSystemService(NotificationManager::class.java).createNotificationChannel(channel)
    }

    /** Écran « Lancement d'applications » de Huawei (son nom varie selon EMUI), sinon la fiche de l'appli. */
    private fun openLaunchSettings() {
        val manager = "com.huawei.systemmanager"
        val screens = listOf(
            "$manager.startupmgr.ui.StartupNormalAppListActivity",
            "$manager.appcontrol.activity.StartupAppControlActivity",
        )
        val intents = screens.map { Intent().setComponent(ComponentName(manager, it)) } +
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", packageName, null))
        for (intent in intents) {
            try {
                startActivity(intent)
                return
            } catch (e: Exception) {
                // Écran absent ou interdit sur ce modèle : on essaie le suivant.
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun vibrate(pattern: LongArray) {
        val vibrator = getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createWaveform(pattern, -1))
        } else {
            vibrator.vibrate(pattern, -1)
        }
    }
}
