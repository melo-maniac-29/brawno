package app.brawno

import android.content.Intent
import android.os.Bundle
import android.telephony.TelephonyManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var files: Files? = null
    private var online: OnlinePart? = null
    private var drive: DrivePart? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // A restored screen has had its file already.
        if (savedInstanceState == null) {
            files?.receive(intent)
            online?.receive(intent)
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        files?.receive(intent)
        online?.receive(intent)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (files?.picked(requestCode, resultCode, data) != true && drive?.answered(requestCode, data) != true) {
            super.onActivityResult(requestCode, resultCode, data)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry
            .registerViewFactory("player", PlayerViewFactory(flutterEngine.dartExecutor.binaryMessenger))
        files = Files(this, flutterEngine.dartExecutor.binaryMessenger)
        online = OnlinePart(this, flutterEngine.dartExecutor.binaryMessenger)
        drive = DrivePart(this, flutterEngine.dartExecutor.binaryMessenger)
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
