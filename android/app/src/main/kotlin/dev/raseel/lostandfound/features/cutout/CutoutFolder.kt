package dev.raseel.lostandfound.features.cutout

import android.os.Build
import android.provider.MediaStore

/**
 * Where saved cut-outs go. They are pieces of photos that are already in the library, so indexing leaves this folder
 * out: searching would otherwise return each of them next to the photo it came from.
 */
object CutoutFolder {

    const val PATH = "Pictures/Lost & Found/Cut-outs/"

    /** An SQL condition on a MediaStore query that leaves out the pictures in this folder. */
    fun notInIt(): String = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        val column = MediaStore.MediaColumns.RELATIVE_PATH
        "($column IS NULL OR $column NOT LIKE '$PATH%')"
    } else {
        val column = MediaStore.MediaColumns.DATA
        "($column IS NULL OR $column NOT LIKE '%/$PATH%')"
    }
}
