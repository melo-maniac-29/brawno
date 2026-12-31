package app.brawno

import android.accounts.Account
import android.app.Activity
import android.content.Intent
import android.os.Build
import android.provider.Settings
import com.google.android.gms.auth.GoogleAuthUtil
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.common.api.CommonStatusCodes
import com.google.android.gms.common.api.Scope
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlin.concurrent.thread

private const val ASK = 4712

/** The app's own hidden folder in the person's Drive, and nothing else there. */
private const val FOLDER = "https://www.googleapis.com/auth/drive.appdata"

private const val NO = "Google Drive did not work on this phone."

/**
 * What the Drive backup needs of the phone (lib/progress/drive_phone.dart). The token Google gives is
 * handed to Dart, which keeps it in memory only.
 */
class DrivePart(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "drive")
    private val client by lazy { Identity.getAuthorizationClient(activity) }

    /** The answer owed while Google's question is open. */
    private var asking: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "available" -> result.success(
                        GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(activity) ==
                            ConnectionResult.SUCCESS,
                    )
                    "token" -> token(call.argument("ask")!!, call.argument("account"), call.argument("choose")!!, result)
                    "forget" -> forget(call.argument("token")!!, result)
                    "name" -> result.success(
                        Settings.Global.getString(activity.contentResolver, Settings.Global.DEVICE_NAME)
                            ?: Build.MODEL,
                    )
                    // Android copies nothing here to another phone.
                    "folder" -> result.success(activity.noBackupFilesDir.path)
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                // Never the exception's own words: they could hold what was asked with.
                result.error("phone", "The phone could not do that.", null)
            }
        }
    }

    /**
     * A token for the account with the address [account], or with [choose] for the one the person picks.
     * Without either, Google takes the account the phone last signed in with.
     */
    private fun token(ask: Boolean, account: String?, choose: Boolean, result: MethodChannel.Result) {
        val request = AuthorizationRequest.builder().setRequestedScopes(listOf(Scope(FOLDER)))
        if (account != null) request.setAccount(Account(account, "com.google"))
        if (choose) request.setPrompt(AuthorizationRequest.Prompt.SELECT_ACCOUNT)
        client.authorize(request.build())
            .addOnSuccessListener { answer ->
                val question = answer.pendingIntent
                if (!answer.hasResolution() || question == null) {
                    result.success(answer.accessToken)
                } else if (!ask || asking != null) {
                    result.success(null)
                } else {
                    asking = result
                    try {
                        activity.startIntentSenderForResult(question.intentSender, ASK, null, 0, 0, 0)
                    } catch (e: Exception) {
                        asking = null
                        failed(result, e)
                    }
                }
            }
            .addOnFailureListener { failed(result, it) }
    }

    /** Without a connection Dart says so in its own words; anything else names Google's code. */
    private fun failed(result: MethodChannel.Result, error: Exception) {
        when (val code = (error as? ApiException)?.statusCode) {
            CommonStatusCodes.NETWORK_ERROR -> result.error("offline", null, null)
            null -> result.error("google", NO, null)
            else -> result.error("google", "Google did not let Brawno in (error $code).", null)
        }
    }

    /** True if this was the answer to Google's question. */
    fun answered(requestCode: Int, data: Intent?): Boolean {
        if (requestCode != ASK) return false
        val result = asking ?: return true
        asking = null
        // Backed out of, with nothing said.
        if (data == null) {
            result.success(null)
            return true
        }
        try {
            result.success(client.getAuthorizationResultFromIntent(data).accessToken)
        } catch (e: ApiException) {
            // Closed, or no. Anything else, as a wrong setup, is said.
            if (e.statusCode == CommonStatusCodes.CANCELED) result.success(null) else failed(result, e)
        }
        return true
    }

    /** Google keeps tokens for a while, also ones it no longer takes. */
    private fun forget(token: String, result: MethodChannel.Result) {
        val context = activity.applicationContext
        thread {
            runCatching { GoogleAuthUtil.clearToken(context, token) }
            activity.runOnUiThread { result.success(null) }
        }
    }
}
