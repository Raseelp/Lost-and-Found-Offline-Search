package dev.raseel.lostandfound.features.cutout

import android.app.Activity
import android.app.ActivityManager
import android.content.ClipData
import android.content.ClipboardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import dev.raseel.lostandfound.core.log.AppLog
import dev.raseel.lostandfound.core.native.FeatureChannel
import dev.raseel.lostandfound.core.native.NativeExecutors
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Lifting an object out of a photo, in the viewer or on the screen for a shared one, and what can be done with it. */
class CutoutChannel(activity: Activity) : FeatureChannel(activity) {

    private val files by lazy { CutoutFiles(applicationContext) }
    private val cutter by lazy { SubjectCutter(applicationContext) }

    private val worker get() = NativeExecutors.cutoutExecutor

    /** The photo to read ahead, or null once its viewer has closed, so that a queued read is skipped. */
    @Volatile
    private var wanted: String? = null

    private val main = Handler(Looper.getMainLooper())

    /** Frees the models once no screen has asked for them for a while. */
    private val rest = Runnable {
        worker.execute {
            try {
                cutter.rest()
            } catch (e: Exception) {
                AppLog.w(TAG, "rest failed: ${e.message}")
            }
        }
    }

    override fun handle(call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {

            "cutoutPrepare" -> {
                call.argument<String>("uri")?.let { prepare(it) }
                result.success(true)
            }

            "cutoutLift" -> {
                main.removeCallbacks(rest)
                val uri = call.argument<String>("uri")
                val x = call.argument<Number>("x")?.toFloat()
                val y = call.argument<Number>("y")?.toFloat()
                if (uri == null || x == null || y == null) {
                    result.error("INVALID_ARGS", "uri or point missing", null)
                    return true
                }
                run(result) {
                    files.deleteOld()
                    cutter.lift(Uri.parse(uri), x, y)?.let { toMap(it) }
                }
            }

            "cutoutLiftLoop" -> {
                main.removeCallbacks(rest)
                val uri = call.argument<String>("uri")
                val points = call.argument<DoubleArray>("points")
                if (uri == null || points == null || points.size < 6) {
                    result.error("INVALID_ARGS", "uri or loop missing", null)
                    return true
                }
                val ticket = call.argument<Int>("ticket") ?: 0
                run(result) {
                    files.deleteOld()
                    val loop = FloatArray(points.size) { points[it].toFloat() }
                    cutter.liftInside(Uri.parse(uri), loop, ticket)?.let { toMap(it) }
                }
            }

            // The screen that asked for a loop lift has closed, so what is lifted next need not wait for it.
            "cutoutStop" -> {
                call.argument<Int>("ticket")?.let { cutter.stop(it) }
                result.success(true)
            }

            // Answered at once, past the cut-out thread, which is busy with the lift being asked about.
            "cutoutFound" -> {
                val found = cutter.found
                val wanted = call.argument<Int>("ticket")
                val after = call.argument<Int>("after") ?: 0
                result.success(
                    if (found == null || found.ticket != wanted || found.number <= after) null
                    else toMap(found.shown) + ("number" to found.number),
                )
            }

            "cutoutPiece" -> run(result) { cutter.piece()?.let { toMap(it) } }

            "cutoutSource" -> run(result) {
                cutter.source()?.let {
                    mapOf("uri" to it.uri, "mask" to it.mask, "width" to it.width, "height" to it.height)
                }
            }

            "cutoutPhoto", "cutoutObjectAt", "cutoutObjectsInside", "cutoutApply" -> refine(call, result)

            "cutoutSave" -> run(result) {
                withSubject { files.save(it) }
                true
            }

            "cutoutCopy" -> run(result, onUi = { address: Uri ->
                val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                clipboard.setPrimaryClip(ClipData.newUri(contentResolver, "Cut-out", address))
                true
            }) { withSubject { files.share(it) } }

            "cutoutShare" -> run(result, onUi = { address: Uri -> send(address) }) { withSubject { files.share(it) } }

            "cutoutStickerSave", "cutoutStickerShare" -> {
                val png = call.argument<ByteArray>("png")
                if (png == null) {
                    result.error("INVALID_ARGS", "picture missing", null)
                } else if (call.method == "cutoutStickerSave") {
                    run(result) {
                        files.save(png)
                        true
                    }
                } else {
                    run(result, onUi = { address: Uri -> send(address) }) {
                        files.deleteOld()
                        files.share(png)
                    }
                }
            }

            "cutoutSearchImage" -> run(result) {
                val (address, bytes) = withSubject { files.searchPicture(it) }
                mapOf("uri" to address.toString(), "bytes" to bytes)
            }

            "cutoutOpen" -> run(result) {
                val picked = call.argument<String>("uri")?.let { Uri.parse(it) }
                val picture = cutter.uprightCopy(picked ?: sharedPicture())
                try {
                    val (address, bytes) = files.keep(picture)
                    mapOf("uri" to address.toString(), "bytes" to bytes)
                } finally {
                    picture.recycle()
                }
            }

            // From the shared-picture screen: leaves it for the app, which takes the search over (cutoutTakeSearch).
            "cutoutOpenSearch" -> run(result, onUi = { found: Pair<Uri, ByteArray> ->
                pendingSearch = found
                startActivity(packageManager.getLaunchIntentForPackage(packageName))
                activity.finish()
                true
            }) { withSubject { files.searchPicture(it) } }

            "cutoutTakeSearch" -> {
                result.success(pendingSearch?.let { (address, bytes) -> mapOf("uri" to address.toString(), "bytes" to bytes) })
                pendingSearch = null
            }

            // The screen that changes a cut-out has closed, and its viewer may be gone too.
            "cutoutRest" -> {
                call.argument<String>("uri")?.let { stopReading(it) }
                restLater()
                result.success(true)
            }

            "cutoutRelease" -> {
                call.argument<String>("uri")?.let { leave(it) }
                result.success(true)
            }

            else -> return false
        }
        return true
    }

    /** The calls of the screen that changes a cut-out. */
    private fun refine(call: MethodCall, result: MethodChannel.Result) {
        main.removeCallbacks(rest)
        val uri = call.argument<String>("uri")?.let { Uri.parse(it) }
        if (uri == null) {
            result.error("INVALID_ARGS", "uri missing", null)
            return
        }
        val mask = call.argument<ByteArray>("mask")
        when (call.method) {
            "cutoutPhoto" -> run(result) { toMap(cutter.whole(uri)) }

            "cutoutObjectAt" -> {
                val x = call.argument<Number>("x")?.toFloat()
                val y = call.argument<Number>("y")?.toFloat()
                if (x == null || y == null || mask == null) {
                    result.error("INVALID_ARGS", "point or mask missing", null)
                } else {
                    val removing = call.argument<Boolean>("removing") == true
                    run(result) { cutter.objectAt(uri, x, y, mask, removing) }
                }
            }

            "cutoutObjectsInside" -> {
                val points = call.argument<DoubleArray>("points")
                if (points == null || points.size < 6) {
                    result.error("INVALID_ARGS", "loop missing", null)
                } else {
                    run(result) { cutter.objectsInside(uri, FloatArray(points.size) { points[it].toFloat() }) }
                }
            }

            "cutoutApply" -> {
                val width = call.argument<Int>("width")
                val height = call.argument<Int>("height")
                if (mask == null || width == null || height == null) {
                    result.error("INVALID_ARGS", "mask missing", null)
                } else {
                    // Cutting again needs no encoder, so it does not wait for one that is still running.
                    stopReading(uri.toString())
                    run(result) { cutter.apply(uri, mask, width, height)?.let { toMap(it) } }
                }
            }
        }
    }

    private fun send(address: Uri): Boolean {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "image/png"
            putExtra(Intent.EXTRA_STREAM, address)
            // The share sheet reads the clip to show a picture of what is shared.
            clipData = ClipData.newRawUri(null, address)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        activity.startActivity(
            Intent.createChooser(send, null)
                .putExtra(Intent.EXTRA_EXCLUDE_COMPONENTS, arrayOf(ComponentName(activity, LiftActivity::class.java))),
        )
        return true
    }

    /** The picture another app sent to this screen. Only one handed over by a content provider is opened. */
    private fun sharedPicture(): Uri {
        val intent = activity.intent
        val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            @Suppress("DEPRECATION") intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }
        if (uri?.scheme != "content") throw Exception("No picture was shared")
        return uri
    }

    /**
     * Reads [uri] before a lift asks for it, which is most of the wait: as a hold begins, or as a picture opens on the
     * screen for lifting. Not on a phone that is short of memory or saving battery, where the lift does it itself.
     */
    private fun prepare(uri: String) {
        main.removeCallbacks(rest)
        wanted = uri
        val memory = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        val power = getSystemService(Context.POWER_SERVICE) as PowerManager
        if (memory.isLowRamDevice || power.isPowerSaveMode) return
        worker.execute {
            if (wanted != uri) return@execute
            try {
                cutter.prepare(Uri.parse(uri))
            } catch (e: Exception) {
                if (wanted == uri) AppLog.w(TAG, "reading ahead failed: ${e.message}")
            } catch (e: OutOfMemoryError) {
                cutter.release()
                AppLog.w(TAG, "reading ahead ran out of memory")
            }
        }
    }

    /** The viewer of [uri] has closed. */
    private fun leave(uri: String) {
        stopReading(uri)
        worker.execute { cutter.forget(uri) }
        restLater()
    }

    /** Skips or stops the reading ahead of [uri]. */
    private fun stopReading(uri: String) {
        if (wanted == uri) wanted = null
        cutter.cancel(uri)
    }

    private fun restLater() {
        main.removeCallbacks(rest)
        main.postDelayed(rest, REST_MS)
    }

    /** Frees the models and the photo once what is queued before this has finished. */
    fun release() {
        wanted = null
        main.removeCallbacks(rest)
        worker.execute {
            try {
                cutter.release()
            } catch (e: Exception) {
                AppLog.w(TAG, "release failed: ${e.message}")
            }
        }
    }

    private fun <T> withSubject(use: (Bitmap) -> T): T {
        val bitmap = cutter.copy() ?: throw Exception("Nothing is lifted")
        try {
            return use(bitmap)
        } finally {
            bitmap.recycle()
        }
    }

    private fun toMap(shown: SubjectCutter.Shown): Map<String, Any> = mapOf(
        "pixels" to shown.pixels,
        "width" to shown.width,
        "height" to shown.height,
        "left" to shown.part.left.toDouble(),
        "top" to shown.part.top.toDouble(),
        "right" to shown.part.right.toDouble(),
        "bottom" to shown.part.bottom.toDouble(),
    )

    private fun run(result: MethodChannel.Result, work: () -> Any?) = run(result, { value: Any? -> value }, work)

    /** Does [work] on the cut-out thread, then [onUi] with what it made on the main thread, which is the answer. */
    private fun <T> run(result: MethodChannel.Result, onUi: (T) -> Any?, work: () -> T) {
        worker.execute {
            try {
                val made = work()
                runOnUiThread {
                    try {
                        result.success(onUi(made))
                    } catch (e: Exception) {
                        fail(result, e)
                    }
                }
            } catch (e: Exception) {
                runOnUiThread { fail(result, e) }
            } catch (e: OutOfMemoryError) {
                cutter.release()
                runOnUiThread { fail(result, e) }
            }
        }
    }

    private fun fail(result: MethodChannel.Result, error: Throwable) {
        AppLog.w(TAG, "${error.javaClass.simpleName}: ${error.message}")
        val code = if (error is NeedsStorage) "NEEDS_STORAGE" else "CUTOUT_FAILED"
        result.error(code, error.message, null)
    }

    private companion object {
        /** A search asked for on the shared-picture screen, which the app has not taken yet. */
        @Volatile
        var pendingSearch: Pair<Uri, ByteArray>? = null

        const val TAG = "Cutout"
        const val REST_MS = 60_000L
    }
}
