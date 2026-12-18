import SwiftUI
import Testing
@testable import Tuckbar

/// Exercise real AppKit layout with synthetic state on hosted Macs.
@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["GITHUB_ACTIONS"] == "true"))
func desktopSurfacesFit() throws {
    _ = NSApplication.shared
    let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: file) }
    let workspace = Workspace(store: LayoutStore(file: file), options: DesktopOptions())
    let center = ActivityCenter()
    func size<V: View>(_ view: V) -> CGSize {
        let host = NSHostingView(rootView: view)
        host.layoutSubtreeIfNeeded()
        return host.fittingSize
    }

    workspace.change { layout in
        for i in 0..<14 { layout.groups.append(AppGroup(name: "Group \(i)")) }
    }
    let shelf = size(Shelf(workspace: workspace, maxWidth: 360, edit: { _ in }, resize: { _ in }, dismiss: {}))
    #expect(shelf.width > 200 && shelf.width <= 360)
    #expect(shelf.height >= 50 && shelf.height < 100)
    let menu = size(MenuTray(workspace: workspace, activity: center, visible: true,
                             displays: ["A", "B"], selected: 0, action: { _ in }))
    #expect(menu.width == 306)
    #expect(menu.height > 100 && menu.height < 500)
    center.expanded = true
    let deck = size(ActivityBar(workspace: workspace, center: center, notch: 172, resize: { _ in }))
    #expect(deck.width == 334)
    #expect(deck.height > 40)
}
