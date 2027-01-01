package app.brawno

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.CancellationSignal
import android.provider.Settings
import androidx.credentials.ClearCredentialStateRequest
import androidx.credentials.CredentialManager
import androidx.credentials.CredentialManagerCallback
import androidx.credentials.CustomCredential
import androidx.credentials.GetCredentialRequest
import androidx.credentials.GetCredentialResponse
import androidx.credentials.exceptions.ClearCredentialException
import androidx.credentials.exceptions.GetCredentialCancellationException
import androidx.credentials.exceptions.GetCredentialException
import androidx.credentials.exceptions.GetCredentialProviderConfigurationException
import androidx.credentials.exceptions.GetCredentialUnsupportedException
import androidx.credentials.exceptions.NoCredentialException
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.libraries.identity.googleid.GetSignInWithGoogleOption
import com.google.android.libraries.identity.googleid.GoogleIdTokenCredential
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import javax.crypto.Cipher

/** What the online part needs of the phone: Google sign-in, keeping the session, and links. */
class OnlinePart(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "online")
    private val credentials by lazy { CredentialManager.create(activity) }

    /** Encrypted, and in the folder Android never backs up or moves to another phone. */
    private val kept = sessionFile(activity)

    /** The plan of a shared link that Dart has not asked for yet. */
    private var link: String? = null

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "signIn" -> signIn(call.argument("clientId")!!, call.argument("nonce")!!, result)
                    "forget" -> forget(result)
                    "addAccount" -> {
                        activity.startActivity(
                            Intent(Settings.ACTION_ADD_ACCOUNT).putExtra(Settings.EXTRA_ACCOUNT_TYPES, arrayOf("com.google")),
                        )
                        result.success(null)
                    }
                    "read" -> result.success(read(kept))
                    "write" -> {
                        write(call.argument("text")!!)
                        result.success(null)
                    }
                    "delete" -> {
                        kept.delete()
                        result.success(null)
                    }
                    "shareText" -> {
                        val send = Intent(Intent.ACTION_SEND).setType("text/plain")
                            .putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                        activity.startActivity(Intent.createChooser(send, null))
                        result.success(null)
                    }
                    "open" -> open(call.argument("url")!!, result)
                    "takeLink" -> {
                        result.success(link)
                        link = null
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                // Never the message of the exception: it could hold what was being kept.
                result.error("phone", "The phone could not do that.", null)
            }
        }
    }

    /**
     * Keeps what a link to a plan, a team workout, a planned one, a trainer's invitation or a profile names:
     * `brawno://` links, and the addresses of a profile and a planned workout on the website. Dart checks it.
     */
    fun receive(intent: Intent) {
        // A tapped message names one of the app's own pages (PushPart).
        intent.getStringExtra(OPEN_PAGE)?.let { page ->
            if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0 || !page.matches(PAGES)) return
            intent.removeExtra(OPEN_PAGE)
            link = page
            channel.invokeMethod("link", null)
            return
        }
        val data = intent.data ?: return
        val web = data.scheme == "https" && data.host == "brawno.pages.dev"
        if (intent.action != Intent.ACTION_VIEW || (data.scheme != "brawno" && !web)) return
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        val path = data.pathSegments
        link = if (web) {
            if (path.size != 2 || (path[0] != "u" && path[0] != "w")) return
            // After "#" a profile's link may carry a friend code, which never went to the website. The app
            // checks its shape; it is handed over once and written nowhere.
            val code = data.encodedFragment?.takeIf { path[0] == "u" && it.isNotEmpty() }
            "${path[0]}/${path[1]}" + (code?.let { "#$it" } ?: "")
        } else {
            when (data.host) {
                "plan" -> data.lastPathSegment
                "join" -> "join/${data.lastPathSegment}"
                "coach" -> "coach/${data.lastPathSegment}"
                "u" -> data.lastPathSegment?.let { "u/$it" } ?: return
                "w" -> data.lastPathSegment?.let { "w/$it" } ?: return
                else -> return
            }
        }
        channel.invokeMethod("link", null)
    }

    /** The codes Dart tells apart: `no_account` and `no_google`; everything else is `google`. */
    private fun signIn(clientId: String, nonce: String, result: MethodChannel.Result) {
        val services = GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(activity)
        if (services == ConnectionResult.SERVICE_MISSING || services == ConnectionResult.SERVICE_INVALID) {
            result.error("no_google", "This phone cannot sign in with Google.", null)
            return
        }
        val request = GetCredentialRequest.Builder()
            .addCredentialOption(GetSignInWithGoogleOption.Builder(clientId).setNonce(nonce).build())
            .build()
        credentials.getCredentialAsync(
            activity,
            request,
            CancellationSignal(),
            activity.mainExecutor,
            object : CredentialManagerCallback<GetCredentialResponse, GetCredentialException> {
                override fun onResult(response: GetCredentialResponse) {
                    val credential = response.credential
                    val token = if (credential is CustomCredential &&
                        credential.type == GoogleIdTokenCredential.TYPE_GOOGLE_ID_TOKEN_CREDENTIAL
                    ) {
                        runCatching { GoogleIdTokenCredential.createFrom(credential.data).idToken }.getOrNull()
                    } else {
                        null
                    }
                    if (token == null) {
                        result.error("google", "Google sign-in gave no answer we know. Update the app.", null)
                    } else {
                        result.success(token)
                    }
                }

                override fun onError(e: GetCredentialException) {
                    when (e) {
                        is GetCredentialCancellationException -> result.success(null)
                        is NoCredentialException ->
                            result.error("no_account", "Add a Google account to this phone, then try again.", null)
                        is GetCredentialProviderConfigurationException, is GetCredentialUnsupportedException ->
                            result.error("no_google", "This phone cannot sign in with Google.", null)
                        else -> result.error("google", "Google sign-in did not work on this phone.", null)
                    }
                }
            },
        )
    }

    private fun forget(result: MethodChannel.Result) {
        credentials.clearCredentialStateAsync(
            ClearCredentialStateRequest(),
            CancellationSignal(),
            activity.mainExecutor,
            object : CredentialManagerCallback<Void?, ClearCredentialException> {
                override fun onResult(response: Void?) = result.success(null)

                override fun onError(e: ClearCredentialException) = result.success(null)
            },
        )
    }

    /** Only https, in the browser. */
    private fun open(url: String, result: MethodChannel.Result) {
        val uri = Uri.parse(url)
        if (uri.scheme != "https") return result.error("phone", "Only https links are opened.", null)
        try {
            activity.startActivity(Intent(Intent.ACTION_VIEW, uri).addCategory(Intent.CATEGORY_BROWSABLE))
            result.success(null)
        } catch (e: ActivityNotFoundException) {
            result.error("phone", "No app on this phone opens links.", null)
        }
    }

    private fun write(text: String) {
        val cipher = Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, key()) }
        val sealed = cipher.iv + cipher.doFinal(text.toByteArray())
        val out = kept.startWrite()
        try {
            out.write(sealed)
            kept.finishWrite(out)
        } catch (e: Exception) {
            kept.failWrite(out)
            throw e
        }
    }
}
