package dev.raseel.lostandfound.features.cutout

/**
 * Turns the decoder's masks into the shape that is cut out. A mask is one value for each pixel, row after row, above
 * zero inside the object.
 */
object SubjectMask {

    /** A shape smaller than this part of the photo is a speck and not worth lifting. */
    private const val SMALLEST = 0.003f

    /** A mask over more of the photo than this is the whole scene. */
    private const val WHOLE_SCENE = 0.9f

    /** Above this cover, a mask that also runs along most of the photo's edge is the background. */
    private const val BIG = 0.6f

    /** A mask over more of the top row than this is the sky or the backdrop. */
    private const val TOP_ROW = 0.85f

    /** A tap that would take out more of the cut-out than this is read as meaning something smaller. */
    private const val MOST_REMOVED = 0.85f

    /** Holes smaller than this part of the shape are noise in the mask and are filled. */
    private const val SMALL_HOLE = 0.02f

    /**
     * Chooses among the decoder's [masks], which go from the smallest part to the largest, and returns the chosen one
     * smoothed, or null when none of them is an object. The largest is tried first, so the whole thing is lifted and
     * not one part of it.
     */
    fun pick(masks: List<FloatArray>, width: Int, height: Int): FloatArray? {
        for (i in masks.indices.reversed()) {
            val mask = smooth(masks[i], width, height)
            if (isObject(mask, width, height)) return mask
        }
        return null
    }

    /**
     * Of the decoder's [masks] at a point that is to be taken out, the largest that still leaves a good part of
     * [selected], and otherwise the smallest.
     */
    fun extra(masks: List<FloatArray>, selected: ByteArray, width: Int, height: Int): FloatArray? {
        var kept = 0
        for (v in selected) if (v.toInt() and 0xFF > 127) kept++
        for (i in masks.indices.reversed()) {
            val mask = smooth(masks[i], width, height)
            var taken = 0
            for (at in mask.indices) if (mask[at] > 0f && (selected[at].toInt() and 0xFF) > 127) taken++
            if (taken <= MOST_REMOVED * kept || i == 0) return mask
        }
        return null
    }

    private fun isObject(mask: FloatArray, width: Int, height: Int): Boolean {
        var inside = 0
        for (v in mask) if (v > 0f) inside++
        val cover = inside.toFloat() / mask.size
        if (cover < SMALLEST || cover > WHOLE_SCENE) return false

        var top = 0
        var bottom = 0
        for (x in 0 until width) {
            if (mask[x] > 0f) top++
            if (mask[(height - 1) * width + x] > 0f) bottom++
        }
        if (top > TOP_ROW * width) return false
        if (cover <= BIG) return true

        var sides = 0
        for (y in 0 until height) {
            if (mask[y * width] > 0f) sides++
            if (mask[y * width + width - 1] > 0f) sides++
        }
        return (top + bottom + sides) * 2 <= 2 * (width + height)
    }

    /** The mean of each pixel and its eight neighbours, which removes the checker pattern of unsure areas. */
    fun smooth(values: FloatArray, width: Int, height: Int): FloatArray {
        val across = FloatArray(values.size)
        for (y in 0 until height) {
            val row = y * width
            for (x in 0 until width) {
                val left = values[row + if (x > 0) x - 1 else 0]
                val right = values[row + if (x < width - 1) x + 1 else x]
                across[row + x] = left + values[row + x] + right
            }
        }
        val out = FloatArray(values.size)
        for (y in 0 until height) {
            val above = (if (y > 0) y - 1 else 0) * width
            val below = (if (y < height - 1) y + 1 else y) * width
            val row = y * width
            for (x in 0 until width) out[row + x] = (across[above + x] + across[row + x] + across[below + x]) / 9f
        }
        return out
    }

    /**
     * The one piece of [mask] that holds the point ([x], [y]), or the biggest piece when the point is outside all of
     * them, with its small holes filled. Null when that piece is only a speck.
     */
    fun piece(mask: FloatArray, width: Int, height: Int, x: Int, y: Int): BooleanArray? {
        val label = IntArray(mask.size)
        val stack = IntArray(mask.size)
        var labels = 0
        var best = 0
        var bestSize = 0

        fun flood(start: Int): Int {
            labels++
            label[start] = labels
            var top = 0
            var size = 0
            stack[top++] = start
            while (top > 0) {
                val at = stack[--top]
                size++
                forNeighbours(at, width, height) { next ->
                    if (label[next] == 0 && mask[next] > 0f) {
                        label[next] = labels
                        stack[top++] = next
                    }
                }
            }
            return size
        }

        val held = y.coerceIn(0, height - 1) * width + x.coerceIn(0, width - 1)
        if (mask[held] > 0f) {
            bestSize = flood(held)
            best = 1
        } else {
            for (i in mask.indices) {
                if (mask[i] <= 0f || label[i] != 0) continue
                val size = flood(i)
                if (size > bestSize) {
                    bestSize = size
                    best = labels
                }
            }
        }
        if (bestSize < SMALLEST * mask.size) return null

        val piece = BooleanArray(mask.size) { label[it] == best }
        fillSmallHoles(piece, width, height, (SMALL_HOLE * bestSize).toInt())
        return piece
    }

    /** Fills the areas outside the shape that do not reach the photo's edge and are no bigger than [largest]. */
    fun fillSmallHoles(piece: BooleanArray, width: Int, height: Int, largest: Int) {
        val seen = BooleanArray(piece.size)
        val found = IntArray(piece.size)
        for (start in piece.indices) {
            if (piece[start] || seen[start]) continue
            seen[start] = true
            found[0] = start
            var size = 1
            var read = 0
            var reachesEdge = false
            while (read < size) {
                val at = found[read++]
                val x = at % width
                val y = at / width
                if (x == 0 || y == 0 || x == width - 1 || y == height - 1) reachesEdge = true
                forNeighbours(at, width, height) { next ->
                    if (!piece[next] && !seen[next]) {
                        seen[next] = true
                        found[size++] = next
                    }
                }
            }
            if (!reachesEdge && size <= largest) for (i in 0 until size) piece[found[i]] = true
        }
    }

    /** Takes out of [shape] every piece of fewer than [smallest] pixels. */
    fun dropSpecks(shape: BooleanArray, width: Int, height: Int, smallest: Int) {
        val seen = BooleanArray(shape.size)
        val found = IntArray(shape.size)
        for (start in shape.indices) {
            if (!shape[start] || seen[start]) continue
            seen[start] = true
            found[0] = start
            var size = 1
            var read = 0
            while (read < size) {
                forNeighbours(found[read++], width, height) { next ->
                    if (shape[next] && !seen[next]) {
                        seen[next] = true
                        found[size++] = next
                    }
                }
            }
            if (size < smallest) for (i in 0 until size) shape[found[i]] = false
        }
    }

    /** How solid each pixel is, 0 to 255, with the edge softened over about one pixel. */
    fun alpha(piece: BooleanArray, width: Int, height: Int): IntArray {
        val solid = FloatArray(piece.size) { if (piece[it]) 255f else 0f }
        val soft = smooth(solid, width, height)
        return IntArray(piece.size) { (soft[it] + 0.5f).toInt() }
    }

    private inline fun forNeighbours(at: Int, width: Int, height: Int, visit: (Int) -> Unit) {
        val x = at % width
        if (x > 0) visit(at - 1)
        if (x < width - 1) visit(at + 1)
        if (at >= width) visit(at - width)
        if (at < (height - 1) * width) visit(at + width)
    }
}
