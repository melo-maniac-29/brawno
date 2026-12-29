package dev.fitapp.app

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Log
import app.talktofit.exerciseplayer.Exercise
import app.talktofit.exerciseplayer.ExerciseLibrary
import app.talktofit.exerciseplayer.ExercisePlayerView
import app.talktofit.exerciseplayer.ExerciseSex
import app.talktofit.exerciseplayer.ExerciseTheme
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMessageCodec
import io.flutter.plugin.platform.PlatformView
import io.flutter.plugin.platform.PlatformViewFactory
import java.io.File
import kotlin.concurrent.thread

class PlayerViewFactory(private val messenger: BinaryMessenger) : PlatformViewFactory(StandardMessageCodec.INSTANCE) {
    override fun create(context: Context, viewId: Int, args: Any?): PlatformView =
        PlayerPlatformView(context, MethodChannel(messenger, "player/$viewId"), args as Map<*, *>)
}

private class PlayerPlatformView(context: Context, private val channel: MethodChannel, options: Map<*, *>) : PlatformView {
    private val player = ExercisePlayerView(context)
    private val main = Handler(Looper.getMainLooper())
    private var exercise: Exercise? = null
    private var mistake = options["mistake"] as String?
    private var disposed = false

    init {
        val folder = File(options["folder"] as String)
        val id = options["exercise"] as String
        val sex = if (options["female"] as Boolean) ExerciseSex.FEMALE else ExerciseSex.MALE
        val theme = if (options["dark"] as Boolean) ExerciseTheme.DARKEST else ExerciseTheme.LIGHT
        paintBackground(theme, (options["background"] as Number).toInt())
        player.theme = theme
        player.playing = !(options["paused"] as Boolean)
        player.onReady = { report("ready", null) }
        player.onError = { report("error", it.toString()) }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "mistake" -> {
                    mistake = call.arguments as String?
                    showMistake()
                    result.success(null)
                }
                "fit" -> {
                    val to = call.arguments as Map<*, *>
                    player.queueEvent {
                        moveCamera(to)
                        main.post { result.success(null) }
                    }
                    player.requestRender()
                }
                "paused" -> {
                    player.playing = !(call.arguments as Boolean)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        // Reading the catalogue is too slow for the main thread.
        thread {
            try {
                val library = ExerciseLibrary(folder)
                val found = library.exercises().first { it.id == id }
                main.post {
                    if (!disposed) {
                        exercise = found
                        player.load(found, sex, library)
                        showMistake()
                    }
                }
            } catch (error: Exception) {
                report("error", error.toString())
            }
        }
    }

    /**
     * The player only offers fixed themes, so this overwrites the three backdrop colours of one.
     * If a new player version renames them, its own colours stay.
     */
    private fun paintBackground(theme: ExerciseTheme, color: Int) {
        try {
            for (name in listOf("halo", "middle", "edge")) {
                ExerciseTheme::class.java.getDeclaredField(name).apply { isAccessible = true }.setInt(theme, color and 0xFFFFFF)
            }
        } catch (error: ReflectiveOperationException) {
            Log.w("PlayerView", "Cannot set the background", error)
        }
    }

    /**
     * The player frames each exercise as its files say and has no way to change that, so this writes
     * into its camera: the opening view if it has to move, and the box it keeps in the picture while
     * turning, which the files often draw without the machine. Runs on the drawing thread, which owns
     * the camera. If a new player version renames a field, its own framing stays.
     */
    private fun moveCamera(to: Map<*, *>) {
        fun field(of: Any, name: String) = of.javaClass.getDeclaredField(name).apply { isAccessible = true }
        fun inner(of: Any, name: String) = field(of, name).get(of)
        try {
            val camera = inner(inner(inner(player, "stage")!!, "playback")!!, "camera")!!
            // A mistake that is shown close up is left alone; the views to go back to are not.
            val close = field(camera, "close").getBoolean(camera)
            val moved = if ("zoom" in to) listOfNotNull("first", "overview", "view".takeUnless { close }) else emptyList()
            for (name in moved) {
                val view = inner(camera, name) ?: continue
                for (key in listOf("x", "y", "z", "zoom")) {
                    field(view, key).setFloat(view, (to[key] as Number).toFloat())
                }
            }
            // The arrays belong to the clip, so the larger box is made of new ones.
            val bounds = inner(camera, "bounds") as List<*>? ?: return
            val (low, high) = bounds.map { it as FloatArray }
            val box = (to["box"] as List<*>).map { (it as Number).toFloat() }
            field(camera, "bounds").set(
                camera,
                listOf(FloatArray(3) { minOf(low[it], box[it]) }, FloatArray(3) { maxOf(high[it], box[it + 3]) }),
            )
        } catch (error: ReflectiveOperationException) {
            keptItsFraming(error)
        } catch (error: RuntimeException) {
            // A field of another type than today's. This is the drawing thread: throwing ends the app.
            keptItsFraming(error)
        }
    }

    private fun keptItsFraming(error: Exception) {
        Log.w("PlayerView", "Cannot move the camera", error)
    }

    private fun showMistake() {
        val loaded = exercise ?: return
        player.compare(loaded.mistakes.firstOrNull { it.id == mistake })
    }

    private fun report(method: String, argument: String?) {
        main.post { if (!disposed) channel.invokeMethod(method, argument) }
    }

    override fun getView() = player

    override fun dispose() {
        disposed = true
        channel.setMethodCallHandler(null)
        player.onPause()
    }
}
