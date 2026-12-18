import AppKit
import ApplicationServices
import SwiftUI

@MainActor
final class Workspace: NSObject, ObservableObject {
    @Published var options: DesktopOptions {
        didSet {
            options.persist()
            if oldValue != options { optionsChanged?(oldValue) }
        }
    }
    var optionsChanged: ((DesktopOptions) -> Void)?

    func toggleFavorite(_ id: String) {
        if options.favorites.contains(id) { options.favorites.removeAll { $0 == id } }
        else { options.favorites.append(id) }
    }

    @Published private(set) var store: LayoutStore
    @Published private(set) var activeGroup: String?
    @Published private(set) var resuming: String?
    private var resumeTask: Task<Void, Never>?

    @Published private(set) var capturing = false
    @Published private(set) var completed = 0
    @Published private(set) var total = 0
    @Published private(set) var missingDocuments: [String] = []
    @Published private(set) var retryID: String?
    private let access = WindowAccess()

    var busy: Bool { opening != nil || resuming != nil || capturing }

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
    @Published private(set) var confirmation: String?
    private var confirmationTask: Task<Void, Never>?

    private func confirm(_ message: String) {
        confirmation = message
        confirmationTask?.cancel()
        confirmationTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            self?.confirmation = nil
        }
    }
    @Published var group: String? {
        didSet { failure = nil }
    }

    private let system = NSWorkspace.shared

    init(store: LayoutStore = LayoutStore(), options: DesktopOptions = DesktopOptions.load()) {
        self.store = store
        self.options = options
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
        let frontmost = system.frontmostApplication?.processIdentifier
        let snapshot = system.runningApplications.compactMap { app -> RunningApp? in
            guard app.activationPolicy == .regular, !app.isTerminated,
                  let id = app.bundleIdentifier, let url = app.bundleURL else { return nil }
            return RunningApp(id: id, pid: app.processIdentifier, url: url, isFrontmost: app.processIdentifier == frontmost)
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
        clearFailure()
        if await launch(id) {
            group = nil
        } else {
            failure = "未能打开「" + name(for: id) + "」，请检查安装状态后重试"
        }
    }

    func capture(_ selection: AppGroup) {
        guard !busy, !selection.saved.isEmpty else { return }
        group = nil
        clearFailure()
        let alert = NSAlert()
        alert.messageText = "保存「\(selection.name)」的窗口？"
        alert.informativeText = "读取所选应用各自聚焦的标准窗口。需要辅助功能权限，拒绝后仍可启动应用。只在本机保存，成功获取的窗口会替换旧记录。"
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "同时记住应用提供的本地文稿路径"
        alert.suppressionButton?.state = .off
        alert.addButton(withTitle: "保存")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let documents = alert.suppressionButton?.state == .on
        guard AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) else {
            failure = "未获得辅助功能权限。授权后请再次保存。"
            return
        }
        capturing = true
        refresh()
        let areas = DisplayArea.current()
        Task {
            var records: [String: SavedWindow] = [:]
            for id in selection.saved {
                if let app = running.first(where: { $0.id == id }) {
                    records[id] = await access.capture(pid: app.pid, areas: areas, includeDocument: documents)
                }
            }
            capturing = false
            if !records.isEmpty {
                change { layout in
                    layout.edit(selection.id) { group in
                        group.windows = (group.windows ?? [:]).merging(records) { _, new in new }
                    }
                }
            }
            let count = records.values.filter { $0.document != nil }.count
            let summary = "已记录 \(records.count)/\(selection.saved.count) 个窗口、\(count) 个文稿"
            if records.count == selection.saved.count {
                confirm(summary)
            } else {
                failure = summary + "。未获取的窗口保留原记录。"
            }
        }
    }

    func bindDocument(groupID: String, appID: String) {
        guard !busy else { return }
        let picker = NSOpenPanel()
        picker.title = "选择由「" + name(for: appID) + "」打开的文稿"
        picker.canChooseDirectories = false
        picker.allowsMultipleSelection = false
        guard picker.runModal() == .OK, let url = picker.url else { return }
        guard SavedWindow.readable(url) else {
            failure = "请选取可读取的本地普通文稿"
            return
        }
        change { layout in layout.edit(groupID) { $0.windows?[appID]?.document = url } }
        missingDocuments.removeAll { $0 == appID }
        failure = "已更新文稿，可重新继续"
    }

    func resume(_ selection: AppGroup) {
        guard !busy, !selection.saved.isEmpty else { return }
        group = nil
        activeGroup = nil
        resuming = selection.name
        retryID = nil
        missingDocuments = []
        completed = 0
        total = selection.saved.count
        resumeTask = Task {
            let result = await ResumeResult.run(selection.saved) { id in
                let success = await self.restore(id, record: selection.windows?[id])
                self.completed += 1
                return success
            }
            resuming = nil
            resumeTask = nil
            if result.cancelled {
                failure = "已停止继续，已打开的应用保持不变"
            } else if result.failed.isEmpty {
                activeGroup = selection.id
            } else {
                retryID = selection.id
                let reason = missingDocuments.isEmpty ? "未能完整恢复 " : "文稿不可用 · "
                failure = reason + result.failed.map { name(for: $0) }.joined(separator: "、")
            }
        }
    }

    func cancelResume() { resumeTask?.cancel() }
    func menuUnavailable() {
        clearFailure()
        failure = "菜单入口已失效，请重新展开菜单栏项目"
    }

    func clearFailure() {
        confirmationTask?.cancel()
        confirmation = nil
        failure = nil
        retryID = nil
        missingDocuments = []
    }

    private func restore(_ id: String, record: SavedWindow?) async -> Bool {
        guard let record else { return await launch(id) }
        if let document = record.document {
            guard SavedWindow.readable(document) else {
                missingDocuments.append(id)
                _ = await launch(id)
                return false
            }
            guard let url = url(for: id) else { return false }
            let opened = await withCheckedContinuation { continuation in
                system.open([document], withApplicationAt: url, configuration: NSWorkspace.OpenConfiguration()) { app, error in
                    continuation.resume(returning: app != nil && error == nil)
                }
            }
            guard opened else { return false }
            refresh()
        } else if !(await launch(id)) {
            return false
        }
        guard !Task.isCancelled, let app = running.first(where: { $0.id == id }),
              let frame = record.frame(in: DisplayArea.current()) else { return false }
        return await access.restore(pid: app.pid, saved: record, frame: frame)
    }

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
