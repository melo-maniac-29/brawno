package app.brawno

import android.app.Activity
import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger

/** This build has no online part, so no Drive backup: see online.gradle. */
@Suppress("UNUSED_PARAMETER")
class DrivePart(activity: Activity, messenger: BinaryMessenger) {
    fun answered(requestCode: Int, data: Intent?) = false
}
