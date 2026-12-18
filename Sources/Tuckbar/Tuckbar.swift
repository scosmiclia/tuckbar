import SwiftUI

private final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var editor: NSWindow?
    private let workspace = Workspace()
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let panel = ShelfPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let icon = NSImage(systemSymbolName: "rectangle.3.group", accessibilityDescription: "Tuckbar") {
            status.button?.image = icon
        } else {
            status.length = NSStatusItem.variableLength
            status.button?.title = "Tuckbar"
        }
        let menu = NSMenu()
        menu.addItem(withTitle: "显示或隐藏启动器", action: #selector(toggle), keyEquivalent: "").target = self
        menu.addItem(withTitle: "整理分组…", action: #selector(organize), keyEquivalent: "").target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 Tuckbar", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        status.menu = menu

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .ignoresCycle]
        show()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if panel.isVisible { show() }
    }

    @objc private func toggle() {
        if panel.isVisible { hide() } else { show() }
    }

    @objc private func organize() {
        if let first = workspace.store.layout.groups.first { edit(first.id) }
    }

    private func edit(_ id: String) {
        workspace.group = nil
        let window = editor ?? NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 440),
                                        styleMask: [.titled, .closable, .resizable],
                                        backing: .buffered, defer: false)
        window.title = "整理分组"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: GroupEditor(workspace: workspace, selection: id))
        if editor == nil { window.center() }
        editor = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    private func hide() {
        workspace.cancelResume()
        panel.orderOut(nil)
        workspace.group = nil
    }

    private func show() {
        guard let screen = status.button?.window?.screen ?? NSScreen.main else { return }
        let frame = screen.visibleFrame.insetBy(dx: 12, dy: 10)
        workspace.refresh()
        let view = Shelf(workspace: workspace, maxWidth: frame.width, edit: { [weak self] in self?.edit($0) }) { [weak self] size in
            self?.place(size, in: frame)
        } dismiss: { [weak self] in self?.hide() }
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        panel.contentView = host
        place(host.fittingSize, in: frame)
        panel.makeKeyAndOrderFront(nil)
    }

    private func place(_ size: CGSize, in frame: CGRect) {
        let origin = CGPoint(x: (frame.midX - size.width / 2).rounded(), y: frame.minY)
        panel.setFrame(CGRect(origin: origin, size: size), display: true)
    }
}

@main
enum Tuckbar {
    @MainActor static func main() {
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
