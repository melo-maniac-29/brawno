package app.brawno

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle

/**
 * Takes a file another app sends, or a shared link, and passes it to the app, which has no screen of
 * its own here. Without this, the app would open a second time on top of the sender.
 */
class ReceiveActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val link = intent.data
        val ours = link?.scheme == "brawno" || link?.scheme == "https" && link.host == "brawno.pages.dev"
        if (intent.action == Intent.ACTION_VIEW && link != null && ours) {
            // The app reads which plan or team workout, as when it was started by the link itself.
            // Not again when picked from recent apps.
            if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY == 0) {
                startActivity(toApp(Intent.ACTION_VIEW, link))
            }
            return finish()
        }
        val uri = try {
            @Suppress("DEPRECATION")
            if (intent.action == Intent.ACTION_SEND) intent.extras?.get(Intent.EXTRA_STREAM) as? Uri else intent.data
        } catch (e: RuntimeException) {
            // Extras that cannot be unpacked.
            null
        }
        if (uri != null && uri.scheme == "content") {
            pass(uri)
        }
        finish()
    }

    /** In the app's own task, to the screen already open if there is one. */
    private fun toApp(action: String, uri: Uri) = Intent(this, MainActivity::class.java)
        .setAction(action)
        .setData(uri)
        .addFlags(
            Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP,
        )

    private fun pass(uri: Uri) {
        val open = toApp(OPEN_FILE, uri)
        try {
            // Hands our permission to read it on to the app.
            startActivity(Intent(open).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
        } catch (e: SecurityException) {
            // We were not allowed to read it: the app will say that it cannot be opened.
            startActivity(open)
        }
    }
}
