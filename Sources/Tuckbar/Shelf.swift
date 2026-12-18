import SwiftUI

private struct DockBackdrop: NSViewRepresentable {
    let radius: CGFloat

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .headerView
        view.alphaValue = 0.65
        view.blendingMode = .behindWindow
        view.state = .active
        view.wantsLayer = true
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.layer?.cornerRadius = radius
    }
}

private extension View {
    @ViewBuilder
    func surface(radius: CGFloat, solid: Bool = false, dock: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if solid {
            background(Color(nsColor: .windowBackgroundColor), in: shape)
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26, *) {
                glassEffect(.regular, in: shape)
            } else {
                legacySurface(radius: radius, dock: dock)
            }
            #else
            legacySurface(radius: radius, dock: dock)
            #endif
        }
    }

    @ViewBuilder
    private func legacySurface(radius: CGFloat, dock: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if dock {
            background { DockBackdrop(radius: radius).allowsHitTesting(false) }
                .overlay { shape.strokeBorder(.white.opacity(0.28), lineWidth: 0.75).allowsHitTesting(false) }
        } else {
            background(.regularMaterial, in: shape)
        }
    }
}

struct Shelf: View {
    @ObservedObject var workspace: Workspace
    let maxWidth: CGFloat
    let edit: (String) -> Void
    let resize: (CGSize) -> Void
    let dismiss: () -> Void
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var compact: Bool { workspace.options.compact }
    private var iconSize: CGFloat { compact ? 38 : 46 }
    private var groupSize: CGFloat { compact ? 36 : 42 }
    private var rowHeight: CGFloat { iconSize + 6 }
    @FocusState private var focusedGroup: String?

    var body: some View {
        VStack(spacing: 10) {
            if let name = workspace.resuming, !workspace.options.top {
                HStack {
                    ProgressView().controlSize(.small)
                    Text("正在继续「" + name + "」").lineLimit(1).frame(maxWidth: 240)
                    Button("停止") { workspace.cancelResume() }
                }
                .padding(10).surface(radius: 12)
            } else if let message = workspace.failure ?? workspace.store.warning ?? workspace.confirmation, workspace.group == nil, !workspace.options.top {
                HStack {
                    Text(message).font(.callout).lineLimit(2)
                    if let id = workspace.retryID, let retry = workspace.store.layout.group(id) {
                        if let missing = workspace.missingDocuments.first {
                            Button("重新定位") { workspace.bindDocument(groupID: id, appID: missing) }
                        }
                        Button("重试") { workspace.resume(retry) }
                    }
                    if workspace.failure != nil {
                        Button("关闭", systemImage: "xmark") { workspace.clearFailure() }.labelStyle(.iconOnly)
                    }
                }
                .frame(maxWidth: min(maxWidth - 20, 380)).padding(10).surface(radius: 12)
            }
            HStack(spacing: 0) {
                ScrollView(.horizontal) {
                    HStack(spacing: 0) {
                        ForEach(Array(groups.enumerated()), id: \.element.id) { index, group in
                            if index < 9 {
                                groupButton(group)
                                    .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
                            } else {
                                groupButton(group)
                            }
                        }
                    }
                    .padding(.bottom, 6)
                    .frame(height: rowHeight)
                }
                .frame(width: groupWidth, height: rowHeight)
                if !workspace.running.isEmpty {
                    Divider().frame(height: iconSize - 6).padding(.horizontal, 8)
                    ScrollView(.horizontal) {
                        HStack(spacing: 0) {
                            ForEach(workspace.running) { app in
                                tile(id: app.id, url: app.url, named: false, active: app.isFrontmost)
                                    .contextMenu {
                                        Button(workspace.options.favorites.contains(app.id) ? "取消菜单栏收藏" : "收藏到菜单栏") {
                                            workspace.toggleFavorite(app.id)
                                        }
                                        Menu("添加到分组") {
                                            ForEach(groups) { group in
                                                Button(group.name) {
                                                    workspace.change { $0.edit(group.id) { $0.add([app.id]) } }
                                                }
                                                .disabled(group.members.contains(app.id))
                                            }
                                        }
                                    }
                            }
                        }
                    }
                    .frame(width: runningWidth, height: rowHeight)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: rowHeight + 8)
            .surface(radius: compact ? 14 : 16, solid: workspace.options.opaque || reduceTransparency, dock: true)
            .animation(workspace.options.animate && !reduceMotion ? .easeOut(duration: 0.16) : nil,
                       value: workspace.running.map(\.id))
            .disabled(workspace.busy)
        }
        .buttonStyle(.plain)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { resize($0) }
        .onExitCommand {
            if workspace.resuming != nil { workspace.cancelResume() }
            else if let id = workspace.group {
                workspace.group = nil
                focusedGroup = id
            } else {
                dismiss()
            }
        }
    }

    private var groups: [AppGroup] { workspace.store.layout.groups }

    private var groupWidth: CGFloat {
        let available = workspace.running.isEmpty ? maxWidth - 16 : maxWidth * 0.55
        return min(available, CGFloat(groups.count) * groupSize)
    }

    private var runningWidth: CGFloat {
        let available = maxWidth - groupWidth - 33
        return min(max(iconSize, available), CGFloat(workspace.running.count) * iconSize)
    }

    private func groupButton(_ group: AppGroup) -> some View {
        let presented = Binding(
            get: { workspace.group == group.id },
            set: { shown in
                if shown { workspace.group = group.id }
                else if workspace.group == group.id { workspace.group = nil }
            }
        )
        return Button {
            presented.wrappedValue.toggle()
        } label: {
            Image(systemName: group.symbol)
                .font(.system(size: compact ? 18 : 21, weight: .medium))
                .frame(width: groupSize, height: iconSize)
                .overlay(alignment: .bottom) {
                    if workspace.activeGroup == group.id {
                        Image(systemName: "water.waves").font(.system(size: 8, weight: .bold))
                    }
                }
                .background(.primary.opacity(presented.wrappedValue ? 0.12 : 0),
                            in: RoundedRectangle(cornerRadius: 13))
                .contentShape(Rectangle())
        }
        .accessibilityLabel(group.name)
        .help(group.name)
        .modifier(Ordering(workspace: workspace, item: Position(group.id)))
        .focused($focusedGroup, equals: group.id)
        .popover(isPresented: presented, arrowEdge: .bottom) {
            groupPanel(group)
                .onExitCommand {
                    workspace.group = nil
                    focusedGroup = group.id
                }
        }
    }

    private func groupPanel(_ group: AppGroup) -> some View {
        let columns = min(4, max(1, group.members.count))
        let width = CGFloat(max(3, columns) * 86)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(group.name).font(.headline).lineLimit(1)
                Spacer()
                Menu {
                    Button("整理分组…") { edit(group.id) }
                    Button("保存所选窗口…") { workspace.capture(group) }.disabled(group.saved.isEmpty)
                } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("分组选项")
            }
            if let message = workspace.failure ?? workspace.store.warning {
                Text(message).font(.callout).foregroundStyle(.secondary)
            }
            if group.members.isEmpty {
                Button("添加应用…") { edit(group.id) }
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.fixed(82), spacing: 4), count: columns), spacing: 8) {
                        ForEach(group.members, id: \.self) { id in
                            if let url = workspace.url(for: id) {
                                tile(id: id, url: url, named: true, active: false)
                                    .modifier(Ordering(workspace: workspace, item: Position(id, in: group.id)))
                            } else {
                                Button { edit(group.id) } label: {
                                    VStack {
                                        Image(systemName: "questionmark.app.dashed").font(.title)
                                        Text("不可用").font(.caption)
                                    }.frame(width: 82, height: 64)
                                }
                                .help(id + " · 点按整理分组")
                                .modifier(Ordering(workspace: workspace, item: Position(id, in: group.id)))
                            }
                        }
                    }
                }
                .frame(height: CGFloat(min(3, (group.members.count + columns - 1) / columns) * 76))
            }
            if !group.saved.isEmpty {
                Divider()
                Button { workspace.resume(group) } label: {
                    HStack {
                        HStack(spacing: -7) {
                            ForEach(group.saved, id: \.self) { id in
                                if let url = workspace.url(for: id) {
                                    ApplicationIcon(url: url, size: 32)
                                }
                            }
                        }
                        Text(group.saved.map { workspace.name(for: $0) }.joined(separator: " · "))
                            .lineLimit(1).font(.callout)
                        Spacer()
                        Label("继续", systemImage: "arrow.right").foregroundStyle(Color.accentColor)
                    }
                    .contentShape(Rectangle())
                }
            }
        }
        .frame(width: width)
        .padding(16)
        .buttonStyle(.plain)
    }

    private func tile(id: String, url: URL, named: Bool, active: Bool) -> some View {
        let name = workspace.name(for: id)
        return Button {
            Task { await workspace.open(id) }
        } label: {
            VStack(spacing: named ? 3 : 0) {
                ApplicationIcon(url: url, size: named ? 48 : iconSize)
                    .overlay { if workspace.opening == id { ProgressView().controlSize(.small) } }
                if named {
                    Text(name).lineLimit(1).font(.caption)
                } else {
                    Circle().frame(width: 4, height: 4)
                        .opacity(active ? 1 : 0.78)
                        .frame(height: 6)
                }
            }
            .frame(width: named ? 82 : iconSize)
            .frame(height: named ? nil : rowHeight)
            .contentShape(Rectangle())
        }
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
