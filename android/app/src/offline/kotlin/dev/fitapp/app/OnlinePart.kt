package dev.fitapp.app

import android.app.Activity
import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger

/** This build has no online part: see online.gradle. */
@Suppress("UNUSED_PARAMETER")
class OnlinePart(activity: Activity, messenger: BinaryMessenger) {
    fun receive(intent: Intent) {}
}
