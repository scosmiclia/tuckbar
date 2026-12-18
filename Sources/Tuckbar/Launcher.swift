import Foundation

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

/// A request already handed to macOS cannot be withdrawn. Stop before the next one.
struct ResumeResult: Equatable {
    var failed: [String] = []
    var cancelled = false

    @MainActor
    static func run(_ ids: [String], launch: (String) async -> Bool) async -> Self {
        var result = Self()
        // Activate the first selection last so it ends up in front, as in the prototype.
        for id in ids.reversed() {
            if Task.isCancelled { break }
            if !(await launch(id)) { result.failed.append(id) }
        }
        result.cancelled = Task.isCancelled
        return result
    }
}
