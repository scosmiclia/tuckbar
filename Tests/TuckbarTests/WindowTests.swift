import Foundation
import Testing
@testable import Tuckbar

private let primary = DisplayArea(number: 7, bounds: CGRect(x: 0, y: 32, width: 1200, height: 800))
private let left = DisplayArea(number: 9, bounds: CGRect(x: -1500, y: -120, width: 1500, height: 1000))

@Test func restoreAcrossDisplaysAndUnplug() throws {
    let rect = CGRect(x: -1350, y: -20, width: 750, height: 500)
    let saved = try #require(SavedWindow(frame: rect, areas: [primary, left], document: nil))
    #expect(saved.display == left.number)
    #expect(saved.frame(in: [primary, left]) == rect)
    #expect(saved.frame(in: [primary]) == CGRect(x: 120, y: 112, width: 600, height: 400))
    #expect(saved.frame(in: []) == nil)
}

@Test func oversizedWindowIsClamped() throws {
    let huge = CGRect(x: -80, y: 0, width: 2200, height: 1800)
    let saved = try #require(SavedWindow(frame: huge, areas: [primary], document: nil))
    #expect(saved.frame(in: [primary]) == primary.bounds)
    #expect(SavedWindow(frame: .zero, areas: [primary], document: nil) == nil)
}

@Test func windowMetadataFollowsSelection() throws {
    var layout = GroupLayout()
    let group = try #require(layout.groups.first)
    let id = try #require(group.saved.first)
    let saved = try #require(SavedWindow(frame: primary.bounds, areas: [primary], document: nil))
    layout.edit(group.id) { $0.windows = [id: saved] }
    let decoded = try JSONDecoder().decode(GroupLayout.self, from: JSONEncoder().encode(layout))
    #expect(decoded.valid && decoded == layout)
    layout.edit(group.id) { $0.toggleSaved(id) }
    #expect(layout.group(group.id)?.windows?[id] == nil)
    layout.edit(group.id) { $0.windows = [id: saved] }
    #expect(!layout.valid)
}

@Test func rejectRemoteAndMissingDocuments() throws {
    let remote = try #require(URL(string: "https://example.invalid/demo.txt"))
    #expect(!SavedWindow.local(remote))
    #expect(!SavedWindow.readable(remote))
    #expect(!SavedWindow.readable(FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)))
}
