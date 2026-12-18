import AppKit
import SwiftUI

@MainActor
final class Workspace: NSObject, ObservableObject {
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

    func open(_ id: String) async {
        guard opening == nil else { return }
        opening = id
        failure = nil
        defer { opening = nil }
        refresh()
        let target = LaunchTarget.resolve(id: id, running: running) {
            system.urlForApplication(withBundleIdentifier: $0)
        }
        switch target {
        case .running(let pid):
            guard let app = NSRunningApplication(processIdentifier: pid),
                  app.bundleIdentifier == id, !app.isTerminated,
                  app.isActive || app.activate(options: []) else {
                refresh()
                failure = "未能切换到应用，请重试"
                return
            }
        case .installed(let url):
            let config = NSWorkspace.OpenConfiguration()
            config.createsNewApplicationInstance = false
            config.activates = true
            let opened = await withCheckedContinuation { continuation in
                system.openApplication(at: url, configuration: config) { app, error in
                    continuation.resume(returning: app != nil && error == nil)
                }
            }
            guard opened else {
                failure = "未能打开应用，请检查安装状态后重试"
                return
            }
        case .missing:
            failure = "找不到应用，请检查是否已移除"
            return
        }
        group = nil
        refresh()
    }
}
