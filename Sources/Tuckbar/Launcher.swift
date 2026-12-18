import Foundation

struct AppGroup: Identifiable {
    let id: String
    let symbol: String
    let members: [String]

    static let presets = [
        AppGroup(id: "写作", symbol: "pencil.tip", members: [
            "com.apple.TextEdit", "com.apple.Notes", "com.apple.Preview"
        ]),
        AppGroup(id: "阅读", symbol: "book", members: [
            "com.apple.Safari", "com.apple.iBooksX", "com.apple.Preview"
        ]),
        AppGroup(id: "开发", symbol: "chevron.left.forwardslash.chevron.right", members: [
            "com.apple.Terminal", "com.apple.dt.Xcode", "com.apple.ActivityMonitor"
        ]),
        AppGroup(id: "影音", symbol: "play.circle", members: [
            "com.apple.Music", "com.apple.TV", "com.apple.QuickTimePlayerX"
        ]),
        AppGroup(id: "工具", symbol: "slider.horizontal.3", members: [
            "com.apple.calculator", "com.apple.Dictionary", "com.apple.systempreferences"
        ])
    ]
}

struct RunningApp: Identifiable, Equatable {
    let id: String
    let pid: Int32
    let url: URL
    let isFrontmost: Bool
}

/// Preserve the order of surviving apps. Multiple processes share one tile,
/// with the foreground process preferred as the target.
func orderedApps(previous: [RunningApp], snapshot: [RunningApp]) -> [RunningApp] {
    var remaining = Dictionary(snapshot.map { ($0.id, $0) }, uniquingKeysWith: {
        $1.isFrontmost ? $1 : $0
    })
    return (previous + snapshot).compactMap { remaining.removeValue(forKey: $0.id) }
}

enum LaunchTarget: Equatable {
    case running(Int32)
    case installed(URL)
    case missing

    static func resolve(id: String, running: [RunningApp], installed: (String) -> URL?) -> Self {
        if let app = running.first(where: { $0.id == id }) { return .running(app.pid) }
        return installed(id).map(Self.installed) ?? .missing
    }
}
