import SwiftUI

struct DesktopOptions: Codable, Equatable {
    enum Theme: String, Codable, CaseIterable {
        case system = "跟随系统", light = "浅色", dark = "深色"
    }
    var theme = Theme.system
    var compact = false
    var opaque = false
    var animate = true
    var top = true
    var sound = false
    var music = false
    var signals = false
    var favorites: [String] = []

    static let key = "desktop.options.1"

    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return saved
    }

    func persist() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}

struct Preferences: View {
    @ObservedObject var workspace: Workspace
    @State private var reset = false

    var body: some View {
        Form {
            Section("外观") {
                Picker("外观", selection: $workspace.options.theme) {
                    ForEach(DesktopOptions.Theme.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                Toggle("紧凑 Dock", isOn: $workspace.options.compact)
                Toggle("降低透明度", isOn: $workspace.options.opaque)
                Toggle("开合动效", isOn: $workspace.options.animate)
            }
            Section {
                Toggle("在屏幕顶部显示活动", isOn: $workspace.options.top)
                Toggle("音量与输出设备变化", isOn: $workspace.options.sound)
                Toggle("音乐播放与控制", isOn: $workspace.options.music)
                Toggle("接收本机任务进度", isOn: $workspace.options.signals)
            } header: {
                Text("活动")
            } footer: {
                Text("点击播放控件时，系统可能询问能否控制“音乐”。本机任务只接收固定事件和百分比，其他本机进程也可以发送提示。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Button("恢复外观与活动默认值…") { reset = true }
                    .confirmationDialog("保留分组、收藏和已保存的窗口。", isPresented: $reset) {
                        Button("恢复默认值") {
                            var defaults = DesktopOptions()
                            defaults.favorites = workspace.options.favorites
                            workspace.options = defaults
                        }
                    }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 490)
    }
}
