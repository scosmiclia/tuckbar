import AppKit

// Run in the CI login session only. Inspect the geometry of our own process.
guard ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true" else { exit(64) }
let binary = URL(fileURLWithPath: ".build/Tuckbar.app/Contents/MacOS/Tuckbar")
let process = Process()
process.executableURL = binary
try process.run()
defer {
    if process.isRunning { process.terminate() }
}
func shelfVisible(_ pid: pid_t) -> Bool {
    let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
    guard let windows = info as? [[String: Any]] else { return false }
    return windows.contains { window in
        guard (window[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == pid,
              let frame = window[kCGWindowBounds as String] as? [String: NSNumber] else { return false }
        return (frame["Width"]?.intValue ?? 0) >= 200 && (frame["Height"]?.intValue ?? 0) >= 50
    }
}
for _ in 0..<60 {
    if !process.isRunning || shelfVisible(process.processIdentifier) { break }
    Thread.sleep(forTimeInterval: 0.2)
}
Thread.sleep(forTimeInterval: 1)
guard process.isRunning, shelfVisible(process.processIdentifier) else {
    throw CocoaError(.executableLoad)
}
print("Packaged launcher displayed a shelf-sized window")
