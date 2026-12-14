package dev.raseel.lostandfound.features.cutout

import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.sqrt

/**
 * What a drawn loop goes round. The decoder is asked at points spread inside the loop, and every thing that is at least
 * half inside it is kept whole, so that several are lifted together: a group of people, or a cake and its plate. A
 * person the line runs through is not cut off at it.
 *
 * Asking is what takes the time, so a point well inside something already turned down as background is left out.
 *
 * [loop] is x and y in turn, as fractions of the photo, and [light] is how light each pixel of the photo is, 0 to 255,
 * at the size of the masks. The limits were chosen on group photos: see the comments on each.
 */
class SubjectLoop(loop: FloatArray, private val light: IntArray, private val width: Int, private val height: Int) {

    private val inside = raster(loop)

    /** A thin band just inside the line. */
    private val band: BooleanArray

    private val bandSize: Int
    private val area = inside.count { it }
    private val taken = BooleanArray(width * height)
    private val behind = BooleanArray(width * height)

    /** Where to ask the decoder, from the middle outwards, as pixels of the mask. */
    val points: List<Pair<Int, Int>>

    init {
        var left = width
        var right = 0
        var top = height
        var bottom = 0
        var sumX = 0L
        var sumY = 0L
        for (i in inside.indices) {
            if (!inside[i]) continue
            val x = i % width
            val y = i / width
            left = minOf(left, x)
            right = maxOf(right, x)
            top = minOf(top, y)
            bottom = maxOf(bottom, y)
            sumX += x
            sumY += y
        }
        val side = max(right - left, bottom - top).coerceAtLeast(1)

        val outside = distance(BooleanArray(inside.size) { !inside[it] })
        val wide = max(3, (side * BAND).toInt())
        band = BooleanArray(inside.size) { inside[it] && outside[it] <= wide }
        bandSize = band.count { it }

        val step = max(4, sqrt(area.toFloat() / GRID).toInt())
        val found = ArrayList<Pair<Int, Int>>()
        for (y in (top + step / 2) until bottom step step) {
            for (x in (left + step / 2) until right step step) if (inside[y * width + x]) found.add(x to y)
        }
        val middleX = if (area == 0) 0f else sumX.toFloat() / area
        val middleY = if (area == 0) 0f else sumY.toFloat() / area
        found.sortBy { (x, y) -> (x - middleX) * (x - middleX) + (y - middleY) * (y - middleY) }
        points = found
    }

    /** Whether something already kept covers this point, so the decoder need not be asked there. */
    fun covers(x: Int, y: Int) = taken[y * width + x]

    /** Whether this point is taken for background, from what was asked around it. */
    fun isBehind(x: Int, y: Int) = behind[y * width + x]

    /** Whether the pixel [at] has been kept. */
    fun has(at: Int) = taken[at]

    /** Whether nothing has been kept yet. */
    fun isEmpty() = taken.none { it }

    /**
     * Keeps the largest of the [masks] of the point ([x], [y]) that is a thing inside the loop. A mask is turned down when the
     * decoder is unsure of it ([scores], or an edge that moves a lot with the threshold, which is how patches of road,
     * grass and sky come out), when more than half of it lies outside the loop, or when it runs along the loop's line,
     * which is the background the loop was drawn over. One that sticks well out of the loop must also look like a
     * thing: not too big for it, and not flat, as a stretch of road or wall is. When none is kept, those along the line
     * that reach out of the loop are remembered as background. Returns whether a mask was kept.
     */
    fun offer(x: Int, y: Int, masks: List<FloatArray>, scores: FloatArray): Boolean {
        val background = ArrayList<FloatArray>()
        for (i in masks.indices.reversed()) {
            if (scores[i] < SCORE) continue
            val values = SubjectMask.smooth(masks[i], width, height)
            var size = 0
            var within = 0
            var alongLine = 0
            var sure = 0
            var possible = 0
            for (at in values.indices) {
                val value = values[at]
                if (value > -MARGIN) possible++
                if (value > MARGIN) sure++
                if (value <= 0f) continue
                size++
                if (inside[at]) within++
                if (band[at]) alongLine++
            }
            if (alongLine > ALONG_LINE * bandSize && within < MOSTLY * size) background.add(values)
            if (size < SMALLEST * area || sure < STABLE * possible) continue
            if (within < HALF * size || alongLine > ALONG_LINE * bandSize) continue
            if (within < MOSTLY * size && (size > STICKING_OUT * area || spread(values) < TEXTURE)) continue
            for (at in values.indices) if (values[at] > 0f) taken[at] = true
            return true
        }
        for (values in background) remember(values, light[y * width + x])
        return false
    }

    /**
     * Marks the inside of a background mask, away from its edges and the photo's, where something small standing in it
     * would be, and only where it is about as light as at the point that was asked.
     */
    private fun remember(mask: FloatArray, seed: Int) {
        val deep = distance(BooleanArray(mask.size) { mask[it] <= MARGIN })
        for (y in DEEP until height - DEEP) {
            for (x in DEEP until width - DEEP) {
                val at = y * width + x
                if (deep[at] > DEEP && abs(light[at] - seed) <= ALIKE) behind[at] = true
            }
        }
    }

    /** Everything kept, with the gaps inside it filled and crumbs dropped, or null when nothing was. */
    fun shape(): BooleanArray? {
        val shape = taken.copyOf()
        SubjectMask.dropSpecks(shape, width, height, (CRUMB * area).toInt())
        val size = shape.count { it }
        if (size == 0) return null
        SubjectMask.fillSmallHoles(shape, width, height, (HOLE * size).toInt())
        return shape
    }

    /** How much the lightness varies over a mask: the standard deviation, 0 for one flat tone. */
    private fun spread(mask: FloatArray): Float {
        var count = 0
        var sum = 0.0
        var squares = 0.0
        for (at in mask.indices) {
            if (mask[at] <= 0f) continue
            val value = light[at].toDouble()
            count++
            sum += value
            squares += value * value
        }
        if (count == 0) return 0f
        val mean = sum / count
        return sqrt(max(0.0, squares / count - mean * mean)).toFloat()
    }

    /** The inside of the closed line, by counting the crossings of each row. */
    private fun raster(loop: FloatArray): BooleanArray {
        val out = BooleanArray(width * height)
        val corners = loop.size / 2
        val crossings = FloatArray(corners)
        for (y in 0 until height) {
            val row = y + 0.5f
            var count = 0
            for (i in 0 until corners) {
                val j = (i + 1) % corners
                val y1 = loop[i * 2 + 1] * height
                val y2 = loop[j * 2 + 1] * height
                if ((y1 <= row) == (y2 <= row)) continue
                val x1 = loop[i * 2] * width
                val x2 = loop[j * 2] * width
                crossings[count++] = x1 + (row - y1) / (y2 - y1) * (x2 - x1)
            }
            crossings.sort(0, count)
            var i = 0
            while (i + 1 < count) {
                val start = ceil(crossings[i] - 0.5f).toInt().coerceAtLeast(0)
                val end = floor(crossings[i + 1] - 0.5f).toInt().coerceAtMost(width - 1)
                for (x in start..end) out[y * width + x] = true
                i += 2
            }
        }
        return out
    }

    /** How many steps up, down or sideways each pixel is from the nearest one in [set]. */
    private fun distance(set: BooleanArray): IntArray {
        val far = width + height
        val out = IntArray(set.size) { if (set[it]) 0 else far }
        for (y in 0 until height) {
            for (x in 0 until width) {
                val at = y * width + x
                if (x > 0) out[at] = minOf(out[at], out[at - 1] + 1)
                if (y > 0) out[at] = minOf(out[at], out[at - width] + 1)
            }
        }
        for (y in height - 1 downTo 0) {
            for (x in width - 1 downTo 0) {
                val at = y * width + x
                if (x < width - 1) out[at] = minOf(out[at], out[at + 1] + 1)
                if (y < height - 1) out[at] = minOf(out[at], out[at + width] + 1)
            }
        }
        return out
    }

    private companion object {
        /** About how many points are spread inside the loop. */
        const val GRID = 36

        /** A mask needs this predicted score, and this part of what it might cover must be sure. */
        const val SCORE = 0.75f
        const val STABLE = 0.75f

        /** How far from zero a mask value has to be to count as sure. */
        const val MARGIN = 1f

        /**
         * A point is left out this many mask pixels inside a background mask, when it is within this much of the
         * lightness asked there. Chosen on the sample photos, where it left out about a fifth of the points.
         */
        const val DEEP = 12
        const val ALIKE = 40

        /** The part of a mask that has to be inside the loop, and the part from which it is taken as it is. */
        const val HALF = 0.5f
        const val MOSTLY = 0.8f

        /**
         * A mask that sticks further out than that may be at most this part of the loop's size, and its lightness must
         * vary at least this much. On the photos tried, road measured 9, a wall 21 and people 40 to 60.
         */
        const val STICKING_OUT = 0.35f
        const val TEXTURE = 30f

        /** The part of the band along the line a mask may cover before it is taken for background. */
        const val ALONG_LINE = 0.3f

        /** A mask smaller than this part of the loop is too little to be a thing of its own. */
        const val SMALLEST = 0.01f

        /** Loose bits smaller than this part of the loop are dropped, and enclosed gaps up to this part filled. */
        const val CRUMB = 0.005f
        const val HOLE = 0.08f

        /** The width of the band, as a part of the loop's longer side. */
        const val BAND = 0.03f
    }
}
