import Foundation
import Testing
@testable import Tuckbar

private func withLayoutFile(_ test: (URL) throws -> Void) throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try test(directory.appending(path: "groups.json"))
}

@Test func roundTripGroupOrderMembersAndSelection() throws {
    try withLayoutFile { file in
        var store = LayoutStore(file: file)
        #expect(store.warning == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let group = AppGroup(id: "travel", name: "旅程", symbol: "globe")
        store.change { $0.groups.append(group) }
        store.change {
            $0.edit("travel") {
                $0.add(["demo.map", "demo.notes", "demo.map", "", "demo.weather"])
                $0.toggleSaved("demo.notes")
                $0.toggleSaved("demo.map")
                $0.toggleSaved("demo.weather")
                $0.name = "旅行"
            }
            $0.move(Position("travel"), to: Position("write"))
            $0.move(Position("demo.map", in: "travel"), to: Position("demo.weather", in: "travel"))
        }
        #expect(store.warning == nil)
        let restored = LayoutStore(file: file)
        #expect(restored.layout == store.layout)
        let first = try #require(restored.layout.groups.first)
        #expect(first.id == "travel")
        #expect(first.name == "旅行")
        #expect(first.symbol == "globe")
        #expect(first.members == ["demo.notes", "demo.weather", "demo.map"])
        #expect(first.saved == ["demo.notes", "demo.map"])
        let bytes = try String(contentsOf: file, encoding: .utf8)
        #expect(!bytes.contains(file.path))
        #expect(!bytes.contains("pid"))
    }
}

@Test func removeCleansSelectionWithoutAffectingOtherGroups() {
    var layout = GroupLayout()
    layout.groups = [
        AppGroup(id: "a", name: "甲", members: ["demo.ink"], saved: ["demo.ink"]),
        AppGroup(id: "b", name: "乙", members: ["demo.ink"], saved: ["demo.ink"])
    ]
    layout.edit("a") { $0.remove("demo.ink") }
    #expect(layout.group("a")?.saved == [])
    #expect(layout.group("a")?.members == [])
    #expect(layout.group("b")?.saved == ["demo.ink"])
    layout.remove("a")
    layout.remove("b")
    #expect(layout.groups.map(\.id) == ["b"])
}

@Test func dragAndKeyboardRespectScopeAndBoundaries() throws {
    var layout = GroupLayout()
    let original = layout
    let first = Position("write")
    let app = Position("com.apple.TextEdit", in: "write")
    #expect(layout.neighbor(first, offset: -1) == nil)
    #expect(layout.neighbor(Position("tools"), offset: 1) == nil)
    #expect(layout.neighbor(app, offset: -1) == nil)
    layout.move(app, to: Position("com.apple.Preview", in: "read"))
    layout.move(first, to: app)
    layout.move(first, to: first)
    layout.move(Position("removed"), to: first)
    #expect(layout == original)
    let second = try #require(layout.neighbor(first, offset: 1))
    layout.move(first, to: second)
    #expect(layout.groups[1].id == first.id)
    let next = try #require(layout.neighbor(app, offset: 1))
    layout.move(app, to: next)
    #expect(layout.group("write")?.members[1] == app.id)
}

@Test func noWriteOnInvalidOrUnchangedEdit() throws {
    try withLayoutFile { file in
        var store = LayoutStore(file: file)
        #expect(!store.change { $0.move(Position("write"), to: Position("write")) })
        #expect(!store.change { $0.groups = [] })
        #expect(!store.change { $0.groups.append(AppGroup.presets[0]) })
        #expect(!store.change { $0.edit("read") { $0.name = "   " } })
        #expect(!store.change { $0.edit("read") { $0.saved = ["missing"] } })
        #expect(!store.change { $0.edit("read") { $0.saved = $0.members } })
        #expect(store.layout == GroupLayout())
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }
}

@Test func protectInvalidOrFutureFile() throws {
    try withLayoutFile { file in
        let encoded = try JSONEncoder().encode(GroupLayout())
        let future = String(decoding: encoded, as: UTF8.self)
            .replacingOccurrences(of: "\"version\":1", with: "\"version\":2")
        #expect(future.contains("\"version\":2"))
        for contents in [Data("bad JSON".utf8), Data(future.utf8)] {
            try contents.write(to: file)
            var store = LayoutStore(file: file)
            #expect(store.warning != nil)
            store.change { $0.remove("write") }
            #expect(store.layout.group("write") == nil)
            let preserved = try Data(contentsOf: file)
            #expect(preserved == contents)
        }
    }
}

@Test func saveFailureLeavesEditsInMemoryAndNextWriteRetries() throws {
    try withLayoutFile { file in
        var store = LayoutStore(file: file)
        try FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
        store.change { $0.remove("write") }
        #expect(store.warning != nil)
        #expect(store.layout.group("write") == nil)
        try FileManager.default.removeItem(at: file)
        store.change { $0.remove("dev") }
        #expect(store.warning == nil)
        #expect(LayoutStore(file: file).layout == store.layout)
    }
}

@MainActor @Test func partialFailureStillOpensAvailableApps() async {
    var attempts: [String] = []
    let outcome = await ResumeResult.run(["demo.ink", "demo.missing"]) { id in
        attempts.append(id)
        return id == "demo.ink"
    }
    #expect(attempts == ["demo.missing", "demo.ink"])
    #expect(outcome.failed == ["demo.missing"])
    #expect(!outcome.cancelled)
}

@MainActor @Test func cancellationDoesNotOpenNextApp() async {
    let task = Task { @MainActor in
        var attempts: [String] = []
        let outcome = await ResumeResult.run(["demo.orbit", "demo.ink"]) { id in
            attempts.append(id)
            withUnsafeCurrentTask { $0?.cancel() }
            return true
        }
        #expect(attempts == ["demo.ink"])
        #expect(outcome.cancelled)
    }
    await task.value
}

@MainActor @Test func firstSelectedAppFinishesInFront() async {
    var attempts: [String] = []
    let outcome = await ResumeResult.run(["demo.ink", "demo.orbit"]) { id in
        attempts.append(id)
        return true
    }
    #expect(attempts == ["demo.orbit", "demo.ink"])
    #expect(outcome == ResumeResult())
}
