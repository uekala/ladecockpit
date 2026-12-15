package io.github.uekala.ladecockpit

import android.content.Context
import android.content.Intent
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// FlutterFragmentActivity für die App-Sperre (Fingerabdruck, Gesicht, PIN); der Kanal ladecockpit/widget
// nimmt die Werte für das Homescreen-Widget entgegen (lib/home_widget_bridge.dart), ladecockpit/mitteilungen
// steuert die eigenen Benachrichtigungen (android_notices/Mitteilungen.kt).
class MainActivity : FlutterFragmentActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        Mitteilungen.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ladecockpit/widget").setMethodCallHandler { call, result ->
            if (call.method != "update") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val values = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
            val editor = getSharedPreferences(LadecockpitWidget.PREFS, Context.MODE_PRIVATE).edit().clear()
            for ((key, value) in values) {
                if (key is String && value != null) editor.putString(key, value.toString())
            }
            editor.apply()
            LadecockpitWidget.refresh(this)
            result.success(true)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        Mitteilungen.permissionAnswered(requestCode, grantResults)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        Mitteilungen.opened(intent)
    }
}
