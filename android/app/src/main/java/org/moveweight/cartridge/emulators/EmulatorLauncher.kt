package org.moveweight.cartridge.emulators

import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.provider.Settings
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import org.moveweight.cartridge.model.EmulatorTarget
import org.moveweight.cartridge.model.InstalledEmulatorStatus
import java.io.File

object EmulatorLauncher {
    private const val LEMUROID_PACKAGE = "com.swordfish.lemuroid"
    private const val RETROARCH_ACTIVITY = "com.retroarch.browser.retroactivity.RetroActivityFuture"

    data class RomImport(
        val emulatorName: String,
        val packageName: String,
        val instructions: String
    )

    private val RETROARCH_PACKAGES = setOf(
        "com.retroarch.aarch64",
        "com.retroarch.ra32",
        "com.retroarch"
    )

    // Platform slug -> recommended libretro Android core filename
    private val SLUG_TO_CORE = mapOf(
        "n64" to "mupen64plus_next_gles3_libretro_android.so",
        "nintendo-64" to "mupen64plus_next_gles3_libretro_android.so",
        "snes" to "snes9x_libretro_android.so",
        "sfam" to "snes9x_libretro_android.so",
        "super-nintendo" to "snes9x_libretro_android.so",
        "nes" to "fceumm_libretro_android.so",
        "fds" to "fceumm_libretro_android.so",
        "famicom" to "fceumm_libretro_android.so",
        "gba" to "mgba_libretro_android.so",
        "gb" to "mgba_libretro_android.so",
        "gbc" to "mgba_libretro_android.so",
        "genesis" to "genesis_plus_gx_libretro_android.so",
        "megadrive" to "genesis_plus_gx_libretro_android.so",
        "sms" to "genesis_plus_gx_libretro_android.so",
        "gg" to "genesis_plus_gx_libretro_android.so",
        "segacd" to "genesis_plus_gx_libretro_android.so",
        "psx" to "pcsx_rearmed_libretro_android.so",
        "ps" to "pcsx_rearmed_libretro_android.so",
        "ps1" to "pcsx_rearmed_libretro_android.so",
        "playstation" to "pcsx_rearmed_libretro_android.so",
        "arcade" to "fbneo_libretro_android.so",
        "mame" to "fbneo_libretro_android.so",
        "fbneo" to "fbneo_libretro_android.so",
        "neogeo" to "fbneo_libretro_android.so",
        "nds" to "melonds_libretro_android.so",
        "psp" to "ppsspp_libretro_android.so",
        "dc" to "flycast_libretro_android.so",
        "dreamcast" to "flycast_libretro_android.so"
    )

    val CATALOG: List<EmulatorTarget> = listOf(
        EmulatorTarget(
            id = "retroarch",
            displayName = "RetroArch (Multi-System)",
            systemLabel = "N64, SNES, NES, GBA/GB/GBC, Genesis, PS1, Arcade, Neo Geo",
            packageNames = listOf("com.retroarch.aarch64", "com.retroarch.ra32", "com.retroarch"),
            supportedSlugs = setOf(
                "nes", "fds", "famicom", "snes", "sfam", "super-nintendo",
                "gb", "gbc", "gba", "genesis", "megadrive",
                "sms", "gg", "segacd", "32x", "saturn", "psx", "ps", "ps1", "playstation",
                "n64", "nintendo-64", "nds", "arcade", "mame", "fbneo", "neogeo",
                "pce", "tg16", "atari2600", "atari5200", "atari7800", "lynx",
                "jaguar", "ngp", "ngpc", "wonderswan", "wonderswancolor",
                "colecovision", "intellivision", "vectrex", "virtualboy"
            ),
            recommendedCore = "auto",
            websiteUrl = "https://www.retroarch.com/?page=platforms"
        ),
        EmulatorTarget(
            id = "m64plusfz",
            displayName = "M64Plus FZ",
            systemLabel = "Nintendo 64 (N64)",
            packageNames = listOf("org.mupen64plusae.v3.fzurita.pro", "org.mupen64plusae.v3.fzurita"),
            supportedSlugs = setOf("n64", "nintendo-64"),
            websiteUrl = "https://play.google.com/store/apps/details?id=org.mupen64plusae.v3.fzurita"
        ),
        EmulatorTarget(
            id = "duckstation",
            displayName = "DuckStation",
            systemLabel = "Sony PlayStation (PS1 / PSX)",
            packageNames = listOf("com.github.stenzek.duckstation"),
            supportedSlugs = setOf("psx", "ps", "ps1", "playstation"),
            websiteUrl = "https://www.duckstation.org/"
        ),
        EmulatorTarget(
            id = "ppsspp",
            displayName = "PPSSPP",
            systemLabel = "Sony PlayStation Portable (PSP)",
            packageNames = listOf("org.ppsspp.ppssppgold", "org.ppsspp.ppsspp"),
            supportedSlugs = setOf("psp", "playstation-portable"),
            websiteUrl = "https://www.ppsspp.org/download/"
        ),
        EmulatorTarget(
            id = "dolphin",
            displayName = "Dolphin Emulator",
            systemLabel = "Nintendo GameCube & Wii",
            packageNames = listOf("org.dolphinemu.dolphinemu", "org.dolphinemu.mmjr"),
            supportedSlugs = setOf("gc", "ngc", "gamecube", "wii"),
            websiteUrl = "https://dolphin-emu.org/download/"
        ),
        EmulatorTarget(
            id = "nethersx2",
            displayName = "NetherSX2 / AetherSX2",
            systemLabel = "Sony PlayStation 2 (PS2)",
            packageNames = listOf("xyz.aethersx2.android"),
            supportedSlugs = setOf("ps2", "playstation-2"),
            websiteUrl = "https://github.com/Trixarian/NetherSX2-patch"
        ),
        EmulatorTarget(
            id = "melonds",
            displayName = "melonDS / DraStic",
            systemLabel = "Nintendo DS (NDS)",
            packageNames = listOf("me.magnum.melonds", "com.dsemu.drastic"),
            supportedSlugs = setOf("nds", "nintendo-ds"),
            websiteUrl = "https://github.com/rafaelvcaetano/melonDS-android/releases"
        ),
        EmulatorTarget(
            id = "redream",
            displayName = "Redream / Flycast",
            systemLabel = "Sega Dreamcast",
            packageNames = listOf("io.recompiled.redream", "com.flycast.emulator"),
            supportedSlugs = setOf("dc", "dreamcast"),
            websiteUrl = "https://redream.io/download"
        ),
        EmulatorTarget(
            id = "pizzaboy",
            displayName = "Pizza Boy",
            systemLabel = "Game Boy, GBC & Game Boy Advance",
            packageNames = listOf("it.dbtecno.pizzaboygbapro", "it.dbtecno.pizzaboygba", "it.dbtecno.pizzaboy"),
            supportedSlugs = setOf("gb", "gbc", "gba"),
            websiteUrl = "https://play.google.com/store/apps/details?id=it.dbtecno.pizzaboygba"
        ),
        EmulatorTarget(
            id = "lemuroid",
            displayName = "Lemuroid",
            systemLabel = "Game Boy, GBC & Game Boy Advance",
            packageNames = listOf(LEMUROID_PACKAGE),
            supportedSlugs = setOf("gb", "gbc", "gba"),
            websiteUrl = "https://github.com/Swordfish90/Lemuroid"
        )
    )

    fun scanInstalledEmulators(context: Context): List<InstalledEmulatorStatus> {
        val pm = context.packageManager
        return CATALOG.map { target ->
            val foundPkg = target.packageNames.firstOrNull { pkg ->
                isPackageInstalled(pm, pkg)
            }
            InstalledEmulatorStatus(
                target = target,
                installedPackage = foundPkg,
                isInstalled = foundPkg != null
            )
        }
    }

    fun matchingEmulatorsForSlug(context: Context, platformSlug: String): List<InstalledEmulatorStatus> {
        val normalized = platformSlug.trim().lowercase()
        val all = scanInstalledEmulators(context)
        val matching = all.filter { normalized in it.target.supportedSlugs }
        return matching.sortedWith(
            compareByDescending<InstalledEmulatorStatus> { it.isInstalled }
                .thenBy { it.target.id == "retroarch" }
        )
    }

    fun bestInstalledForSlug(context: Context, platformSlug: String): InstalledEmulatorStatus? {
        return matchingEmulatorsForSlug(context, platformSlug).firstOrNull { it.isInstalled }
            ?: scanInstalledEmulators(context).firstOrNull { it.target.id == "retroarch" && it.isInstalled }
    }

    fun coreForPlatform(platformSlug: String, fileExtension: String = ""): String? {
        val slug = platformSlug.trim().lowercase()
        SLUG_TO_CORE[slug]?.let { return it }
        return when (fileExtension.lowercase()) {
            "z64", "n64", "v64" -> "mupen64plus_next_gles3_libretro_android.so"
            "smc", "sfc" -> "snes9x_libretro_android.so"
            "nes" -> "fceumm_libretro_android.so"
            "gba", "gb", "gbc" -> "mgba_libretro_android.so"
            "md", "gen", "bin", "sms", "gg" -> "genesis_plus_gx_libretro_android.so"
            "chd", "pbp", "cue" -> "pcsx_rearmed_libretro_android.so"
            else -> null
        }
    }

    fun needsLegacyExportPermission(context: Context, packageName: String?): Boolean {
        return Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
            (packageName == LEMUROID_PACKAGE || packageName in RETROARCH_PACKAGES) &&
            context.checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED
    }

    suspend fun launchRomInExternalEmulator(
        context: Context,
        romFile: File,
        packageName: String? = null,
        platformSlug: String = ""
    ): Result<RomImport?> {
        return try {
            require(romFile.isFile && romFile.length() > 0) { "Download the ROM again before playing." }
            val resolvedPkg = packageName ?: bestInstalledForSlug(context, platformSlug)?.installedPackage
            val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(romFile.extension.lowercase())
                ?: "application/octet-stream"

            when (resolvedPkg) {
                LEMUROID_PACKAGE -> {
                    val exported = withContext(Dispatchers.IO) { SharedRomExport.export(context, romFile, platformSlug) }
                    val folder = "${SharedRomExport.DIRECTORY}/${exported.parentFile?.name}"
                    Result.success(RomImport(
                        "Lemuroid",
                        resolvedPkg,
                        "${exported.name} is in $folder. " +
                            "In Lemuroid, select Cartridge as your ROMs directory or rescan it, then select the game."
                    ))
                }
                in RETROARCH_PACKAGES -> {
                    val pkg = requireNotNull(resolvedPkg)
                    val exported = withContext(Dispatchers.IO) { SharedRomExport.export(context, romFile, platformSlug) }
                    val appInfo = context.packageManager.getApplicationInfo(pkg, 0)
                    val storagePermissionNeeded = appInfo.targetSdkVersion < Build.VERSION_CODES.R &&
                        context.packageManager.checkPermission(Manifest.permission.READ_EXTERNAL_STORAGE, pkg) !=
                        PackageManager.PERMISSION_GRANTED
                    val coreName = coreForPlatform(platformSlug, romFile.extension)
                    if (coreName != null && !storagePermissionNeeded) {
                        try {
                            context.startActivity(buildRetroArchIntent(context, appInfo, exported, coreName))
                            return Result.success(null)
                        } catch (_: ActivityNotFoundException) {
                            // Some builds expose only the regular launcher.
                        }
                    }
                    val folder = "${SharedRomExport.DIRECTORY}/${exported.parentFile?.name}"
                    Result.success(RomImport(
                        "RetroArch",
                        pkg,
                        "Grant RetroArch storage access if prompted and install a core for this system. " +
                            "Open ${exported.name} in $folder using Load Content, or return to Cartridge to play."
                    ))
                }
                else -> {
                    val uri = FileProvider.getUriForFile(context, "${context.packageName}.fileprovider", romFile)
                    val viewIntent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, mime)
                        setPackage(resolvedPkg)
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    if (resolvedPkg == null) {
                        if (viewIntent.resolveActivity(context.packageManager) == null) {
                            throw ActivityNotFoundException("Install an emulator that can open .${romFile.extension} files.")
                        }
                        context.startActivity(Intent.createChooser(viewIntent, "Play ${romFile.name} with…").apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        })
                    } else {
                        try {
                            context.startActivity(viewIntent)
                        } catch (_: ActivityNotFoundException) {
                            val appName = CATALOG.firstOrNull { resolvedPkg in it.packageNames }?.displayName ?: resolvedPkg
                            throw ActivityNotFoundException("$appName could not open ${romFile.name} directly.")
                        }
                    }
                    Result.success(null)
                }
            }
        } catch (error: CancellationException) {
            throw error
        } catch (error: Exception) {
            Result.failure(error)
        }
    }

    private fun buildRetroArchIntent(
        context: Context,
        appInfo: ApplicationInfo,
        romFile: File,
        coreFileName: String
    ): Intent {
        val raPackage = appInfo.packageName
        val dataDir = appInfo.dataDir
        val sdcard = Environment.getExternalStorageDirectory().absolutePath
        val externalDir = "$sdcard/Android/data/$raPackage/files"

        return Intent(Intent.ACTION_MAIN).apply {
            component = ComponentName(raPackage, RETROARCH_ACTIVITY)
            putExtra("ROM", romFile.absolutePath)
            putExtra("LIBRETRO", "$dataDir/cores/$coreFileName")
            // Newer builds choose their own config path and can prompt for storage access.
            if (appInfo.targetSdkVersion < Build.VERSION_CODES.R) {
                putExtra("CONFIGFILE", "$externalDir/retroarch.cfg")
            }
            putExtra("IME", Settings.Secure.getString(context.contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD))
            putExtra("DATADIR", dataDir)
            putExtra("APK", appInfo.sourceDir)
            putExtra("SDCARD", sdcard)
            putExtra("DOWNLOADS", "$sdcard/Download")
            putExtra("SCREENSHOTS", "$sdcard/Pictures")
            putExtra("EXTERNAL", externalDir)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        }
    }

    fun openInstalledEmulator(context: Context, packageName: String): Boolean {
        val pm = context.packageManager
        val launch = pm.getLaunchIntentForPackage(packageName) ?: pm.getLeanbackLaunchIntentForPackage(packageName)
            ?: return false
        return try {
            launch.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(launch)
            true
        } catch (_: ActivityNotFoundException) {
            false
        }
    }

    fun openEmulatorOrStore(context: Context, status: InstalledEmulatorStatus) {
        try {
            val pkg = status.installedPackage
            if (pkg != null && openInstalledEmulator(context, pkg)) return
            val browserIntent = Intent(Intent.ACTION_VIEW, Uri.parse(status.target.websiteUrl)).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(browserIntent)
        } catch (_: Exception) {
        }
    }

    private fun isPackageInstalled(pm: PackageManager, packageName: String): Boolean {
        return try {
            pm.getPackageInfo(packageName, 0)
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        } catch (_: Exception) {
            false
        }
    }
}
