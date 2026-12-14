package dev.raseel.lostandfound.features.cutout

import android.Manifest
import android.content.ContentValues
import android.content.Context
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import androidx.core.content.FileProvider
import java.io.File
import java.io.OutputStream

/** Saving needs storage access on Android 9 and older, and it is not given yet. */
class NeedsStorage : Exception("Storage access is not given")

/** Lets other apps read a cut-out that was copied or shared. */
class CutoutFileProvider : FileProvider()

/** Where a cut-out goes when it leaves the screen: a file in the cache for other apps, or the gallery. */
class CutoutFiles(private val context: Context) {

    private val directory get() = File(context.cacheDir, "cutout").apply { mkdirs() }

    /**
     * Writes [bitmap] as a PNG, which keeps what was cut away transparent, and returns an address another app can be
     * given.
     */
    fun share(bitmap: Bitmap): Uri = sharePng { writePng(bitmap, it) }

    /** The same for a picture that is already a PNG, as a sticker is. */
    fun share(png: ByteArray): Uri = sharePng { it.write(png) }

    private fun sharePng(write: (OutputStream) -> Unit): Uri {
        val file = File(directory, "Cutout_${System.currentTimeMillis()}.png")
        file.outputStream().use(write)
        return address(file)
    }

    /**
     * The picture a search by this cut-out looks for: the subject in the middle of a plain grey square, so that
     * nothing is lost when the search model crops it to a square. Returns its address and its JPEG bytes.
     */
    fun searchPicture(subject: Bitmap): Pair<Uri, ByteArray> {
        val longest = maxOf(subject.width, subject.height)
        val side = minOf((longest * 1.16f).toInt().coerceAtLeast(1), SEARCH_SIDE)
        val scale = side / (longest * 1.16f)
        val square = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(square)
        canvas.drawColor(Color.rgb(128, 128, 128))
        canvas.translate((side - subject.width * scale) / 2, (side - subject.height * scale) / 2)
        canvas.scale(scale, scale)
        canvas.drawBitmap(subject, 0f, 0f, android.graphics.Paint(android.graphics.Paint.FILTER_BITMAP_FLAG))
        val bytes = java.io.ByteArrayOutputStream()
        square.compress(Bitmap.CompressFormat.JPEG, 90, bytes)
        square.recycle()
        val file = File(directory, "Search_${System.currentTimeMillis()}.jpg")
        file.writeBytes(bytes.toByteArray())
        return address(file) to bytes.toByteArray()
    }

    /**
     * Keeps [picture], which another app shared, so that it can be shown and read after that app's permission is gone.
     * Returns its address and its JPEG bytes. What was transparent becomes white.
     */
    fun keep(picture: Bitmap): Pair<Uri, ByteArray> {
        val flat = Bitmap.createBitmap(picture.width, picture.height, Bitmap.Config.ARGB_8888)
        Canvas(flat).apply {
            drawColor(Color.WHITE)
            drawBitmap(picture, 0f, 0f, null)
        }
        val bytes = java.io.ByteArrayOutputStream()
        flat.compress(Bitmap.CompressFormat.JPEG, 95, bytes)
        flat.recycle()
        val file = File(directory, "Shared_${System.currentTimeMillis()}.jpg")
        file.writeBytes(bytes.toByteArray())
        return Uri.fromFile(file) to bytes.toByteArray()
    }

    /** Saves [bitmap] into the gallery's cut-out folder. */
    fun save(bitmap: Bitmap) = savePng { writePng(bitmap, it) }

    /** The same for a picture that is already a PNG. */
    fun save(png: ByteArray) = savePng { it.write(png) }

    private fun savePng(write: (OutputStream) -> Unit) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            context.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
        ) {
            throw NeedsStorage()
        }
        val name = "LostFound_cutout_${System.currentTimeMillis()}.png"
        val resolver = context.contentResolver
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, name)
            put(MediaStore.MediaColumns.MIME_TYPE, "image/png")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                put(MediaStore.MediaColumns.RELATIVE_PATH, CutoutFolder.PATH)
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            } else {
                @Suppress("DEPRECATION")
                val file = File(Environment.getExternalStorageDirectory(), CutoutFolder.PATH + name)
                file.parentFile?.mkdirs()
                put(MediaStore.MediaColumns.DATA, file.absolutePath)
            }
        }
        val entry = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values)
            ?: throw Exception("Could not create a place in the gallery")
        try {
            resolver.openOutputStream(entry)?.use(write)
                ?: throw Exception("Could not open the gallery file")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                resolver.update(entry, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
            }
        } catch (e: Exception) {
            resolver.delete(entry, null, null)
            throw e
        }
    }

    /**
     * Removes the files of earlier days. Newer ones stay, because a copied cut-out can still be pasted from the
     * clipboard.
     */
    fun deleteOld() {
        val before = System.currentTimeMillis() - KEPT_MS
        directory.listFiles()?.forEach { if (it.lastModified() < before) it.delete() }
    }

    private fun writePng(bitmap: Bitmap, out: OutputStream) {
        if (!bitmap.compress(Bitmap.CompressFormat.PNG, 100, out)) throw Exception("Could not write the picture")
    }

    private fun address(file: File): Uri = FileProvider.getUriForFile(context, "${context.packageName}.cutouts", file)

    private companion object {
        const val SEARCH_SIDE = 1024
        const val KEPT_MS = 24L * 60 * 60 * 1000
    }
}
