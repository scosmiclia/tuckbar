import AppKit
import SwiftUI

@MainActor
final class Workspace: NSObject, ObservableObject {
    @Published private(set) var store = LayoutStore()
    @Published private(set) var activeGroup: String?
    @Published private(set) var resuming: String?
    private var resumeTask: Task<Void, Never>?

    var busy: Bool { opening != nil || resuming != nil }

    func change(_ apply: (inout GroupLayout) -> Void) {
        let previous = activeGroup.flatMap { store.layout.group($0) }
        guard !busy, store.change(apply) else { return }
        if let group, store.layout.group(group) == nil { self.group = nil }
        if let previous, previous.saved != store.layout.group(previous.id)?.saved { activeGroup = nil }
    }

    @discardableResult
    func move(_ from: Position, to: Position) -> Bool {
        guard !busy else { return false }
        return store.change { $0.move(from, to: to) }
    }

    @Published private(set) var running: [RunningApp] = []
    @Published private(set) var opening: String?
    @Published private(set) var failure: String?
    @Published var group: String? {
        didSet { failure = nil }
    }

    private let system = NSWorkspace.shared

    override init() {
        super.init()
        for event in [NSWorkspace.didLaunchApplicationNotification,
                      NSWorkspace.didTerminateApplicationNotification,
                      NSWorkspace.didActivateApplicationNotification,
                      NSWorkspace.didHideApplicationNotification,
                      NSWorkspace.didUnhideApplicationNotification] {
            system.notificationCenter.addObserver(
                self, selector: #selector(applicationsChanged(_:)), name: event, object: nil
            )
        }
    }

    @objc private func applicationsChanged(_ notification: Notification) {
        refresh()
    }

    func refresh() {
        let snapshot = system.runningApplications.compactMap { app -> RunningApp? in
            guard app.activationPolicy == .regular, !app.isTerminated,
                  let id = app.bundleIdentifier, let url = app.bundleURL else { return nil }
            return RunningApp(id: id, pid: app.processIdentifier, url: url, isFrontmost: app.isActive)
        }
        let apps = orderedApps(previous: running, snapshot: snapshot)
        if apps != running { running = apps }
    }

    func url(for id: String) -> URL? {
        running.first { $0.id == id }?.url ?? system.urlForApplication(withBundleIdentifier: id)
    }

    func name(for id: String) -> String {
        guard let url = url(for: id) else { return id }
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }

    func open(_ id: String) async {
        guard !busy else { return }
        failure = nil
        if await launch(id) {
            group = nil
        } else {
            failure = "未能打开「" + name(for: id) + "」，请检查安装状态后重试"
        }
    }

    func resume(_ selection: AppGroup) {
        guard !busy, !selection.saved.isEmpty else { return }
        group = nil
        activeGroup = nil
        resuming = selection.name
        resumeTask = Task {
            let result = await ResumeResult.run(selection.saved) { await self.launch($0) }
            resuming = nil
            resumeTask = nil
            if result.cancelled {
                failure = "已停止继续，已打开的应用保持不变"
            } else if result.failed.isEmpty {
                activeGroup = selection.id
            } else {
                failure = "未能打开 " + result.failed.map { name(for: $0) }.joined(separator: "、")
            }
        }
    }

    func cancelResume() { resumeTask?.cancel() }
    func clearFailure() { failure = nil }

    private func launch(_ id: String) async -> Bool {
        opening = id
        defer {
            opening = nil
            refresh()
        }
        refresh()
        let target = LaunchTarget.resolve(id: id, running: running) {
            system.urlForApplication(withBundleIdentifier: $0)
        }
        switch target {
        case .running(let pid):
            guard let app = NSRunningApplication(processIdentifier: pid),
                  app.bundleIdentifier == id, !app.isTerminated else { return false }
            return app.isActive || app.activate(options: [])
        case .installed(let url):
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = false
            config.activates = true
            return await withCheckedContinuation { continuation in
                system.openApplication(at: url, configuration: config) { app, error in
                    continuation.resume(returning: app != nil && error == nil)
                }
            }
        case .missing:
            return false
        }
    }
}
