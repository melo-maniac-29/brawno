package dev.fitapp.app

import android.telephony.TelephonyManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry
            .registerViewFactory("player", PlayerViewFactory(flutterEngine.dartExecutor.binaryMessenger))
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "phone").setMethodCallHandler { call, result ->
            // Two letters, or empty without a SIM. Needs no permission.
            if (call.method == "simCountry") {
                result.success(getSystemService(TelephonyManager::class.java)?.simCountryIso)
            } else {
                result.notImplemented()
            }
        }
    }
}
