package app.brawno

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Handler
import android.os.Looper
import android.util.AtomicFile
import com.google.firebase.installations.FirebaseInstallations
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.io.File
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.text.SimpleDateFormat
import java.util.Calendar
import java.util.Locale

private const val CHANNEL = "others"
private const val TAG = "push"

/** Held around every check and write of [state] and what is shown: messages arrive beside "off". */
private val lock = Any()

/**
 * Takes away what is shown: the alerts from other people, which name them. With [planned] also those an
 * hour before a planned workout (lib/meet/alerts.dart).
 */
private fun takeAway(context: Context, planned: Boolean = false) {
    val manager = context.getSystemService(NotificationManager::class.java)
    for (shown in manager.activeNotifications) {
        if (shown.tag == TAG || planned && shown.notification.channelId == "meet") {
            manager.cancel(shown.tag, shown.id)
        }
    }
}

/** For which account messages are shown, and the planned workouts it last had. In no backup. */
private fun state(context: Context) = AtomicFile(File(context.noBackupFilesDir, "push.json"))

private fun readState(context: Context): JSONObject? =
    runCatching { JSONObject(String(state(context).readFully())) }.getOrNull()

private fun writeState(context: Context, value: JSONObject) {
    val file = state(context)
    val out = file.startWrite()
    try {
        out.write(value.toString().toByteArray())
        file.finishWrite(out)
    } catch (e: IOException) {
        file.failWrite(out)
    }
}

/** What Dart needs for messages through Google (lib/online/push.dart). */
class PushPart(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "push")
    private val heard: () -> Unit = { channel.invokeMethod("message", null) }

    init {
        open = heard
        channel.setMethodCallHandler { call, result ->
            try {
                synchronized(lock) {
                    when (call.method) {
                        "available" -> result.success(true)
                        "on" -> on(call.argument("account")!!, result)
                        "off" -> {
                            takeAway(activity)
                            // Never registered: nothing to take back, and Google is not to hear of this phone.
                            if (readState(activity) == null) return@synchronized result.success(null)
                            state(activity).delete()
                            // Without internet Google keeps the address; nothing is shown for it here.
                            FirebaseMessaging.getInstance().unregister()
                                .addOnCompleteListener { result.success(null) }
                        }
                        "known" -> {
                            val account = call.argument<String>("account")!!
                            val inbox = JSONObject(call.argument<String>("inbox")!!)
                            if (readState(activity)?.optString("account") == account) {
                                writeState(activity, JSONObject().put("account", account).put("known", inbox.getJSONArray("meets")))
                            }
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                }
            } catch (e: Exception) {
                result.error("phone", "The phone could not do that.", null)
            }
        }
    }

    /** Registers with Google and gives the address the service is to send to, or null. */
    private fun on(account: String, result: MethodChannel.Result) {
        val had = readState(activity)?.takeIf { it.optString("account") == account }
        // Another account now: nothing of the one before stays.
        if (had == null) takeAway(activity)
        writeState(activity, had ?: JSONObject().put("account", account))
        FirebaseMessaging.getInstance().register()
            .continueWithTask { registered ->
                registered.exception?.let { throw it }
                FirebaseInstallations.getInstance().id
            }
            .addOnCompleteListener { result.success(if (it.isSuccessful) it.result else null) }
    }

    fun close() {
        if (open === heard) open = null
    }

    companion object {
        /** Tells the app, while it is running, that something is new. */
        @Volatile
        var open: (() -> Unit)? = null
    }
}

/** A message holds only its kind (rust/api/src/push.rs). The words are made here. */
class Messages : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        val kind = message.data["kind"] ?: return
        val manager = getSystemService(NotificationManager::class.java)
        // Signed out, or signed in as somebody else since: nothing.
        val kept = readState(this) ?: return
        val account = kept.optString("account")
        val session = runCatching { read(sessionFile(this))?.let { JSONObject(it) } }.getOrNull() ?: return
        val token = session.optString("token")
        if (token.isEmpty() || session.optString("account") != account) return
        PushPart.open?.let { Handler(Looper.getMainLooper()).post(it) }
        if (!manager.areNotificationsEnabled()) return

        var inbox: JSONObject? = null
        if (kind != "trainer") {
            try {
                inbox = fetch(token)
                // The session has ended: there is nobody here to tell, and nothing of theirs stays.
                if (inbox == null) {
                    synchronized(lock) {
                        if (readState(this)?.optString("account") == account) takeAway(this, planned = true)
                    }
                    return
                }
            } catch (e: Exception) {
                // Not in time: the general sentence.
            }
        }
        val meets = inbox?.optJSONArray("meets")
        val now = System.currentTimeMillis()
        val said = runCatching {
            pushWords(kind, account, meets, kept.optJSONArray("known"), inbox?.optBoolean("more") == true, now, ::moment)
        }.getOrNull() ?: pushWords(kind, account, null, null, false, now, ::moment) ?: return
        synchronized(lock) {
            // Still the same account: fetching took a while.
            if (readState(this)?.optString("account") != account) return
            show(manager, said)
            if (meets != null) writeState(this, JSONObject().put("account", account).put("known", meets))
        }
    }

    /** The planned workouts, or null if the sign-in has ended. Throws when they do not come in time. */
    private fun fetch(token: String): JSONObject? {
        val url = URL(getString(R.string.brawno_service).trimEnd('/') + "/v1/me/inbox")
        val request = url.openConnection() as HttpURLConnection
        try {
            request.connectTimeout = 4000
            request.readTimeout = 4000
            request.instanceFollowRedirects = false
            request.setRequestProperty("Authorization", "Bearer $token")
            if (request.responseCode == 401) return null
            if (request.responseCode != 200) throw IOException("the service said no")
            return JSONObject(request.inputStream.bufferedReader().use { it.readText() })
        } finally {
            request.disconnect()
        }
    }

    /** "Today 18:30", "Friday 18:30", further off with the date. */
    private fun moment(at: Long): String {
        fun day(ms: Long) = Calendar.getInstance().apply {
            timeInMillis = ms
            set(Calendar.HOUR_OF_DAY, 12)
            set(Calendar.MINUTE, 0)
            set(Calendar.SECOND, 0)
            set(Calendar.MILLISECOND, 0)
        }.timeInMillis
        val ahead = Math.round((day(at) - day(System.currentTimeMillis())) / 86_400_000.0)
        val named = when (ahead) {
            0L -> "Today"
            1L -> "Tomorrow"
            in 2L..6L -> SimpleDateFormat("EEEE", Locale.UK).format(at)
            else -> SimpleDateFormat("d MMMM", Locale.UK).format(at)
        }
        return "$named ${SimpleDateFormat("HH:mm", Locale.UK).format(at)}"
    }

    private fun show(manager: NotificationManager, said: Said) {
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "From other people", NotificationManager.IMPORTANCE_HIGH)
                .apply { description = "Invitations, answers, changes and your trainer" },
        )
        val tap = Intent(this, MainActivity::class.java)
            .putExtra(OPEN_PAGE, said.open)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val id = said.open.hashCode()
        val notification = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_launcher_monochrome)
            .setContentTitle(said.title)
            .setContentText(said.body)
            .setStyle(Notification.BigTextStyle().bigText(said.body))
            .setContentIntent(
                PendingIntent.getActivity(this, id, tap, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE),
            )
            .setAutoCancel(true)
            .build()
        // Never the number of the rest timer's or a planned workout's own alert: the tag keeps them apart.
        manager.notify(TAG, id, notification)
    }
}
