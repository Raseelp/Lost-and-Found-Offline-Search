package dev.raseel.lostandfound.features.cutout

import ai.onnxruntime.OnnxTensor
import ai.onnxruntime.OrtEnvironment
import ai.onnxruntime.OrtSession
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Rect
import android.graphics.RectF
import android.net.Uri
import android.os.SystemClock
import dev.raseel.lostandfound.core.log.AppLog
import dev.raseel.lostandfound.features.people.FaceImageLoader
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.FloatBuffer
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.roundToInt

/**
 * Cuts the object under a point out of a photo, with MobileSAM (Apache-2.0). The encoder reads the whole photo once
 * and the decoder turns a point on it into masks. Both are bundled in the app, in assets/cutout: they must not sit at
 * the top of the assets, where FaceModelStore takes every .onnx file for a face model. export_cutout/ makes them.
 *
 * The photo is decoded the right way up, as the viewer shows it, so that a point on screen is the same point here.
 *
 * The masks are made and worked on at half the size of the frame the encoder reads. They hold no more detail than
 * that, and everything after the decoder then goes through a quarter of the pixels.
 *
 * Not thread safe, apart from [cancel]: every other call comes from the one cut-out thread.
 */
class SubjectCutter(private val context: Context) {

    /**
     * The object that was cut out and where it sits as fractions of the photo. [alpha] is the mask it was cut with, over the whole photo at [maskWidth] by [maskHeight].
     */
    class Subject(
        val bitmap: Bitmap,
        val part: RectF,
        val uri: String,
        val alpha: ByteArray,
        val maskWidth: Int,
        val maskHeight: Int,
    )

    /** What a cut-out was made from, to change it later: the photo and how solid each pixel is. */
    class Source(val uri: String, val mask: ByteArray, val width: Int, val height: Int)

    /**
     * A picture to show over the photo: its pixels as premultiplied RGBA, so that nothing is spent on writing and
     * reading a PNG, and where it goes, as fractions of the photo.
     */
    class Shown(val pixels: ByteArray, val width: Int, val height: Int, val part: RectF)

    /** What the loop lift given [ticket] has found so far. [number] goes up with every find. */
    class Found(val ticket: Int, val number: Int, val shown: Shown)

    private class Masks(val values: List<FloatArray>, val scores: FloatArray)

    private class Photo(
        val uri: String,
        val bitmap: Bitmap,
        val frameWidth: Int,
        val frameHeight: Int,
        val maskWidth: Int,
        val maskHeight: Int,
        val embedding: FloatBuffer,
        val embeddingShape: LongArray,
    )

    private val env: OrtEnvironment = OrtEnvironment.getEnvironment()
    private var encoder: OrtSession? = null
    private var decoder: OrtSession? = null

    /** The photo being read ahead and the handle that stops it, so that [cancel] can reach it from another thread. */
    private var reading: Pair<String, OrtSession.RunOptions>? = null

    /** The last photo read, so that holding it again only runs the small decoder. */
    private var photo: Photo? = null

    var subject: Subject? = null
        private set

    /** Set only while a loop is being lifted. Read from the main thread, to show the finds as they come. */
    @Volatile
    var found: Found? = null
        private set
    private var finds = 0

    /** Loop lifts with a ticket up to this one have been given up on. */
    @Volatile
    private var stoppedUpTo = -1

    /** Does the slow part of a lift before there is one: loads the models and runs the encoder over [uri]. */
    fun prepare(uri: Uri) {
        decoder = session(decoder, DECODER)
        val options = OrtSession.RunOptions()
        synchronized(this) { reading = uri.toString() to options }
        try {
            read(uri, options)
        } finally {
            synchronized(this) {
                reading = null
                options.close()
            }
        }
    }

    /** Stops [prepare] for [uri] if it is running the encoder. It then throws on its own thread. */
    @Synchronized
    fun cancel(uri: String) {
        reading?.let { (running, options) -> if (running == uri) options.setTerminate(true) }
    }

    /** Gives up the loop lift that was given [ticket], from any thread. It then returns null. */
    fun stop(ticket: Int) {
        stoppedUpTo = maxOf(stoppedUpTo, ticket)
    }

    /** Lets go of [uri] and what was lifted from it, keeping the models loaded for the next photo. */
    fun forget(uri: String) {
        if (subject?.uri == uri) subject = null
        if (photo?.uri == uri) photo = null
    }

    /** The object at ([x], [y]), as fractions of the photo, or null when there is nothing to lift there. */
    fun lift(uri: Uri, x: Float, y: Float): Shown? {
        subject = null
        val started = SystemClock.elapsedRealtime()
        val read = read(uri)
        val readDone = SystemClock.elapsedRealtime()

        val masks = masks(read, x * read.frameWidth, y * read.frameHeight)
        val decoded = SystemClock.elapsedRealtime()

        val width = read.maskWidth
        val height = read.maskHeight
        val mask = SubjectMask.pick(masks.values, width, height) ?: return null
        val piece = SubjectMask.piece(mask, width, height, (x * width).toInt(), (y * height).toInt()) ?: return null
        val cut = cut(read, SubjectMask.alpha(piece, width, height))
        subject = cut
        val shown = shown(cut.bitmap, cut.part)
        AppLog.i(
            TAG,
            "lift: photo ${readDone - started} ms, decoder ${decoded - readDone} ms, " +
                "cut ${SystemClock.elapsedRealtime() - decoded} ms",
        )
        return shown
    }

    /**
     * Everything inside [loop], x and y in turn as fractions of the photo, or null when there is nothing to lift in it.
     * While it works, [found] holds what there is so far, under [ticket].
     */
    fun liftInside(uri: Uri, loop: FloatArray, ticket: Int): Shown? {
        subject = null
        val started = SystemClock.elapsedRealtime()
        val read = read(uri)
        val readDone = SystemClock.elapsedRealtime()

        val (shape, asked) = try {
            shapeInside(read, loop, { ticket <= stoppedUpTo }) { found = Found(ticket, ++finds, it) }
        } finally {
            found = null
        }
        if (shape == null) return null
        val cut = cut(read, SubjectMask.alpha(shape, read.maskWidth, read.maskHeight))
        subject = cut
        val shown = shown(cut.bitmap, cut.part)
        AppLog.i(
            TAG,
            "loop: photo ${readDone - started} ms, $asked points, " +
                "lifted in ${SystemClock.elapsedRealtime() - readDone} ms",
        )
        return shown
    }

    /** What the lifted object was made from, or null when nothing is lifted. */
    fun source(): Source? = subject?.let { Source(it.uri, it.alpha, it.maskWidth, it.maskHeight) }

    /** The whole of [uri], to show while its cut-out is changed. */
    fun whole(uri: Uri): Shown {
        val cached = photo?.takeIf { it.uri == uri.toString() }
        val bitmap = cached?.bitmap ?: decode(uri) ?: throw Exception("Cannot decode the photo")
        val shown = shown(bitmap, RectF(0f, 0f, 1f, 1f))
        if (cached == null) bitmap.recycle()
        return shown
    }

    /**
     * The thing at ([x], [y]), as fractions of the photo, as a mask, or null when there is none. When [removing],
     * the largest thing there that leaves some of [selected] is taken, so one tap cannot empty the cut-out.
     */
    fun objectAt(uri: Uri, x: Float, y: Float, selected: ByteArray, removing: Boolean): ByteArray? {
        val read = read(uri)
        val width = read.maskWidth
        val height = read.maskHeight
        val masks = masks(read, x * read.frameWidth, y * read.frameHeight)
        val mask = if (removing) {
            require(selected.size == width * height) { "The mask is not of this photo" }
            SubjectMask.extra(masks.values, selected, width, height)
        } else {
            SubjectMask.pick(masks.values, width, height)
        } ?: return null
        val piece = SubjectMask.piece(mask, width, height, (x * width).toInt(), (y * height).toInt()) ?: return null
        return bytes(SubjectMask.alpha(piece, width, height))
    }

    /** Everything inside [loop], as a mask, or null when there is nothing. */
    fun objectsInside(uri: Uri, loop: FloatArray): ByteArray? {
        val read = read(uri)
        val shape = shapeInside(read, loop).first ?: return null
        return bytes(SubjectMask.alpha(shape, read.maskWidth, read.maskHeight))
    }

    /** Cuts the object again with [mask], [width] by [height] over the photo. It is then the lifted object. */
    fun apply(uri: Uri, mask: ByteArray, width: Int, height: Int): Shown? {
        if (mask.size != width * height || mask.none { it != 0.toByte() }) return null
        val cached = photo?.takeIf { it.uri == uri.toString() }
        val bitmap = cached?.bitmap ?: decode(uri) ?: throw Exception("Cannot decode the photo")
        val alpha = IntArray(mask.size) { mask[it].toInt() and 0xFF }
        val cut = cut(uri.toString(), bitmap, alpha, width, height)
        subject = cut
        return shown(cut.bitmap, cut.part)
    }

    private fun bytes(alpha: IntArray) = ByteArray(alpha.size) { alpha[it].toByte() }

    /**
     * The shape of what [loop] goes round, and how many points the decoder was asked at. [onFind] gets the picture of
     * what has been kept each time something is.
     */
    private fun shapeInside(
        read: Photo,
        loop: FloatArray,
        stopped: () -> Boolean = { false },
        onFind: ((Shown) -> Unit)? = null,
    ): Pair<BooleanArray?, Int> {
        val width = read.maskWidth
        val height = read.maskHeight
        val colours = scaled(read.bitmap, width, height)
        val inside = SubjectLoop(loop, lightness(colours), width, height)
        val across = read.frameWidth.toFloat() / width
        val down = read.frameHeight.toFloat() / height
        var asked = 0
        fun ask(x: Int, y: Int) {
            if (stopped()) return
            val masks = masks(read, x * across, y * down)
            val kept = inside.offer(x, y, masks.values, masks.scores)
            asked++
            if (kept) onFind?.invoke(kept(inside, colours, width, height))
        }
        val later = ArrayList<Pair<Int, Int>>()
        for ((x, y) in inside.points) {
            if (inside.covers(x, y)) continue
            if (inside.isBehind(x, y)) later.add(x to y) else ask(x, y)
        }
        // Leaving points out must never be why nothing is found, as with a small boat on a lake.
        if (inside.isEmpty()) for ((x, y) in later) if (!inside.covers(x, y)) ask(x, y)
        return (if (stopped()) null else inside.shape()) to asked
    }

    /** The pixels of [bitmap] scaled to [width] by [height]. */
    private fun scaled(bitmap: Bitmap, width: Int, height: Int): IntArray {
        val small = Bitmap.createScaledBitmap(bitmap, width, height, true)
        val pixels = IntArray(width * height)
        small.getPixels(pixels, 0, width, 0, 0, width, height)
        if (small !== bitmap) small.recycle()
        return pixels
    }

    /** What [inside] has kept of the photo, over the whole of it, at the size of the masks. */
    private fun kept(inside: SubjectLoop, colours: IntArray, width: Int, height: Int): Shown {
        val pixels = ByteArray(colours.size * 4)
        for (i in colours.indices) {
            if (!inside.has(i)) continue
            val p = colours[i]
            pixels[i * 4] = (p shr 16).toByte()
            pixels[i * 4 + 1] = (p shr 8).toByte()
            pixels[i * 4 + 2] = p.toByte()
            pixels[i * 4 + 3] = -1
        }
        return Shown(pixels, width, height, RectF(0f, 0f, 1f, 1f))
    }

    /** How light each of [pixels] is, 0 to 255. */
    private fun lightness(pixels: IntArray): IntArray {
        return IntArray(pixels.size) {
            val p = pixels[it]
            ((p shr 16 and 0xFF) * 299 + (p shr 8 and 0xFF) * 587 + (p and 0xFF) * 114) / 1000
        }
    }

    /** A copy of the subject at full size. The caller recycles it. */
    fun copy(): Bitmap? = subject?.bitmap?.copy(Bitmap.Config.ARGB_8888, false)

    /** The subject as pixels, to be placed on a sticker. */
    fun piece(): Shown? {
        val bitmap = subject?.bitmap ?: return null
        return shown(bitmap, RectF(0f, 0f, 1f, 1f), PIECE)
    }

    /** [uri] decoded as the lift needs it, for a copy of a picture from another app. */
    fun uprightCopy(uri: Uri): Bitmap = decode(uri) ?: throw Exception("Cannot decode the photo")

    /** Lets go of everything, what was lifted too. */
    fun release() {
        subject = null
        rest()
    }

    /** Frees the models and the photo, which are read again when needed. What was lifted can still be saved. */
    fun rest() {
        photo = null
        encoder?.close()
        encoder = null
        decoder?.close()
        decoder = null
    }

    private fun session(current: OrtSession?, asset: String): OrtSession {
        if (current != null) return current
        val options = OrtSession.SessionOptions().apply {
            setIntraOpNumThreads(Runtime.getRuntime().availableProcessors().coerceIn(1, 4))
            setInterOpNumThreads(1)
            // Waiting threads would otherwise spin and take the processor from the screen being drawn.
            addConfigEntry("session.intra_op.allow_spinning", "0")
        }
        return env.createSession(context.assets.open(asset).use { it.readBytes() }, options)
    }

    /** Decodes [uri] and runs the encoder over it, or returns what is already there for the same photo. */
    private fun read(uri: Uri, options: OrtSession.RunOptions? = null): Photo {
        photo?.let { if (it.uri == uri.toString()) return it }
        photo = null

        val bitmap = decode(uri) ?: throw Exception("Cannot decode the photo")
        val scale = FRAME.toFloat() / maxOf(bitmap.width, bitmap.height)
        val width = (bitmap.width * scale).roundToInt().coerceIn(1, FRAME)
        val height = (bitmap.height * scale).roundToInt().coerceIn(1, FRAME)

        val frame = Bitmap.createScaledBitmap(bitmap, width, height, true)
        val pixels = IntArray(width * height)
        frame.getPixels(pixels, 0, width, 0, 0, width, height)
        if (frame !== bitmap) frame.recycle()

        val input = floats(width * height * 3)
        for (p in pixels) {
            input.put((p shr 16 and 0xFF).toFloat())
            input.put((p shr 8 and 0xFF).toFloat())
            input.put((p and 0xFF).toFloat())
        }
        input.rewind()

        val loadStarted = SystemClock.elapsedRealtime()
        val session = session(encoder, ENCODER).also { encoder = it }
        val runStarted = SystemClock.elapsedRealtime()
        val shape = longArrayOf(height.toLong(), width.toLong(), 3)
        val read = OnnxTensor.createTensor(env, input, shape).use { tensor ->
            val inputs = mapOf("input_image" to tensor)
            val output = if (options == null) session.run(inputs) else session.run(inputs, options)
            output.use { out ->
                val result = out.get(0) as OnnxTensor
                Photo(
                    uri.toString(), bitmap, width, height, (width + 1) / 2, (height + 1) / 2,
                    result.floatBuffer, result.info.shape,
                )
            }
        }
        AppLog.i(
            TAG,
            "encoder: ${bitmap.width}x${bitmap.height}, loaded in ${runStarted - loadStarted} ms, " +
                "ran in ${SystemClock.elapsedRealtime() - runStarted} ms",
        )
        photo = read
        return read
    }

    /** The decoder's masks for the point ([x], [y]) of the encoder's frame, smallest part first, at mask size. */
    private fun masks(read: Photo, x: Float, y: Float): Masks {
        val session = session(decoder, DECODER).also { decoder = it }
        val inputs = LinkedHashMap<String, OnnxTensor>()
        try {
            fun add(name: String, values: FloatBuffer, vararg shape: Long) {
                values.rewind()
                inputs[name] = OnnxTensor.createTensor(env, values, shape)
            }
            add("image_embeddings", read.embedding, *read.embeddingShape)
            // The second point, labelled -1, is the padding the exported decoder expects when no box is given.
            add("point_coords", floats(4).put(floatArrayOf(x, y, 0f, 0f)), 1, 2, 2)
            add("point_labels", floats(2).put(floatArrayOf(1f, -1f)), 1, 2)
            add("mask_input", floats(256 * 256), 1, 1, 256, 256)
            add("has_mask_input", floats(1).put(0f), 1)
            add("orig_im_size", floats(2).put(floatArrayOf(read.maskHeight.toFloat(), read.maskWidth.toFloat())), 2)

            session.run(inputs).use { out ->
                val result = out.get("masks").get() as OnnxTensor
                val all = result.floatBuffer
                val count = result.info.shape[1].toInt()
                val size = read.maskWidth * read.maskHeight
                val values = List(count) { i ->
                    FloatArray(size).also {
                        all.position(i * size)
                        all.get(it)
                    }
                }
                val scores = FloatArray(count)
                (out.get("iou_predictions").get() as OnnxTensor).floatBuffer.get(scores)
                return Masks(values, scores)
            }
        } finally {
            inputs.values.forEach { it.close() }
        }
    }

    /** Takes the object out of the photo: [alpha] is at mask size and says how solid each pixel is. */
    private fun cut(read: Photo, alpha: IntArray) =
        cut(read.uri, read.bitmap, alpha, read.maskWidth, read.maskHeight)

    private fun cut(uri: String, source: Bitmap, alpha: IntArray, width: Int, height: Int): Subject {
        var left = width
        var top = height
        var right = -1
        var bottom = -1
        for (i in alpha.indices) {
            if (alpha[i] == 0) continue
            val x = i % width
            val y = i / width
            left = minOf(left, x)
            right = maxOf(right, x)
            top = minOf(top, y)
            bottom = maxOf(bottom, y)
        }
        val box = Rect(maxOf(0, left - 1), maxOf(0, top - 1), minOf(width, right + 2), minOf(height, bottom + 2))

        val maskPixels = IntArray(box.width() * box.height())
        for (y in 0 until box.height()) {
            for (x in 0 until box.width()) {
                maskPixels[y * box.width() + x] = alpha[(box.top + y) * width + box.left + x] shl 24
            }
        }
        val mask = Bitmap.createBitmap(maskPixels, box.width(), box.height(), Bitmap.Config.ARGB_8888)

        val across = source.width.toFloat() / width
        val down = source.height.toFloat() / height
        val from = Rect(
            floor(box.left * across).toInt(),
            floor(box.top * down).toInt(),
            minOf(source.width, ceil(box.right * across).toInt()),
            minOf(source.height, ceil(box.bottom * down).toInt()),
        )
        val out = Bitmap.createBitmap(from.width(), from.height(), Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val to = RectF(
            box.left * across - from.left,
            box.top * down - from.top,
            box.right * across - from.left,
            box.bottom * down - from.top,
        )
        // Nothing is drawn where the mask does not reach: a part of a pixel left there would show as a thin line.
        canvas.clipRect(to)
        canvas.drawBitmap(source, from, Rect(0, 0, from.width(), from.height()), null)
        val keep = Paint(Paint.FILTER_BITMAP_FLAG).apply { xfermode = PorterDuffXfermode(PorterDuff.Mode.DST_IN) }
        canvas.drawBitmap(mask, null, to, keep)
        mask.recycle()

        val part = RectF(
            from.left.toFloat() / source.width,
            from.top.toFloat() / source.height,
            from.right.toFloat() / source.width,
            from.bottom.toFloat() / source.height,
        )
        return Subject(out, part, uri, bytes(alpha), width, height)
    }

    /** The pixels of [bitmap] for the screen, scaled down when it is bigger than any phone needs. */
    private fun shown(bitmap: Bitmap, part: RectF, limit: Int = SHOWN): Shown {
        val longest = maxOf(bitmap.width, bitmap.height)
        val small = if (longest <= limit) bitmap else Bitmap.createScaledBitmap(
            bitmap,
            (bitmap.width * limit / longest).coerceAtLeast(1),
            (bitmap.height * limit / longest).coerceAtLeast(1),
            true,
        )
        val pixels = ByteBuffer.allocate(small.width * small.height * 4)
        small.copyPixelsToBuffer(pixels)
        val result = Shown(pixels.array(), small.width, small.height, part)
        if (small !== bitmap) small.recycle()
        return result
    }

    private fun decode(uri: Uri): Bitmap? = decodeStored(uri)?.let {
        FaceImageLoader.upright(it, FaceImageLoader.turnLeft(context.contentResolver, uri))
    }

    private fun decodeStored(uri: Uri): Bitmap? {
        val resolver = context.contentResolver
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        val boundsStream = resolver.openInputStream(uri) ?: return null
        boundsStream.use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        val longest = maxOf(bounds.outWidth, bounds.outHeight)
        while (longest / (sample * 2) >= DECODE) sample *= 2
        val options = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val decoded = resolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) } ?: return null
        val side = maxOf(decoded.width, decoded.height)
        if (side <= DECODE) return decoded
        val scaled = Bitmap.createScaledBitmap(
            decoded,
            (decoded.width * DECODE / side).coerceAtLeast(1),
            (decoded.height * DECODE / side).coerceAtLeast(1),
            true,
        )
        if (scaled !== decoded) decoded.recycle()
        return scaled
    }

    private fun floats(count: Int): FloatBuffer =
        ByteBuffer.allocateDirect(count * 4).order(ByteOrder.nativeOrder()).asFloatBuffer()

    private companion object {
        const val TAG = "Cutout"
        const val ENCODER = "cutout/mobilesam_encoder.onnx"
        const val DECODER = "cutout/mobilesam_decoder.onnx"

        /** The longest side the encoder reads. */
        const val FRAME = 1024

        /** The longest side the photo is decoded at, which is the most a cut-out can be. */
        const val DECODE = 2048

        /** The longest side of the picture sent to the screen. */
        const val SHOWN = 1280

        /** The longest side of an object placed on a sticker, which is several objects held at once. */
        const val PIECE = 1024
    }
}
