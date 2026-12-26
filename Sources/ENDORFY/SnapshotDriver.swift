import AppKit
import Combine
import EndorfyCore
import SwiftUI

/// Puts the app's saved settings (theme, wallpaper, language, window frame) back when a development run
/// quits, so scripted runs never change what the user chose.
enum SettingsGuard {
    nonisolated(unsafe) private static var saved: [String: Any]?

    static func restoreOnExit() {
        guard saved == nil, let id = Bundle.main.bundleIdentifier else { return }
        saved = UserDefaults.standard.persistentDomain(forName: id) ?? [:]
        atexit {
            guard let id = Bundle.main.bundleIdentifier, let s = SettingsGuard.saved else { return }
            UserDefaults.standard.setPersistentDomain(s, forName: id)
            UserDefaults.standard.synchronize()
        }
    }
}

/// Development aid: with ENDORFY_SNAPSHOT_DIR set, walks through every screen and saves PNGs of the
/// app's own window, then quits. ENDORFY_SNAPSHOT_LIVE=1 uses the first connected keyboard (reads only)
/// instead of demo mode. Never active in normal use.
@MainActor
enum SnapshotDriver {
    private static var started = false

    static func runIfRequested(_ state: AppState) {
        let env = ProcessInfo.processInfo.environment
        guard !started, let dir = env["ENDORFY_SNAPSHOT_DIR"] else { return }
        started = true
        SettingsGuard.restoreOnExit()
        let live = env["ENDORFY_SNAPSHOT_LIVE"] == "1"
        let out = URL(fileURLWithPath: dir, isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        Task { @MainActor in
            func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
            @MainActor func shoot(_ name: String) {
                guard let view = NSApp.windows.first(where: { $0.isVisible })?.contentView,
                      let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
                view.cacheDisplay(in: view.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("\(name).png"))
            }
            if let w = NSApp.windows.first(where: { $0.isVisible }) { w.setContentSize(NSSize(width: 1500, height: 940)) }
            // ENDORFY_SNAPSHOT_SCRIPT="demo; page changekey; click 510 244; shoot x; key 0; ...": drives the UI with
            // real mouse and key events (window points, top-left origin) and captures every visible window.
            if let script = env["ENDORFY_SNAPSHOT_SCRIPT"] {
                state.themeMode = env["ENDORFY_SNAPSHOT_THEME"] ?? "light"
                // Clicks reach SwiftUI controls only in the key window of the active app.
                NSApp.activate(ignoringOtherApps: true)
                mainWindow?.makeKeyAndOrderFront(nil)
                await wait(1)
                for raw in script.split(separator: ";") {
                    let parts = raw.split(separator: " ").map(String.init)
                    guard let cmd = parts.first else { continue }
                    let args = parts.dropFirst().compactMap(Double.init)
                    switch cmd {
                    case "demo": state.openDemoDevice()
                    case "page": if let pg = Page(rawValue: parts[1]) { state.page = pg }
                    case "settings": state.openSettings()
                    case "connect":
                        for _ in 0..<20 where state.supportedKeyboards.isEmpty { await wait(0.25) }
                        if let kb = state.supportedKeyboards.first { await state.connect(kb) } else { NSLog("ENDORFY script: no keyboard") }
                    case "theme": state.themeMode = parts.count > 1 ? parts[1] : "light"
                    case "wallpaperpage": state.route = .wallpaper
                    case "wallpaper": state.wallpaperID = parts.count > 1 ? parts[1] : ""
                    case "size" where args.count == 2: mainWindow?.setContentSize(NSSize(width: args[0], height: args[1]))
                    case "wait": await wait(args.first ?? 0.5)
                    case "click" where args.count == 2:
                        postMouse(.leftMouseDown, x: args[0], y: args[1])
                        await wait(0.08)
                        postMouse(.leftMouseUp, x: args[0], y: args[1])
                    case "key" where args.count == 1: postKey(UInt16(args[0]))
                    case "tapkey": tapKey.send(parts.dropFirst().joined(separator: " "))
                    case "shoot":
                        for (i, w) in NSApp.windows.filter({ $0.isVisible }).enumerated() {
                            guard let view = w.contentView?.superview ?? w.contentView,
                                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
                            view.cacheDisplay(in: view.bounds, to: rep)
                            let name = i == 0 ? parts[1] : "\(parts[1])-window\(i)"
                            try? rep.representation(using: .png, properties: [:])?.write(to: out.appendingPathComponent("\(name).png"))
                        }
                    default: NSLog("ENDORFY script: unknown step %@", String(raw))
                    }
                    await wait(0.35)
                }
                exit(0)
            }
            // ENDORFY_SNAPSHOT_SIZES=1024x700,1920x1200: demo pages at each window size, for layout checks.
            if let sizes = env["ENDORFY_SNAPSHOT_SIZES"] {
                state.themeMode = "light"
                state.enterDemo()
                await wait(0.5)
                for spec in sizes.split(separator: ",") {
                    let wh = spec.split(separator: "x").compactMap { Double($0) }
                    guard wh.count == 2, let w = NSApp.windows.first(where: { $0.isVisible }) else { continue }
                    w.setContentSize(NSSize(width: wh[0], height: wh[1]))
                    state.route = .home
                    await wait(0.8)
                    shoot("\(spec)-00-devices")
                    state.openDemoDevice()
                    if env["ENDORFY_SNAPSHOT_SINGLECOLOR"] == "1" { state.session?.funcArea[FuncField.multicolor] = 0 }
                    for page in Page.allCases {
                        state.page = page
                        await wait(0.7)
                        shoot("\(spec)-\(page.rawValue)")
                        hitTestReport("\(spec)-\(page.rawValue)")
                    }
                    state.openSettings()
                    await wait(0.6)
                    shoot("\(spec)-settings")
                    hitTestReport("\(spec)-settings")
                    state.route = .wallpaper
                    await wait(0.6)
                    shoot("\(spec)-wallpaper")
                    state.route = .driver
                }
                exit(0)
            }
            state.themeMode = env["ENDORFY_SNAPSHOT_THEME"] ?? "light"
            await wait(1.5)
            shoot("01-start")
            if live {
                for _ in 0..<20 where state.hid.keyboards.isEmpty { await wait(0.25) }
                shoot("02-devices")
                guard let kb = state.hid.keyboards.sorted(by: { $0.productID < $1.productID }).first else {
                    NSLog("ENDORFY snapshot: no keyboard found")
                    exit(2)
                }
                await state.connect(kb)
                if let s = state.session {
                    NSLog("ENDORFY snapshot: func=%@", s.funcArea.map { String(format: "%02X", $0) }.joined(separator: " "))
                    NSLog("ENDORFY snapshot: firmware=%@ battery=%@", s.firmwareVersion, String(describing: s.battery))
                    if env["ENDORFY_TEST_BRIGHTNESS"] == "1" {
                        state.page = .lighting
                        await wait(1.0)
                        let ok = await brightnessRoundTrip(s, shoot: shoot)
                        exit(ok ? 0 : 3)
                    }
                }
            } else {
                state.enterDemo()
                await wait(0.8)
                shoot("02-devices")
                state.openDemoDevice()
            }
            await wait(1.2)
            for (i, page) in Page.allCases.enumerated() {
                state.page = page
                await wait(0.9)
                shoot(String(format: "%02d-%@", 3 + i, page.rawValue))
            }
            state.openSettings()
            await wait(0.8)
            shoot("10-settings")
            state.route = .wallpaper
            await wait(0.8)
            shoot("11-wallpaper")
            state.themeMode = "dark"
            state.route = .driver
            state.page = .lighting
            await wait(1.0)
            shoot("12-lighting-dark")
            state.themeMode = "light"
            exit(0)
        }
    }

    /// Key taps for scripted checks (see `KeyboardView`).
    static let tapKey = PassthroughSubject<String, Never>()

    private static var mainWindow: NSWindow? { NSApp.windows.first { $0.isVisible && $0.contentView is NSHostingView<AnyView> == false && $0.styleMask.contains(.titled) } }

    /// A mouse event at a point in window coordinates measured from the top-left corner.
    private static func postMouse(_ type: NSEvent.EventType, x: Double, y: Double) {
        guard let w = mainWindow, let h = w.contentView?.bounds.height else { return }
        if let ev = NSEvent.mouseEvent(with: type, location: NSPoint(x: x, y: h - y), modifierFlags: [],
                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber,
                                       context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1) {
            NSApp.postEvent(ev, atStart: false)
        }
    }

    private static func postKey(_ keyCode: UInt16) {
        guard let w = mainWindow else { return }
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let ev = NSEvent.keyEvent(with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                         windowNumber: w.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                                         isARepeat: false, keyCode: keyCode) {
                NSApp.postEvent(ev, atStart: false)
            }
        }
    }

    /// Layout check for the scaled canvas: every AppKit control on screen must receive a click at its centre.
    private static func hitTestReport(_ tag: String) {
        guard let win = NSApp.windows.first(where: { $0.isVisible }), let root = win.contentView, let frameView = root.superview else { return }
        var total = 0, ok = 0, sample = ""
        func walk(_ v: NSView) {
            if v is NSControl, !(v is NSScroller), !v.isHiddenOrHasHiddenAncestor {
                let r = v.convert(v.bounds, to: nil)
                let centre = CGPoint(x: r.midX, y: r.midY)
                if r.width > 2, r.height > 2, win.contentLayoutRect.contains(centre) {
                    total += 1
                    let hit = frameView.hitTest(frameView.convert(centre, from: nil))
                    if let hit, hit === v || hit.isDescendant(of: v) || (hit is NSControl && v.isDescendant(of: hit)) {
                        ok += 1
                        if sample.isEmpty { sample = "\(type(of: v)) frame \(Int(r.width))x\(Int(r.height)) bounds \(Int(v.bounds.width))x\(Int(v.bounds.height))" }
                    } else {
                        NSLog("ENDORFY hit: %@ MISS %@ at %@ -> %@", tag, String(describing: type(of: v)), NSStringFromRect(r), hit.map { String(describing: type(of: $0)) } ?? "nil")
                    }
                }
            }
            v.subviews.forEach(walk)
        }
        walk(root)
        NSLog("ENDORFY hit: %@ %d/%d controls OK %@", tag, ok, total, sample)
    }

    /// Hardware write check, run only on request: brightness 100 % → 75 % → original, through the same
    /// `setFunc` the slider uses, reading the functional area back from the keyboard after each write.
    /// Whatever happens, the original 64 bytes are written back at the end.
    private static func brightnessRoundTrip(_ s: KeyboardSession, shoot: (String) -> Void) async -> Bool {
        guard let link = s.link else { return false }
        func hex(_ a: [UInt8]) -> String { a.map { String(format: "%02X", $0) }.joined(separator: " ") }
        func readBack() async throws -> [UInt8] {
            try await link.read(.readFunc, total: s.profileSize, page: s.profileNumber)
        }
        do {
            let original = try await readBack()
            NSLog("ENDORFY test: before  %@", hex(original))
            let before = original[FuncField.brightness]
            let target: UInt8 = before == 3 ? 2 : 3
            shoot("t1-before")
            try await s.setFunc([(FuncField.brightness, target)])
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            let changed = try await readBack()
            NSLog("ENDORFY test: changed %@", hex(changed))
            var expected = original
            expected[FuncField.brightness] = target
            let changeOK = changed == expected
            NSLog("ENDORFY test: brightness %d -> %d, read back %d: %@", before, target, changed[FuncField.brightness], changeOK ? "OK" : "MISMATCH")
            shoot("t2-changed")
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            try await s.setFunc(Array(original.enumerated().map { ($0.offset, $0.element) }))
            let restored = try await readBack()
            NSLog("ENDORFY test: restored %@", hex(restored))
            let restoreOK = restored == original
            NSLog("ENDORFY test: restore %@", restoreOK ? "OK (all 64 bytes match)" : "MISMATCH")
            shoot("t3-restored")
            return changeOK && restoreOK
        } catch {
            NSLog("ENDORFY test: error %@", error.localizedDescription)
            return false
        }
    }
}
