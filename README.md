# Cartridge

Browse and play your self-hosted retro game library across **iPhone, iPad, Mac, Apple TV (tvOS), Apple Vision Pro (visionOS), Xbox, Windows, and Android** with gamepad-first navigation, RomM v5 & ROMarr API pairing, and native controller support.

[![Build Cartridge](https://github.com/BlizzHacker/Cartridge/actions/workflows/shell-msix.yml/badge.svg)](https://github.com/BlizzHacker/Cartridge/actions/workflows/shell-msix.yml)
[![Apple Build](https://github.com/BlizzHacker/Cartridge/actions/workflows/apple.yml/badge.svg)](https://github.com/BlizzHacker/Cartridge/actions/workflows/apple.yml)

[![iOS & macOS TestFlight](https://img.shields.io/badge/iOS_%26_macOS-Join_TestFlight_Beta-0D96F6?style=for-the-badge&logo=apple&logoColor=white)](#cartridge-for-ios-ipados--macos)
[![Xbox & Windows Store](https://img.shields.io/badge/Xbox_%26_Windows-Microsoft_Store-0078D6?style=for-the-badge&logo=microsoft&logoColor=white)](https://apps.microsoft.com/detail/9mxc51w17lh4)
[![Android APK](https://img.shields.io/badge/Android-Download_APK-3DDC84?style=for-the-badge&logo=android&logoColor=white)](https://github.com/BlizzHacker/Cartridge/releases/latest)
[![Works with ROMarr](https://img.shields.io/badge/Works_with-ROMarr-22C55E?style=for-the-badge)](https://github.com/BlizzHacker/romarr)

**[iOS, iPadOS & macOS](#cartridge-for-ios-ipados--macos)** · **[Xbox](#cartridge-for-xbox)** · **[Android](#cartridge-for-android)** · **[Windows & Web](#cartridge-for-windows--web)** · **[Connect](#connect-your-library)** · **[Known limits](#what-is-and-is-not-verified)** · **[Report a problem](https://github.com/BlizzHacker/Cartridge/issues)**

## Supported Platforms

| Platform | Type | Best Fit | Description & Install |
|---|---|---|---|
| **iPhone, iPad & Mac** | Native SwiftUI (`apple/`) | iPhone, iPad, Apple Silicon & Intel Mac | Native `GameController.framework` (MFi, Xbox, DualSense, Switch Pro) at 60 Hz, local loopback server with COOP/COEP for threaded EmulatorJS/WASM cores, and seamless connection to **RomM** or **ROMarr Standalone**. Build via `scripts/apple/generate.sh` or join TestFlight. |
| **Apple TV (tvOS)** | Native SwiftUI 10-Foot (`Cartridge-tvOS`) | Apple TV 4K & Apple TV HD | Native tvOS Focus Engine cover-art grid, Siri Remote + Bluetooth gamepad (`ExtendedGamepad`/`MicroGamepad`), direct **RomM** / **ROMarr** API library browsing. |
| **Apple Vision Pro (visionOS)** | Native Spatial SwiftUI (`Cartridge-visionOS`) | Apple Vision Pro | Floating spatial arcade window (`1280×800`), local loopback COOP/COEP server for threaded EmulatorJS/WASM cores, and 60 Hz `GameController.framework` bridge. |
| **Xbox** | Native UWP (WebView2) + Browser | Xbox Series X\|S & Xbox One | Native controller input, big-screen TV navigation, and EmulatorJS cores. Available on [Microsoft Store (App ID: 9MXC51W17LH4)](https://apps.microsoft.com/detail/9mxc51w17lh4) or via Dev Mode sideload. |
| **Android** | Native Handheld Client (WebView) | Retro handhelds (Ayn Odin, Retroid Pocket, Anbernic), Android TV, tablets, phones | Gamepad-native fullscreen launcher with analog stick support, cleartext LAN discovery, and intent dispatch to RetroArch, Dolphin, PPSSPP, and NetherSX2. Build via `android/`. |
| **Windows & Web** | Desktop Shell & Static Web App | PC, Mac, Steam Deck, Browser | Static HTML/CSS/JS frontend that can run standalone, in Electron via [Cartridge for Windows](https://github.com/BlizzHacker/RommForDesktop), or reverse-proxied with your server. |

## What you need

- A RomM or ROMarr server with your own library and actual ROM files.
- A gamepad/controller and a supported device (Xbox console, Android handheld/phone, or PC).
- A supported player or core for the selected game. A streaming server is optional and adds remote play for heavy systems.

Cartridge is a dedicated player client. RomM or ROMarr supplies library data, covers, files and save-state services. [ROMarr](https://github.com/BlizzHacker/romarr) automates game acquisition, DAT checksum verification, and library imports.

## Cartridge for iOS, iPadOS & macOS

Cartridge for Apple devices lives under `apple/` and pairs with both **RomM** and **ROMarr** (including ROMarr's Standalone iOS/macOS local server):
- **Native GameController support:** 60 Hz `GameController.framework` bridge for MFi, Xbox, PlayStation DualSense/DualShock, and Switch Pro controllers.
- **Threaded EmulatorJS / WASM playback:** Serves the bundled Cartridge client from an in-process `127.0.0.1` loopback server with `COOP`/`COEP` headers for `SharedArrayBuffer`.
- **Full-screen edge-to-edge layout:** Built for iPhone, iPad, Mac, and AirPlay / external displays.

```bash
scripts/apple/generate.sh
open apple/Cartridge.xcodeproj
```

## Cartridge for Xbox

### Two ways to run on Xbox

| Path | What it runs | Setup |
|---|---|---|
| **Xbox Edge** | Static web client in the Xbox's Chromium browser | Host the files with the same origin as RomM, or configure the required proxy/headers. |
| **Native Xbox app** | UWP shell with WebView2, native gamepad input and a network bridge | Use an approved Store build ([Store #9MXC51W17LH4](https://apps.microsoft.com/detail/9mxc51w17lh4)), or build/test the MSIX through a supported developer installation. |

The native shell is the package project under `shell/`.

## Cartridge for Android

Cartridge for Android is packaged as a lightweight, controller-first native Android application under `android/`:
- **Gamepad-native input:** Automatic mapping for hardware controllers, D-pads, bumpers, and analog thumbsticks on Ayn Odin, Retroid Pocket, Anbernic, and Android TV remotes.
- **Immersive mode:** True edge-to-edge fullscreen sticky layout with system bars hidden during gameplay.
- **External emulator handoff:** Cartridge shares downloaded ROMs with compatible Android emulators. For RetroArch, allow storage access and install the core for the system (mGBA for Game Boy Advance), then launch the game from Cartridge. Lemuroid needs to index the file first. Choose **Export ROM for Lemuroid**, open Lemuroid, and select `Download/Cartridge` as your ROMs directory. Rescan that directory when you export more games. Shared copies are stored in Downloads.

### Building Android App

```bash
cd android
./gradlew assembleRelease
# Or on Windows:
.\gradlew.bat assembleRelease
```

## Connect your library

1. Start Cartridge and enter your RomM or ROMarr server address, including the port if needed (e.g. `http://192.168.1.100:6868`).
2. Let the connection check finish. Its status and failure reason are shown on screen.
3. Pair using **RomM → Settings → Client API Tokens → Add → Pair**, if your server provides that flow, or use your username and password.
4. Choose a platform and a game. Start with a small file and verify playback and saving before relying on a long session.

An installed native shell can route plain-HTTP LAN requests through its native bridge. The browser client still follows browser origin and certificate rules: a page served over HTTPS cannot simply fetch every HTTP server. [Network setup and why browsing can work while playback fails](docs/multi-tenancy.md).

Self-signed certificate support is an explicit opt-in for your selected server in the native app. Keep normal certificate validation enabled for other hosts. Connection and transport logic is tested in CI; successful playback with your server and console still needs a real test.

### Controller basics

- D-pad: move; **A**: choose/play; **B**: back through menus.
- **LB/RB**: switch platform.
- During a game, **B belongs to the game**. Hold **Menu + View** to leave playback.
- **X** on the setup page: diagnostics, including build and connection information.

## How playback works

A supported EmulatorJS system runs locally in the browser/WebView2. A configured streaming server can provide remote playback for other systems. Available routes depend on the platform, file format, core, firmware and server configuration; library visibility is not a guarantee that every game can launch.

Save-state upload is implemented through RomM/ROMarr. Validate a save and reload on your own setup before depending on it. Controller timing, memory limits and streaming latency are hardware/network dependent.

## Browser deployment

The web client is static HTML/CSS/JavaScript; it needs no Node build step. Serve it from the same origin as your RomM or use a reverse proxy. A typical layout is:

```text
/        -> Cartridge web files
/romm/   -> RomM, with the prefix stripped
/api/    -> optional streaming server, including WebSocket signalling
/emu/    -> your EmulatorJS data, if using this layout
```

Adapt this to your RomM deployment rather than assuming those paths already exist. See [network deployment](docs/multi-tenancy.md) and the separate [Cartridge streaming server](https://github.com/BlizzHacker/RommStreamServer).

## Native Xbox app

The Store product remains **[9MXC51W17LH4](https://apps.microsoft.com/detail/9mxc51w17lh4)**. The public name is **Cartridge for Xbox**. The package identity `MOVEWEIGHT.RomMforXbox` and registered publisher are retained so this remains an update to the same product.

Store approval/publication is separate from a successful GitHub build. An unsigned CI artifact is not a retail-console installer. Dev Mode testing requires the appropriate package trust/signing and device setup.

### Build and test

The [Windows CI workflow](.github/workflows/shell-msix.yml) runs on relevant pull requests and main-branch changes. It:

1. Validates the package identity and visible product name.
2. Tests EmulatorJS core keys, native URL/error logic, controller/connection logic and the real JavaScript transport bridge.
3. Restores and builds the actual x64 UWP/WebView2 project with .NET Native.
4. Unpacks the output and checks its identity, Xbox target family and required web content.
5. Uploads the package as a workflow artifact.

Run the portable checks locally with Node.js and Python 3:

```bash
python3 tests/validate_manifest.py
python3 android/tests/validate_android.py
node tests/validate_cores.js
node shell/tests/bridge-logic.test.mjs
node shell/tests/native-fetch.test.mjs
```

Building the native app itself requires Windows, Visual Studio/MSBuild with UWP tools, the Windows SDK and NuGet restore. The canonical project is `shell/RommForXbox.Shell/RommForXbox.Shell.csproj`; CI records the complete build command and toolchain. Do not infer that a Linux syntax check built the MSIX.

## What is and is not verified

CI checks real source logic and the actual Windows package build. It cannot validate Xbox hardware input, WebView2 behavior on a particular console, each emulator core, all RomM versions, or save-state persistence across every device. This rebrand does not add a new hardware proof claim.

The [package history and hardware test checklist](docs/xbox-store-status.md) explain the older hosted package and the current native shell. For a bug report, include the build/version, platform (Xbox/Android/Windows), RomM version, server address scheme (HTTP/HTTPS), failing action and diagnostics message. Remove tokens and passwords.

## Other Cartridge projects

- [Cartridge for Windows](https://github.com/BlizzHacker/RommForDesktop): optional desktop companion.
- [ROMarr](https://github.com/BlizzHacker/romarr): acquisition and library automation.
- [ROM Hub](https://github.com/BlizzHacker/rom-hub): source and metadata plugins.

Cartridge is an independent community project by Move Weight and is not endorsed by RomM or Microsoft.
