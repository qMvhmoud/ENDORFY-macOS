# ENDORFY for macOS (unofficial)

A native macOS app for configuring ENDORFY Thock V2 keyboards: lighting, key remapping, macros,
performance settings, saved configurations and firmware updates. It is a port of ENDORFY's Thock V2 web
configurator (software.endorfy.com/thock-v2, app V0.1.1.1), reverse-engineered from its JavaScript and
checked against a Thock V2 75% Wireless (K90).

> **Unofficial.** This project is not made, endorsed or supported by ENDORFY. The keyboard images,
> layouts, wallpapers and translations it shows come from ENDORFY's web configurator and belong to ENDORFY.

## Install

1. Download `ENDORFY-macOS-<version>.dmg` from the [Releases](https://github.com/qMvhmoud/ENDORFY-macOS/releases) page, open it and drag
   **ENDORFY** to **Applications**.
2. The app is not notarized by Apple, so the first launch is blocked. Open it once, then go to
   **System Settings → Privacy & Security** and click **Open Anyway**. Alternatively, run
   `xattr -dr com.apple.quarantine /Applications/ENDORFY.app` in Terminal.
3. Connect the keyboard by cable or through its 2.4 GHz receiver and click it in the app. macOS asks for
   **Input Monitoring**: allow ENDORFY in **System Settings → Privacy & Security → Input Monitoring**,
   then reopen the app.

If the app keeps asking for Input Monitoring while ENDORFY is already switched on (this happens after
installing a new version), select ENDORFY in that list, remove it with **−**, then reopen the app and
allow it again. The app isn't signed with an Apple developer certificate, so macOS treats each version
as a new app.

Requires macOS 14 or later, on Apple Silicon or Intel. Bluetooth is not supported, the same as the original.

**Firmware updates** (Settings → Firmware Tools) download ENDORFY's official firmware and send it the same
way the web configurator does. Keep the cable connected and don't close the app until it finishes.
Like any firmware update, a failure can leave the keyboard unusable; you use this at your own risk.

## Build from source

```sh
./build-app.sh                  # release build → build/ENDORFY.app (ad-hoc signed)
open build/ENDORFY.app
./make-dmg.sh                   # universal (arm64 + x86_64) build → build/ENDORFY-macOS-<version>.dmg
```

On first connect, macOS asks for **Input Monitoring**. The keyboard's configuration interface sits on the
same USB device as its keys, so macOS needs that permission before an app can open it. An ad-hoc
signature changes with every rebuild, so macOS asks again after each one. To keep the permission, sign
with a stable identity: `SIGN_IDENTITY="Apple Development: …" ./build-app.sh`.

`swift test` runs the protocol, macro and config-file tests. Their test vectors come from the original
JavaScript functions and from replies captured from the keyboard.

## What works

| Page | Features |
|---|---|
| Backlight | 23 modes, brightness, speed, direction, multicolour switch, colour wheel/HEX/RGB, editable preset swatches, Custom mode per-key painting (click toggles, drag paints) |
| Keys Remap | Windows Base layer, keyboard/extra/macro keys, search, Restore Default Keys |
| Macros | M1–M16, record from the keyboard, insert keys/mouse/text, delays, 3 play modes, 40-event / 900-byte limits |
| Performance | MAC mode, WASD swap, Win lock, 6-key rollover, polling rate 125–1000 Hz |
| Configuration | Onboard config + up to 10 local configs, apply/copy/rename/delete/batch, import/export `.ENDORFY` files (compatible with the web app) |
| Other | Connection type, firmware/receiver version, factory reset |
| Firmware Tools | Firmware update for the connected keyboard or receiver, as in the web app's settings page: authorize, online firmware, install warnings, progress, success |
| App | Demo mode, light/dark/system theme, custom base colour, 5 wallpapers with blur/brightness, 6 languages |

Supported keyboards are the six Thock V2 models in the configurator's registry, wired or through the
2.4 GHz receiver. Bluetooth is not supported, the same as the original.

## Window sizing

The original configurator draws one fixed design and scales its root font with the browser width. The port
does the same with a 1500×940-pt design canvas (`DesignCanvas` in `App.swift`). The canvas is scaled
uniformly to fit the window, between 0.72× and 1.3×, and grows in whichever direction the window is
relatively larger. Pages stretch into that space: keyboards grow up to 1.3×, panels fill the height, and
wide content is capped at 1800 pt and centred. The smallest window is 1080×677.

## Deliberate differences

- **Firmware update safeguards.** The packets are byte-identical to the web app's (see
  `docs/PROTOCOL.md`). The port adds safeguards around them:
  - it checks the downloaded image's header, signature, size and CRC-32 before sending anything;
  - it times out instead of hanging;
  - it ignores key presses as acknowledgements;
  - it keeps the Mac awake and refuses to quit while flashing.

  The Thock V2 Compact (PID 248) uses a different boot loader and isn't supported. Report-4
  configuration commands are still limited by `ThockProtocol.allowedCommands`.
- The **Color Management** switch turns the colour picker on: on means one colour, off means multicolour.
  In the web app it is the multicolour switch, so it looks reversed. The bytes sent are the same.
- Every report is zero-padded to the length the device declares. The web app sends 31-byte packets to
  the 2.4 GHz receiver, which ignores them on macOS.
- The Czech K90 variant (PID 212/213) uses the US layout drawing.
- Local configs live in `~/Library/Application Support/ENDORFY/`, not in browser IndexedDB.

## Layout

- `Sources/EndorfyCore`: protocol framing, macro encoding, CryptoJS-compatible config files, firmware
  decoding and update packets (`Firmware.swift`). No UI or HID code.
- `Sources/ENDORFY`: SwiftUI app, IOHIDManager transport, resources taken from the web app.
- `docs/PROTOCOL.md`: the reverse-engineered protocol.
- `Support/`: Info.plist and the app icon (`swift Support/make-icon.swift` regenerates it).

Dev aids, all off unless the environment variable is set. Each runs `./build/ENDORFY.app/Contents/MacOS/ENDORFY`
with `ENDORFY_SNAPSHOT_DIR=/path`, and the app quits when done:

- On its own: walks every screen in demo mode and saves PNGs.
- `ENDORFY_SNAPSHOT_LIVE=1`: does the same on the connected keyboard, reads only.
- `ENDORFY_SNAPSHOT_SIZES=1080x677,2400x900`: renders every page at each window size and checks that
  every AppKit control receives a click at its centre.
- `ENDORFY_SNAPSHOT_LIVE=1 ENDORFY_TEST_BRIGHTNESS=1`: hardware write check. It sets brightness one
  step lower and reads it back, then writes the original 64-byte functional area back and verifies it.
- `ENDORFY_SNAPSHOT_SCRIPT="demo; settings; click 459 358; wait 1; shoot name"`: drives the UI step by step.
  - Commands: `demo`, `connect`, `page <name>`, `settings`, `wallpaperpage`, `theme <light|dark|auto>`,
    `wallpaper <id>`, `size <w> <h>`, `wait <s>`, `click x y`, `key <keyCode>`, `tapkey <name>`, `shoot <name>`.
  - Theme, wallpaper and window settings changed during a run are put back when it quits.
  - Coordinates are window points measured from the top left.
  - A scripted session never writes firmware to a keyboard unless dry run is on.
- `ENDORFY_FIRMWARE_DRYRUN=/path/out.txt`: runs a firmware update for real (download, checks, UI) but
  writes each packet to the file as hex instead of to the keyboard.
- `ENDORFY_BENCH=1`: measures CPU, memory and GPU per page and under stress in demo mode, then prints a table.
- `swift test` with `ENDORFY_FW_KEYBOARD` / `ENDORFY_FW_RECEIVER` pointing at downloaded firmware files also
  compares the full packet streams with the web app's.

Verified on a K90:
- **Over cable (2026-12-25):** every table loads, and the brightness write and restore both read back
  correctly.
- **Through the 2.4 GHz receiver (2026-12-26):** every table, the battery level and the receiver
  version load.
- **Firmware dry run (2026-12-26):** the update downloaded and checked the official V1.1.6 file, and all
  7,815 packets matched the web app's output.

No firmware has been written to a keyboard yet.

## License

The source code is released under the [MIT License](LICENSE). The ENDORFY name, keyboard images,
layouts, wallpapers and translations in `Sources/ENDORFY/Resources` come from ENDORFY's web configurator.
They belong to ENDORFY and are not covered by this license.
