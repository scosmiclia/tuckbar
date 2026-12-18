import SwiftUI
import UniformTypeIdentifiers

struct GroupEditor: View {
    @ObservedObject var workspace: Workspace
    @State var selection: String
    @State private var name = ""
    @State private var naming = false
    @State private var creating = false
    @State private var deleting = false
    @State private var restoring = false
    @State private var pickerWarning: String?

    private var groups: [AppGroup] { workspace.store.layout.groups }
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(groups) { group in
                    Button { selection = group.id } label: {
                        Label(group.name, systemImage: group.symbol)
                            .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                            .padding(7).contentShape(Rectangle())
                            .background(.primary.opacity(group.id == selection ? 0.10 : 0),
                                        in: RoundedRectangle(cornerRadius: 7))
                    }
                    .buttonStyle(.plain)
                    .modifier(Ordering(workspace: workspace, item: Position(group.id)))
                }
                .listStyle(.sidebar)
                Button("新建分组", systemImage: "plus") {
                    creating = true
                    name = ""
                    naming = true
                }
                .buttonStyle(.borderless).padding(12)
            }
            .frame(width: 170)
            Divider()
            if let group = workspace.store.layout.group(selection) {
                details(group)
            }
        }
        .frame(minWidth: 640, minHeight: 390)
        .disabled(workspace.busy)
        .onChange(of: selection) { pickerWarning = nil }
        .alert(creating ? "新建分组" : "重命名分组", isPresented: $naming) {
            TextField("分组名称", text: $name)
            Button("取消", role: .cancel) {}
            Button("确定") {
                if creating {
                    let group = AppGroup(name: trimmed)
                    workspace.change { $0.groups.append(group) }
                    selection = group.id
                } else {
                    workspace.change { $0.edit(selection) { $0.name = trimmed } }
                }
            }
            .disabled(trimmed.isEmpty || groups.contains { $0.name == trimmed && (creating || $0.id != selection) })
        }
        .confirmationDialog("恢复此组的初始应用？本组的自定义选择和窗口记录会被清除。", isPresented: $restoring) {
            Button("恢复默认内容", role: .destructive) {
                if let preset = AppGroup.presets.first(where: { $0.id == selection }) {
                    workspace.change { layout in
                        layout.edit(selection) {
                            $0.members = preset.members
                            $0.saved = preset.saved
                            $0.windows = nil
                        }
                    }
                }
            }
        }
        .confirmationDialog("移除此分组及其继续组合？应用和文件会保留。", isPresented: $deleting) {
            Button("移除分组", role: .destructive) {
                workspace.change { $0.remove(selection) }
                if let first = groups.first { selection = first.id }
            }
        }
    }

    private func details(_ group: AppGroup) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(group.name).font(.title2.bold()).lineLimit(1)
                Spacer()
                Menu {
                    Button("重命名…") {
                        creating = false
                        name = group.name
                        naming = true
                    }
                    Picker("图标", selection: Binding(
                        get: { group.symbol },
                        set: { value in workspace.change { $0.edit(group.id) { $0.symbol = value } } }
                    )) {
                        ForEach(AppGroup.presets.map(\.symbol) + ["folder", "sparkles", "globe", "bubble.left.and.bubble.right"], id: \.self) {
                            Image(systemName: $0).tag($0)
                        }
                    }
                    Divider()
                    Button("保存所选窗口…") { workspace.capture(group) }.disabled(group.saved.isEmpty)
                    if let windows = group.windows, !windows.isEmpty {
                        ForEach(group.saved.filter { windows[$0] != nil }, id: \.self) { id in
                            Menu(workspace.name(for: id)) {
                                Button("重新定位文稿…") { workspace.bindDocument(groupID: group.id, appID: id) }
                                Button("忘记文稿和窗口位置") {
                                    workspace.change { $0.edit(group.id) { $0.windows?[id] = nil } }
                                }
                            }
                        }
                    }
                    if AppGroup.presets.contains(where: { $0.id == group.id }) {
                        Button("恢复此组默认内容…") { restoring = true }
                    }
                    Button("移除分组…", role: .destructive) { deleting = true }.disabled(groups.count == 1)
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("分组选项")
            }
            Text("最多勾选两个应用。点「继续」后，先勾选的应用会在前台。").foregroundStyle(.secondary)
            List(group.members, id: \.self) { id in
                member(id, in: group)
            }
            .listStyle(.inset)
            .overlay {
                if group.members.isEmpty { Text("从下方添加应用").foregroundStyle(.secondary) }
            }
            HStack {
                Button("添加应用…", systemImage: "plus") { chooseApplications(in: group.id) }
                Spacer()
                Text("拖动排序，或按 ⇧ 和方向键").font(.callout).foregroundStyle(.secondary)
            }
            if let warning = workspace.store.warning ?? pickerWarning ?? workspace.failure ?? workspace.confirmation {
                Text(warning).font(.callout).foregroundStyle(.orange)
            }
        }
        .padding(20)
    }

    private func member(_ id: String, in group: AppGroup) -> some View {
        let saved = group.saved.contains(id)
        return HStack(spacing: 10) {
            Toggle(isOn: Binding(
                get: { saved },
                set: { selected in
                    workspace.change {
                        $0.edit(group.id) { current in
                            if selected != current.saved.contains(id) { current.toggleSaved(id) }
                        }
                    }
                }
            )) {
                Text("继续时打开 " + workspace.name(for: id))
            }
            .labelsHidden().toggleStyle(.checkbox)
            .disabled(!saved && group.saved.count >= 2)
            if let url = workspace.url(for: id) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path)).resizable().frame(width: 28, height: 28)
                Text(workspace.name(for: id)).lineLimit(1)
            } else {
                Text("不可用 · " + id).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Button("移出分组", systemImage: "minus.circle") {
                workspace.change { $0.edit(group.id) { $0.remove(id) } }
            }
            .labelStyle(.iconOnly).buttonStyle(.borderless).help("从分组移除，保留应用")
            Image(systemName: "line.3.horizontal").foregroundStyle(.secondary)
        }
        .padding(.vertical, 4).contentShape(Rectangle()).focusable()
        .modifier(Ordering(workspace: workspace, item: Position(id, in: group.id)))
    }

    private func chooseApplications(in groupID: String) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = true
        panel.directoryURL = URL.applicationDirectory
        panel.prompt = "添加"
        guard panel.runModal() == .OK else { return }
        let ids = panel.urls.compactMap { Bundle(url: $0)?.bundleIdentifier }
        workspace.change { $0.edit(groupID) { $0.add(ids) } }
        pickerWarning = ids.count < panel.urls.count ? "部分应用没有可用的应用标识，已跳过。" : nil
    }
}
