import SwiftUI
import Combine

func shelfOrigin(size: CGSize, screen: CGRect, available: CGRect) -> CGPoint {
    let centered = (screen.midX - size.width / 2).rounded()
    return CGPoint(x: max(available.minX, min(centered, available.maxX - size.width)), y: available.minY)
}

private final class ShelfPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var shortcut: ((String) -> Bool)?

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if event.type == .keyDown, modifiers.isEmpty, !event.isARepeat, let key = event.charactersIgnoringModifiers?.lowercased(),
           shortcut?(key) == true { return true }
        return super.performKeyEquivalent(with: event)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private var editor: NSWindow?
    private var settings: NSWindow?
    private let tray = NSPopover()
    private let activity = ActivityCenter()
    private var subscriptions = Set<AnyCancellable>()
    private var display: UInt32?
    private let top = ShelfPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                                 backing: .buffered, defer: false)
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
        status.button?.target = self
        status.button?.action = #selector(toggleTray)
        tray.behavior = .transient
        tray.delegate = self
        top.delegate = self
        for surface in [panel, top] {
            surface.isOpaque = false
            surface.backgroundColor = .clear
            surface.hidesOnDeactivate = false
            surface.level = .floating
            surface.isReleasedWhenClosed = false
            surface.collectionBehavior = [.canJoinAllSpaces, .canJoinAllApplications, .ignoresCycle]
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil
        )
        panel.shortcut = { [weak self] key in
            guard let self else { return false }
            switch key {
            case "m": toggleTray()
            case "a" where workspace.options.top: activity.expanded.toggle()
            case "d":
                let dark = panel.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                workspace.options.theme = dark ? .light : .dark
            default: return false
            }
            return true
        }
        workspace.optionsChanged = { [weak self] previous in self?.configure(previous) }
        workspace.objectWillChange.merge(with: activity.objectWillChange)
            .sink { [weak self] _ in
                Task { @MainActor in self?.syncActivity() }
            }.store(in: &subscriptions)
        configure(nil)
        show()
    }

    private func configure(_ previous: DesktopOptions?) {
        let options = workspace.options
        switch options.theme {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
        if previous?.sound != options.sound || previous?.music != options.music ||
            previous?.signals != options.signals || previous?.top != options.top {
            activity.configure(sound: options.top && options.sound, music: options.top && options.music,
                               signals: options.top && options.signals)
        }
        if !options.top { activity.expanded = false }
        tray.animates = options.animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    private var screen: NSScreen? {
        if let display, let selected = NSScreen.screens.first(where: { $0.tuckbarNumber == display }) {
            return selected
        }
        return status.button?.window?.screen ?? NSScreen.main ?? NSScreen.screens.first
    }

    @objc private func spaceChanged(_ notification: Notification) {
        tray.close()
        if workspace.group != nil { workspace.group = nil }
        activity.expanded = false
        workspace.refresh()
    }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        tray.close()
        top.orderOut(nil)
        top.contentView = nil
        if panel.isVisible { show(focus: false) }
        syncActivity()
    }

    @objc private func toggleTray() {
        guard let button = status.button else { return }
        if tray.isShown { tray.close(); return }
        let screens = NSScreen.screens
        let current = screen?.tuckbarNumber
        let view = MenuTray(workspace: workspace, activity: activity, visible: panel.isVisible,
                            displays: screens.map(\.localizedName),
                            selected: screens.firstIndex(where: { $0.tuckbarNumber == current })) { [weak self] action in
            guard let self else { return }
            tray.close()
            switch action {
            case .close: break
            case .shelf: if panel.isVisible { hide() } else { show() }
            case .activity: activity.expanded.toggle()
            case .preferences: preferences()
            case .quit: NSApp.terminate(nil)
            case .edit: if let first = workspace.store.layout.groups.first { edit(first.id) }
            case .screen(let index):
                guard screens.indices.contains(index) else { return }
                display = screens[index].tuckbarNumber
                top.contentView = nil
                if panel.isVisible { show() }
                syncActivity()
            case .resume(let group): workspace.resume(group)
            case .open(let id): Task { await self.workspace.open(id) }
            case .locate(let group, let app): workspace.bindDocument(groupID: group, appID: app)
            }
        }
        tray.contentViewController = NSHostingController(rootView: view)
        tray.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func popoverDidClose(_ notification: Notification) {
        tray.contentViewController = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        if activity.expanded { activity.expanded = false }
    }

    private func preferences() {
        if settings == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: Preferences(workspace: workspace)))
            window.title = "Tuckbar 设置"
            window.isReleasedWhenClosed = false
            window.center()
            settings = window
        }
        NSApp.activate()
        settings?.makeKeyAndOrderFront(nil)
    }

    private func syncActivity() {
        guard workspace.options.top, let screen,
              activity.current(in: workspace) != .quiet else {
            top.orderOut(nil)
            return
        }
        if top.contentView == nil {
            let view = ActivityBar(workspace: workspace, center: activity, notch: screen.tuckbarCutout) { [weak self] size in
                self?.placeActivity(size)
            }
            let host = NSHostingView(rootView: view)
            host.sizingOptions = []
            top.contentView = host
        }
        if let host = top.contentView { placeActivity(host.fittingSize) }
        if activity.expanded && !top.isKeyWindow { top.makeKeyAndOrderFront(nil) }
        else if !top.isVisible { top.orderFrontRegardless() }
        if !activity.expanded && top.isKeyWindow { top.resignKey() }
    }

    private func placeActivity(_ size: CGSize) {
        guard let screen, size.width > 0, size.height > 0 else { return }
        let inset = max(screen.safeAreaInsets.top, screen.frame.maxY - screen.visibleFrame.maxY)
        let edge = screen.frame.maxY - inset - (screen.tuckbarCutout > 0 ? 0 : 6)
        top.setFrame(CGRect(x: (screen.frame.midX - size.width / 2).rounded(), y: edge - size.height,
                            width: size.width, height: size.height), display: true)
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

    private func show(focus: Bool = true) {
        guard let screen else { return }
        let bounds = screen.frame
        let frame = screen.visibleFrame.insetBy(dx: 12, dy: 6)
        workspace.refresh()
        let place: (CGSize) -> Void = { [weak panel] size in
            let origin = shelfOrigin(size: size, screen: bounds, available: frame)
            panel?.setFrame(CGRect(origin: origin, size: size), display: true)
        }
        let view = Shelf(workspace: workspace, maxWidth: frame.width, edit: { [weak self] in self?.edit($0) },
                         resize: place, dismiss: { [weak self] in self?.hide() })
        let host = NSHostingView(rootView: view)
        host.sizingOptions = []
        panel.contentView = host
        place(host.fittingSize)
        if focus { panel.makeKeyAndOrderFront(nil) }
    }
}

private extension NSScreen {
    var tuckbarNumber: UInt32? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    var tuckbarCutout: CGFloat {
        guard safeAreaInsets.top > 0, let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea else { return 0 }
        return max(0, right.minX - left.maxX)
    }
}

@main
enum Tuckbar {
    @MainActor static func main() {
        let args = CommandLine.arguments
        if args.count == 3, args[1] == "signal", Signal(args[2]) != nil {
            DistributedNotificationCenter.default().postNotificationName(
                ActivityCenter.notification, object: args[2], userInfo: nil, deliverImmediately: true
            )
            return
        }
        if args.dropFirst().first == "signal" {
            print("signal download:0…100 | waiting | interrupted | brightness:0…100 | clear")
            exit(64)
        }
        let application = NSApplication.shared
        let delegate = AppDelegate()
        application.setActivationPolicy(.accessory)
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}
