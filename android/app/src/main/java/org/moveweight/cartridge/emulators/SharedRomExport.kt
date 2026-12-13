package org.moveweight.cartridge.emulators

import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.security.MessageDigest

internal object SharedRomExport {
    const val DIRECTORY = "Download/Cartridge"
    private val exportLock = Mutex()

    suspend fun export(context: Context, rom: File, platform: String): File = exportLock.withLock {
        val folder = platform.lowercase().replace(Regex("[^a-z0-9_-]"), "_").ifBlank { "roms" }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            exportToDownloads(context, rom, "$DIRECTORY/$folder/")
        } else {
            @Suppress("DEPRECATION")
            val directory = File(
                Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                "Cartridge/$folder"
            )
            if (!directory.isDirectory && !directory.mkdirs()) {
                throw IOException("Could not create $DIRECTORY/$folder.")
            }
            val target = File(directory, rom.name)
            if (target.isFile && sameRom(rom, target.length()) { target.inputStream() }) {
                return@withLock target
            }
            val destination = if (target.exists()) {
                File(directory, alternateName(rom))
            } else {
                target
            }
            if (!destination.exists()) {
                val pending = File.createTempFile("cartridge-", ".part", directory)
                try {
                    rom.copyTo(pending, overwrite = true)
                    if (!pending.renameTo(destination)) throw IOException("Could not save the exported ROM.")
                } finally {
                    pending.delete()
                }
            }
            destination
        }
    }

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.Q)
    private fun exportToDownloads(context: Context, rom: File, relativePath: String): File {
        val resolver = context.contentResolver
        val downloads = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        return try {
            var name = rom.name
            val previous = findDownload(context, downloads, relativePath, name)
            if (previous != null) {
                if (sameRom(rom, previous.length) { resolver.openInputStream(previous.uri) }) {
                    return previous.file
                }
                name = alternateName(rom)
                val alternate = findDownload(context, downloads, relativePath, name)
                if (alternate != null && sameRom(rom, alternate.length) { resolver.openInputStream(alternate.uri) }) {
                    return alternate.file
                }
            }
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, name)
                put(MediaStore.MediaColumns.RELATIVE_PATH, relativePath)
                put(MediaStore.MediaColumns.MIME_TYPE, "application/octet-stream")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            }
            val uri = resolver.insert(downloads, values)
                ?: throw IOException("Android could not create the exported ROM.")
            try {
                val output = resolver.openOutputStream(uri) ?: throw IOException("Could not open the export.")
                val copied = output.use { stream -> rom.inputStream().use { it.copyTo(stream) } }
                if (copied == 0L || copied != rom.length()) throw IOException("The ROM copy is incomplete.")
                val published = ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }
                if (resolver.update(uri, published, null, null) != 1) {
                    throw IOException("Could not publish the exported ROM.")
                }
                // Publishing removes MediaStore's temporary .pending-* filename.
                readDownload(context, uri)?.file ?: throw IOException("Could not locate the exported ROM.")
            } catch (error: Exception) {
                runCatching { resolver.delete(uri, null, null) }
                throw error
            }
        } catch (error: Exception) {
            throw IOException("Could not export ${rom.name} to $DIRECTORY. ${error.message}", error)
        }
    }

    private data class Download(val uri: Uri, val file: File, val length: Long)

    @androidx.annotation.RequiresApi(Build.VERSION_CODES.Q)
    private fun findDownload(context: Context, collection: Uri, folder: String, name: String): Download? {
        val resolver = context.contentResolver
        val columns = arrayOf(MediaStore.MediaColumns._ID)
        val selection = "${MediaStore.MediaColumns.RELATIVE_PATH} = ? AND " +
            "${MediaStore.MediaColumns.DISPLAY_NAME} = ? AND ${MediaStore.MediaColumns.IS_PENDING} = 0"
        return resolver.query(collection, columns, selection, arrayOf(folder, name), null)?.use { cursor ->
            if (cursor.moveToFirst()) readDownload(context, ContentUris.withAppendedId(collection, cursor.getLong(0)))
            else null
        }
    }

    // The read-only DATA column gives the actual path, including any collision suffix MediaStore chose.
    @androidx.annotation.RequiresApi(Build.VERSION_CODES.Q)
    @Suppress("DEPRECATION")
    private fun readDownload(context: Context, uri: Uri): Download? {
        val columns = arrayOf(MediaStore.MediaColumns.DATA, MediaStore.MediaColumns.SIZE)
        return context.contentResolver.query(uri, columns, null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) Download(uri, File(cursor.getString(0)), cursor.getLong(1)) else null
        }
    }

    private fun sameRom(rom: File, length: Long, openCopy: () -> InputStream?): Boolean {
        if (length != rom.length()) return false
        val existing = runCatching { openCopy()?.use(::checksum) }.getOrNull() ?: return false
        return existing.contentEquals(rom.inputStream().use(::checksum))
    }

    private fun alternateName(rom: File): String {
        val digest = rom.inputStream().use(::checksum).take(8).joinToString("") { "%02x".format(it) }
        val extension = rom.extension.takeIf { it.isNotEmpty() }?.let { ".$it" }.orEmpty()
        return "${rom.nameWithoutExtension} ($digest)$extension"
    }

    private fun checksum(input: InputStream): ByteArray {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
        while (true) {
            val count = input.read(buffer)
            if (count < 0) return digest.digest()
            digest.update(buffer, 0, count)
        }
    }
}
