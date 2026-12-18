import Foundation

struct AppGroup: Identifiable, Codable, Equatable {
    let id: String
    var name: String
    var symbol: String
    var members: [String]
    var saved: [String]
    var windows: [String: SavedWindow]?

    init(id: String = UUID().uuidString, name: String, symbol: String = "folder",
         members: [String] = [], saved: [String] = []) {
        self.id = id
        self.name = name
        self.symbol = symbol
        self.members = members
        self.saved = saved
    }

    mutating func add(_ ids: [String]) {
        for id in ids where !id.isEmpty && !members.contains(id) { members.append(id) }
    }

    mutating func remove(_ id: String) {
        members.removeAll { $0 == id }
        saved.removeAll { $0 == id }
        windows?[id] = nil
    }

    mutating func toggleSaved(_ id: String) {
        guard members.contains(id) else { return }
        if saved.contains(id) {
            saved.removeAll { $0 == id }
            windows?[id] = nil
        }
        else if saved.count < 2 { saved.append(id) }
    }

    static let presets = [
        AppGroup(id: "write", name: "写作", symbol: "pencil.tip", members: [
            "com.apple.TextEdit", "com.apple.Notes", "com.apple.Preview"
        ], saved: ["com.apple.TextEdit", "com.apple.Notes"]),
        AppGroup(id: "read", name: "阅读", symbol: "book", members: [
            "com.apple.Safari", "com.apple.iBooksX", "com.apple.Preview"
        ]),
        AppGroup(id: "dev", name: "开发", symbol: "chevron.left.forwardslash.chevron.right", members: [
            "com.apple.Terminal", "com.apple.dt.Xcode", "com.apple.ActivityMonitor"
        ]),
        AppGroup(id: "media", name: "影音", symbol: "play.circle", members: [
            "com.apple.Music", "com.apple.TV", "com.apple.QuickTimePlayerX"
        ]),
        AppGroup(id: "tools", name: "工具", symbol: "slider.horizontal.3", members: [
            "com.apple.calculator", "com.apple.Dictionary", "com.apple.systempreferences"
        ])
    ]
}

/// A nil parent identifies a group. Members are ordered only within their own group.
struct Position: Codable, Equatable, Sendable {
    let parent: String?
    let id: String

    init(_ id: String, in parent: String? = nil) {
        self.id = id
        self.parent = parent
    }
}

struct GroupLayout: Codable, Equatable {
    private(set) var version = 1
    var groups = AppGroup.presets

    var valid: Bool {
        let ids = groups.map(\.id)
        guard version == 1, !ids.isEmpty, Set(ids).count == ids.count,
              Set(groups.map(\.name)).count == groups.count else { return false }
        return groups.allSatisfy { group in
            let members = Set(group.members)
            return !group.id.isEmpty && !group.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                && members.count == group.members.count && !members.contains("")
                && group.saved.count <= 2 && Set(group.saved).count == group.saved.count
                && members.isSuperset(of: group.saved)
                && (group.windows ?? [:]).allSatisfy { group.saved.contains($0.key) && $0.value.valid }
        }
    }

    func group(_ id: String) -> AppGroup? { groups.first { $0.id == id } }

    mutating func edit(_ id: String, _ update: (inout AppGroup) -> Void) {
        guard let index = groups.firstIndex(where: { $0.id == id }) else { return }
        update(&groups[index])
    }

    mutating func remove(_ id: String) {
        guard groups.count > 1 else { return }
        groups.removeAll { $0.id == id }
    }

    func neighbor(_ item: Position, offset: Int) -> Position? {
        let order: [String]
        if let parent = item.parent { order = group(parent)?.members ?? [] }
        else { order = groups.map(\.id) }
        guard let index = order.firstIndex(of: item.id), order.indices.contains(index + offset) else { return nil }
        return Position(order[index + offset], in: item.parent)
    }

    mutating func move(_ item: Position, to target: Position) {
        guard item.parent == target.parent, item.id != target.id else { return }
        if let parent = item.parent {
            edit(parent) { group in
                guard let from = group.members.firstIndex(of: item.id),
                      let to = group.members.firstIndex(of: target.id) else { return }
                group.members.insert(group.members.remove(at: from), at: to)
            }
        } else {
            guard let from = groups.firstIndex(where: { $0.id == item.id }),
                  let to = groups.firstIndex(where: { $0.id == target.id }) else { return }
            groups.insert(groups.remove(at: from), at: to)
        }
    }
}

/// Only explicit edits write to disk. Never replace an unreadable or newer layout.
struct LayoutStore {
    private let file: URL
    private let readOnly: Bool
    private(set) var layout = GroupLayout()
    private(set) var warning: String?

    init(file: URL = URL.applicationSupportDirectory.appending(path: "Tuckbar/groups.json")) {
        self.file = file
        do {
            let loaded = try JSONDecoder().decode(GroupLayout.self, from: Data(contentsOf: file))
            guard loaded.valid else { throw CocoaError(.fileReadCorruptFile) }
            layout = loaded
            readOnly = false
        } catch CocoaError.fileReadNoSuchFile {
            readOnly = false
        } catch {
            readOnly = true
            warning = "无法读取原布局，已保留原文件。调整仅本次有效。"
        }
    }

    @discardableResult
    mutating func change(_ apply: (inout GroupLayout) -> Void) -> Bool {
        var next = layout
        apply(&next)
        guard next != layout, next.valid else { return false }
        layout = next
        guard !readOnly else { return true }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            try JSONEncoder().encode(next).write(to: file, options: .atomic)
            warning = nil
        } catch {
            warning = "未能保存布局，调整仅本次有效。"
        }
        return true
    }
}
