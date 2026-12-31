package app.brawno

import android.app.Activity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** This build has no messages through Google: see online.gradle. */
@Suppress("UNUSED_PARAMETER")
class PushPart(activity: Activity, messenger: BinaryMessenger) {
    init {
        MethodChannel(messenger, "push").setMethodCallHandler { call, result ->
            if (call.method == "available") result.success(false) else result.notImplemented()
        }
    }

    fun close() {}
}
