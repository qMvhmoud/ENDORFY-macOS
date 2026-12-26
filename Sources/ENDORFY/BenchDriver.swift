import AppKit
import EndorfyCore
import IOKit

/// Development aid: ENDORFY_BENCH=1 measures the app's own CPU, memory and GPU use on every screen and
/// under rapid interaction, prints one line per phase, then quits. It runs in demo mode, so nothing is
/// written to a keyboard.
@MainActor
enum BenchDriver {
    private static var started = false

    static func runIfRequested(_ state: AppState) -> Bool {
        let env = ProcessInfo.processInfo.environment
        guard env["ENDORFY_BENCH"] == "1" else { return false }
        guard !started else { return true }
        started = true
        SettingsGuard.restoreOnExit()
        let hold = Double(env["ENDORFY_BENCH_HOLD"] ?? "") ?? 8
        Task { @MainActor in
            func wait(_ s: Double) async { try? await Task.sleep(nanoseconds: UInt64(s * 1_000_000_000)) }
            let win = NSApp.windows.first(where: { $0.isVisible })
            win?.setContentSize(NSSize(width: 1500, height: 940))
            state.themeMode = "light"
            state.wallpaperID = ""
            await wait(2)
            var rows: [String] = []
            func phase(_ name: String, _ seconds: Double, _ body: (() async -> Void)? = nil) async {
                let a = Sample.now()
                if let body { await body() } else { await wait(seconds) }
                let b = Sample.now()
                let wall = b.wall - a.wall
                let row = String(format: "%-22@ cpu %5.1f%%  gpu %6.2f ms/s  mem %6.1f MB  peak %6.1f MB",
                                 name as NSString, (b.cpu - a.cpu) / wall * 100, (b.gpu - a.gpu) / 1e6 / wall,
                                 b.footprint / 1e6, b.peak / 1e6)
                rows.append(row)
                NSLog("ENDORFY bench: %@", row)
            }
            if let only = env["ENDORFY_BENCH_ONLY"] {
                // Repeat one interaction for 20 s, for profiling with `sample`.
                state.openDemoDevice()
                state.page = only == "pages" ? .lighting : (only == "remap" ? .changekey : .lighting)
                await wait(1.5)
                NSLog("ENDORFY bench: begin %@", only)
                for i in 0..<600 {
                    switch only {
                    case "drag":
                        state.session?.funcArea[FuncField.brightness] = UInt8(i % 5)
                        state.session?.funcArea[6] = UInt8((i * 7) % 256)
                    case "resize":
                        win?.setContentSize(i % 2 == 0 ? NSSize(width: 1200, height: 760) : NSSize(width: 1700, height: 1000))
                    default:
                        if i % 6 == 0 { state.page = Page.allCases[(i / 6) % Page.allCases.count] }
                    }
                    await wait(1.0 / 30)
                }
                exit(0)
            }
            await phase("home (idle)", hold)
            state.openDemoDevice()
            await wait(1.5)
            for page in Page.allCases {
                state.page = page
                await wait(0.8)
                await phase("\(page.rawValue) (idle)", hold)
            }
            state.openSettings()
            await wait(0.8)
            await phase("settings (idle)", hold)
            state.route = .wallpaper
            await wait(0.8)
            await phase("wallpaper (idle)", hold)
            state.wallpaperID = "dark01"
            state.wallpaperBlur = 20
            state.route = .driver
            state.page = .lighting
            await wait(1)
            await phase("lighting+wallpaper", hold)
            state.wallpaperID = ""
            state.wallpaperBlur = 0
            await wait(1)
            await phase("drag sliders 30/s", 6) {
                for i in 0..<180 {
                    guard let s = state.session else { break }
                    s.funcArea[FuncField.brightness] = UInt8(i % 5)
                    s.funcArea[6] = UInt8((i * 7) % 256)
                    s.funcArea[7] = UInt8((i * 13) % 256)
                    await wait(1.0 / 30)
                }
            }
            await phase("resize window 30/s", 6) {
                for i in 0..<180 {
                    win?.setContentSize(i % 2 == 0 ? NSSize(width: 1200, height: 760) : NSSize(width: 1700, height: 1000))
                    await wait(1.0 / 30)
                }
                win?.setContentSize(NSSize(width: 1500, height: 940))
            }
            await phase("switch pages 5/s", 6) {
                for i in 0..<30 {
                    state.page = Page.allCases[i % Page.allCases.count]
                    await wait(0.2)
                }
            }
            state.page = .lighting
            await wait(1)
            await phase("after stress (idle)", hold)
            print(rows.joined(separator: "\n"))
            fflush(stdout)
            exit(0)
        }
        return true
    }

    struct Sample {
        var wall: Double, cpu: Double, gpu: Double, footprint: Double, peak: Double

        static func now() -> Sample {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            let cpu = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
                + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1e6
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
            let kr = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
                }
            }
            let fp = kr == KERN_SUCCESS ? Double(info.phys_footprint) : 0
            let peak = kr == KERN_SUCCESS ? Double(info.ledger_phys_footprint_peak) : 0
            return Sample(wall: Date().timeIntervalSince1970, cpu: cpu, gpu: gpuNanoseconds(), footprint: fp, peak: peak)
        }

        /// Sum of accumulatedGPUTime over this process's GPU clients, as the IORegistry reports it.
        static func gpuNanoseconds() -> Double {
            var iter: io_iterator_t = 0
            guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOAccelerator"), &iter) == KERN_SUCCESS else { return 0 }
            defer { IOObjectRelease(iter) }
            let me = "pid \(getpid()),"
            var total = 0.0
            var accel = IOIteratorNext(iter)
            while accel != 0 {
                var children: io_iterator_t = 0
                if IORegistryEntryGetChildIterator(accel, kIOServicePlane, &children) == KERN_SUCCESS {
                    var child = IOIteratorNext(children)
                    while child != 0 {
                        if let creator = IORegistryEntryCreateCFProperty(child, "IOUserClientCreator" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String,
                           creator.hasPrefix(me),
                           let usage = IORegistryEntryCreateCFProperty(child, "AppUsage" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [[String: Any]] {
                            for u in usage { total += (u["accumulatedGPUTime"] as? NSNumber)?.doubleValue ?? 0 }
                        }
                        IOObjectRelease(child)
                        child = IOIteratorNext(children)
                    }
                    IOObjectRelease(children)
                }
                IOObjectRelease(accel)
                accel = IOIteratorNext(iter)
            }
            return total
        }
    }
}
