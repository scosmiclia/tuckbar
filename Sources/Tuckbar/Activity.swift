import AppKit
import SwiftUI

enum Signal: Equatable, Sendable {
    case volume(Int), brightness(Int), output, download(Int), waiting, interrupted, clear

    // Only fixed kinds and bounded percentages. No paths, titles or executable payloads.
    init?(_ value: String) {
        switch value {
        case "waiting": self = .waiting
        case "interrupted": self = .interrupted
        case "clear": self = .clear
        default:
            let parts = value.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, let amount = Int(parts[1]), (0...100).contains(amount) else { return nil }
            switch parts[0] {
            case "download": self = amount == 100 ? .clear : .download(amount)
            case "brightness": self = .brightness(amount)
            default: return nil
            }
        }
    }
}

enum Activity: Equatable {
    case quiet, panel, music, problem, confirmation(String), task(String, Double?), transient(Signal)

    static func current(expanded: Bool, hud: Signal?, issue: Bool, restoring: String?,
                        fraction: Double, signal: Signal?, music: Bool) -> Activity {
        if expanded { return .panel }
        if let hud { return .transient(hud) }
        if issue || signal == .interrupted { return .problem }
        if let restoring { return .task(restoring, fraction) }
        switch signal {
        case .download(let percent): return .task("下载", Double(percent) / 100)
        case .waiting: return .task("处理中", nil)
        default: return music ? .music : .quiet
        }
    }
}

@MainActor
final class ActivityCenter: NSObject, ObservableObject {
    static let notification = Notification.Name("org.tuckbar.activity.v1")
    @Published var expanded = false
    @Published private(set) var hud: Signal?
    @Published private(set) var signal: Signal?
    @Published private(set) var title: String?
    @Published private(set) var playing = false
    @Published private(set) var audioError: String?
    @Published private(set) var volume: Int?
    private var hudTimer: Task<Void, Never>?
    private var expiry: Task<Void, Never>?
    private let audio = AudioMonitor()
    private var musicEnabled = false
    private var signalsEnabled = false

    override init() {
        super.init()
        let events = DistributedNotificationCenter.default()
        events.addObserver(self, selector: #selector(receive(_:)), name: Self.notification, object: nil)
        events.addObserver(self, selector: #selector(musicChanged(_:)),
                           name: Notification.Name("com.apple.Music.playerInfo"), object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(quit(_:)), name: NSWorkspace.didTerminateApplicationNotification, object: nil
        )
    }

    func configure(sound: Bool, music: Bool, signals: Bool) {
        musicEnabled = music
        signalsEnabled = signals
        if !music { playing = false; title = nil; audioError = nil }
        if !signals { clearSignal() }
        audio.stop()
        volume = nil
        hud = nil
        if sound {
            audio.start { [weak self] level, change in
                self?.volume = level
                if let change { self?.flash(change) }
            }
        }
    }

    func clearSignal() {
        expiry?.cancel()
        signal = nil
    }

    @objc private func receive(_ event: Notification) {
        guard signalsEnabled, let raw = event.object as? String, raw.utf8.count < 32,
              let value = Signal(raw) else { return }
        switch value {
        case .brightness: flash(value)
        case .clear: clearSignal()
        default:
            signal = value
            expiry?.cancel()
            expiry = Task { [weak self] in
                do { try await Task.sleep(for: .seconds(120)) } catch { return }
                self?.signal = nil
            }
        }
    }

    private func flash(_ value: Signal) {
        hud = value
        hudTimer?.cancel()
        hudTimer = Task { [weak self] in
            do { try await Task.sleep(for: .milliseconds(1500)) } catch { return }
            self?.hud = nil
        }
    }

    @objc private func musicChanged(_ event: Notification) {
        guard musicEnabled, let info = event.userInfo, let state = info["Player State"] as? String else { return }
        playing = state == "Playing"
        title = state == "Stopped" ? nil : (info["Name"] as? String).map { String($0.prefix(120)) }
    }

    @objc private func quit(_ event: Notification) {
        if (event.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == "com.apple.Music" {
            playing = false
            title = nil
        }
    }

    enum Playback: String { case previous = "previous track", toggle = "playpause", next = "next track" }

    func control(_ command: Playback) {
        guard musicEnabled else { return }
        // Only a direct button press may send an Apple event.
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty else {
            audioError = "请先打开音乐"
            return
        }
        var error: NSDictionary?
        let script = NSAppleScript(source: "tell application id \"com.apple.Music\" to " + command.rawValue)
        let response = script?.executeAndReturnError(&error)
        audioError = response == nil ? "未能控制音乐，请检查自动化权限" : nil
    }

    func setVolume(_ value: Double) {
        if !audio.setVolume(Float(value / 100)) { volume = nil }
    }
}
