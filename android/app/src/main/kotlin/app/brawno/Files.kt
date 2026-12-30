package app.brawno

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ComponentName
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.ImageDecoder
import android.net.Uri
import androidx.core.content.FileProvider
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import kotlin.concurrent.thread

/** The action under which [ReceiveActivity] passes a file on to the app. */
const val OPEN_FILE = "app.brawno.OPEN_FILE"
private const val PICK = 4711
/** The longest side of a photo that is put on a picture 1080 wide and up to 1920 high. */
private const val LONGEST = 2160

/**
 * Files in and out: the share sheet, the system's file picker and files from other apps.
 * A file from outside is never trusted: only content addresses, a text read up to a limit, a photo decoded small.
 */
class Files(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "files")

    /** A file from another app that Dart has not asked for yet. */
    private var received: Uri? = null

    /** The answer the file picker owes, how large the file may be, and whether it is a photo. */
    private var picking: Triple<MethodChannel.Result, Int, Boolean>? = null

    init {
        channel.setMethodCallHandler { call, result ->
            val maxBytes = call.argument<Number>("maxBytes")?.toInt() ?: 0
            when (call.method) {
                "share" -> share(call.argument<String>("name")!!, call.argument<String>("text")!!, result)
                "sharePicture" -> sharePicture(
                    call.argument<String>("name")!!,
                    call.argument<ByteArray>("png")!!,
                    result,
                )
                "open" -> pick(maxBytes, result)
                "photo" -> pick(0, result, photo = true)
                "takeReceived" -> {
                    val uri = received
                    received = null
                    if (uri == null) result.success(null) else read(uri, maxBytes, result)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** Keeps the file an intent brings, if it brings one. */
    fun receive(intent: Intent) {
        // Coming back from the list of recent apps must not open the file again.
        if (intent.action != OPEN_FILE || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        received = intent.data ?: return
        channel.invokeMethod("received", null)
    }

    private fun share(name: String, text: String, result: MethodChannel.Result) =
        hand(name, null, result) { writeText(text) }

    // A fixed title: nothing of the person's training is written beside the picture.
    private fun sharePicture(name: String, png: ByteArray, result: MethodChannel.Result) =
        hand(name, "A picture from Brawno", result) { writeBytes(png) }

    /** Written off the main thread, as a backup can be large. Only the latest file is kept. */
    private fun hand(name: String, title: String?, result: MethodChannel.Result, write: File.() -> Unit) {
        thread {
            var file: File? = null
            var wrong: Exception? = null
            try {
                val folder = File(activity.cacheDir, "shared")
                folder.deleteRecursively()
                folder.mkdirs()
                file = File(folder, File(name).name).apply(write)
            } catch (e: Exception) {
                wrong = e
            }
            activity.runOnUiThread {
                try {
                    send(file ?: throw wrong!!, title)
                    result.success(null)
                } catch (e: Exception) {
                    result.error("share", "The file could not be shared", e.toString())
                }
            }
        }
    }

    /** Opens the share sheet for a file in the folder that may be handed out. */
    private fun send(file: File, title: String?) {
        val uri = FileProvider.getUriForFile(activity, "${activity.packageName}.files", file)
        val type = when (file.extension) {
            "json" -> "application/json"
            "csv" -> "text/csv"
            "png" -> "image/png"
            else -> "application/octet-stream"
        }
        val send = Intent(Intent.ACTION_SEND)
            .setType(type)
            .putExtra(Intent.EXTRA_STREAM, uri)
            .putExtra(Intent.EXTRA_TITLE, title ?: file.name)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        // The share sheet shows the file, with this as its name.
        send.clipData = ClipData.newUri(activity.contentResolver, title ?: file.name, uri)
        val chooser = Intent.createChooser(send, null)
            .putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, arrayOf(ComponentName(activity, ReceiveActivity::class.java)))
        activity.startActivity(chooser)
    }

    private fun pick(maxBytes: Int, result: MethodChannel.Result, photo: Boolean = false) {
        if (picking != null) return result.success(null)
        // Chats and file managers often do not know that a plan is JSON.
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(if (photo) "image/*" else "*/*")
        if (!photo) {
            intent.putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "text/plain", "application/octet-stream"))
        }
        picking = Triple(result, maxBytes, photo)
        try {
            activity.startActivityForResult(intent, PICK)
        } catch (e: ActivityNotFoundException) {
            picking = null
            result.error("open", "This phone has no file picker", null)
        }
    }

    /** True if this was the answer of the file picker. */
    fun picked(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != PICK) return false
        val (result, maxBytes, photo) = picking ?: return true
        picking = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) result.success(null) else read(uri, maxBytes, result, photo)
        return true
    }

    /** Off the main thread, as the file may come over the network. */
    private fun read(uri: Uri, maxBytes: Int, result: MethodChannel.Result, photo: Boolean = false) {
        thread {
            var read: Any? = null
            var wrong = "The file could not be opened"
            try {
                // Not file addresses: one could point at this app's own data.
                require(uri.scheme == "content")
                read = if (photo) smallPhoto(uri) else text(uri, maxBytes)
                if (read == null) wrong = "This file is too large"
            } catch (e: CharacterCodingException) {
                wrong = "This file is not text"
            } catch (e: ImageDecoder.DecodeException) {
                wrong = "That picture could not be opened"
            } catch (e: Exception) {
                // Another app's file can fail in any way; the plain words above say enough.
            } catch (e: OutOfMemoryError) {
                wrong = "This file is too large"
            }
            activity.runOnUiThread {
                // Handing it over copies it once more.
                try {
                    if (read != null) result.success(read) else result.error("read", wrong, null)
                } catch (e: OutOfMemoryError) {
                    result.error("read", "This file is too large", null)
                }
            }
        }
    }

    /** The text of the file, or null if it is larger than allowed. */
    private fun text(uri: Uri, maxBytes: Int): String? {
        val bytes = ByteArrayOutputStream()
        activity.contentResolver.openInputStream(uri)!!.use { input ->
            val part = ByteArray(8192)
            // One byte more than allowed shows that the file is too large.
            while (bytes.size() <= maxBytes) {
                val read = input.read(part, 0, minOf(part.size, maxBytes + 1 - bytes.size()))
                if (read < 0) break
                bytes.write(part, 0, read)
            }
        }
        if (bytes.size() > maxBytes) return null
        return Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes.toByteArray()))
            .toString().removePrefix("\uFEFF")
    }

    /**
     * The first frame of a picture, the right way up and no larger than a shared picture needs,
     * written anew: what the file said about place, date or camera is not in it.
     */
    private fun smallPhoto(uri: Uri): ByteArray {
        val source = ImageDecoder.createSource(activity.contentResolver, uri)
        val bitmap = ImageDecoder.decodeBitmap(source) { decoder, info, _ ->
            decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
            val longest = maxOf(info.size.width, info.size.height)
            if (longest > LONGEST) {
                decoder.setTargetSize(
                    maxOf(1, info.size.width * LONGEST / longest),
                    maxOf(1, info.size.height * LONGEST / longest),
                )
            }
        }
        val bytes = ByteArrayOutputStream()
        check(bitmap.compress(Bitmap.CompressFormat.JPEG, 92, bytes))
        bitmap.recycle()
        return bytes.toByteArray()
    }
}
