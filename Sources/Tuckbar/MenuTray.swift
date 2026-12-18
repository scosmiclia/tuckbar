import SwiftUI

enum MenuAction {
    case shelf, edit, preferences, quit, activity, close
    case screen(Int), resume(AppGroup), open(String), locate(String, String)
}

struct MenuTray: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var activity: ActivityCenter
    let visible: Bool
    let displays: [String]
    let selected: Int?
    let action: (MenuAction) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Tuckbar").font(.headline)
                Spacer()
                Button("设置", systemImage: "gearshape") { action(.preferences) }
                    .labelStyle(.iconOnly).help("设置")
            }
            if let progress = workspace.resuming {
                HStack {
                    Text("继续 · " + progress).lineLimit(1)
                    Spacer()
                    Button("停止") { workspace.cancelResume() }
                }
            }
            if let message = workspace.failure ?? workspace.store.warning {
                Text(message).font(.callout).foregroundStyle(.secondary)
                if workspace.failure != nil {
                    HStack {
                        if let id = workspace.retryID, let group = workspace.store.layout.group(id) {
                            if let missing = workspace.missingDocuments.first {
                                Button("重新定位…") { action(.locate(id, missing)) }
                            }
                            Button("重试") { action(.resume(group)) }
                        }
                        Button("忽略") { workspace.clearFailure() }
                    }.foregroundStyle(Color.accentColor)
                }
            }
            if !workspace.options.favorites.isEmpty {
                Divider()
                Text("收藏").font(.caption).foregroundStyle(.secondary)
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6)) {
                        ForEach(workspace.options.favorites, id: \.self) { id in
                            Button { action(.open(id)) } label: {
                                if let url = workspace.url(for: id) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                        .resizable().frame(width: 34, height: 34)
                                } else { Image(systemName: "questionmark.app").font(.title) }
                            }
                            .help(workspace.name(for: id))
                            .accessibilityLabel(workspace.name(for: id))
                            .contextMenu { Button("取消收藏") { workspace.toggleFavorite(id) } }
                        }
                    }
                }
                .frame(height: CGFloat(min(2, (workspace.options.favorites.count + 5) / 6) * 43))
                .disabled(workspace.busy)
            }
            Divider()
            if !saved.isEmpty {
                Text("继续工作区").font(.caption).foregroundStyle(.secondary)
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(saved) { group in
                            Button { action(.resume(group)) } label: {
                                HStack {
                                    Label(group.name, systemImage: group.symbol).lineLimit(1)
                                    Spacer()
                                    if workspace.activeGroup == group.id { Image(systemName: "water.waves") }
                                    Text("\(group.saved.count) 个应用").font(.caption).foregroundStyle(.secondary)
                                }.frame(height: 30).contentShape(Rectangle())
                            }
                        }
                    }
                }
                .frame(height: CGFloat(min(4, saved.count) * 30))
                .disabled(workspace.busy)
            }
            MenuExtras(close: { action(.close) }, failure: { workspace.menuUnavailable() })
            Button("整理分组…", systemImage: "slider.horizontal.3") { action(.edit) }
            if workspace.options.top {
                Button(activity.expanded ? "收起活动" : "活动面板", systemImage: "waveform") { action(.activity) }
            }
            if displays.count > 1 {
                Menu("显示在") {
                    ForEach(displays.indices, id: \.self) { index in
                        Button { action(.screen(index)) } label: {
                            if index == selected { Label(displays[index], systemImage: "checkmark") }
                            else { Text(displays[index]) }
                        }
                    }
                }
            }
            Divider()
            HStack {
                Button(visible ? "隐藏启动器" : "显示启动器") { action(.shelf) }
                Spacer()
                Button("退出") { action(.quit) }.keyboardShortcut("q", modifiers: .command)
            }
        }
        .buttonStyle(.plain)
        .padding(16).frame(width: 306)
    }

    private var saved: [AppGroup] { workspace.store.layout.groups.filter { !$0.saved.isEmpty } }
}
