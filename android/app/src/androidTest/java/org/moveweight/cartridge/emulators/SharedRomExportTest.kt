package org.moveweight.cartridge.emulators

import android.os.Build
import android.provider.MediaStore
import androidx.test.platform.app.InstrumentationRegistry
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test
import java.io.File
import java.util.UUID

class SharedRomExportTest {
    @Test
    fun publishesReadableRomAndReusesOnlyIdenticalContent() {
        assumeTrue(Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q)
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val platform = "gba-test-${UUID.randomUUID()}"
        val source = File(context.cacheDir, "$platform.gba")
        val first = byteArrayOf(1, 2, 3)
        val second = byteArrayOf(4, 5, 6)
        try {
            runBlocking {
                source.writeBytes(first)
                val exported = SharedRomExport.export(context, source, platform)
                assertTrue(exported.path.endsWith("/Download/Cartridge/$platform/${source.name}"))
                assertArrayEquals(first, exported.readBytes())
                assertEquals(exported, SharedRomExport.export(context, source, platform))

                source.writeBytes(second)
                val updated = SharedRomExport.export(context, source, platform)
                assertNotEquals(exported, updated)
                assertEquals("gba", updated.extension)
                assertArrayEquals(first, exported.readBytes())
                assertArrayEquals(second, updated.readBytes())
                assertEquals(updated, SharedRomExport.export(context, source, platform))
            }
        } finally {
            source.delete()
            context.contentResolver.delete(
                MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY),
                "${MediaStore.MediaColumns.RELATIVE_PATH} = ?",
                arrayOf("Download/Cartridge/$platform/")
            )
        }
    }
}
