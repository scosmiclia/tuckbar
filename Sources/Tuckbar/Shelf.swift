import SwiftUI

private extension View {
    @ViewBuilder
    func surface(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
        #else
        background(.regularMaterial, in: shape)
        #endif
    }
}

struct Shelf: View {
    @ObservedObject var workspace: Workspace
    let maxWidth: CGFloat
    let resize: (CGSize) -> Void
    let dismiss: () -> Void
    @FocusState private var focusedGroup: String?

    var body: some View {
        VStack(spacing: 10) {
            if let message = workspace.failure, workspace.group == nil {
                Text(message).font(.callout).padding(10).surface(radius: 12)
            }
            HStack(spacing: 4) {
                ForEach(Array(AppGroup.presets.enumerated()), id: \.element.id) { index, group in
                    groupButton(group)
                        .keyboardShortcut(KeyEquivalent(Character(String(index + 1))), modifiers: [])
                }
                if !workspace.running.isEmpty {
                    Divider().frame(height: 36).padding(.horizontal, 6)
                    ScrollView(.horizontal) {
                        HStack(spacing: 4) {
                            ForEach(workspace.running) { app in
                                tile(id: app.id, url: app.url, named: false, active: app.isFrontmost)
                            }
                        }
                    }
                    .frame(width: runningWidth, height: 56)
                }
            }
            .padding(.horizontal, 12)
            .frame(height: 68)
            .surface(radius: 27)
        }
        .buttonStyle(.plain)
        .disabled(workspace.opening != nil)
        .fixedSize()
        .onGeometryChange(for: CGSize.self) { $0.size } action: { resize($0) }
        .onExitCommand {
            if let id = workspace.group {
                workspace.group = nil
                focusedGroup = id
            } else {
                dismiss()
            }
        }
    }

    private var runningWidth: CGFloat {
        // Five 42 pt buttons, four gaps, insets and a divider stay pinned.
        let fixed = CGFloat(AppGroup.presets.count * 46 + 41)
        return min(max(52, maxWidth - fixed), CGFloat(workspace.running.count) * 56 - 4)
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
                .font(.system(size: 21, weight: .medium))
                .frame(width: 42, height: 44)
                .background(.primary.opacity(presented.wrappedValue ? 0.12 : 0),
                            in: RoundedRectangle(cornerRadius: 13))
                .contentShape(Rectangle())
        }
        .accessibilityLabel(group.id)
        .help(group.id)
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
        let apps = group.members.compactMap { id in workspace.url(for: id).map { (id, $0) } }
        return VStack(alignment: .leading, spacing: 10) {
            Text(group.id).font(.headline).padding(.horizontal, 6)
            if let failure = workspace.failure {
                Text(failure).font(.callout).foregroundStyle(.secondary)
            }
            if apps.isEmpty {
                Text("此分组没有已安装的应用").foregroundStyle(.secondary)
            } else {
                HStack(spacing: 4) {
                    ForEach(apps, id: \.0) { id, url in
                        tile(id: id, url: url, named: true, active: false)
                    }
                }
            }
        }
        .padding(16)
        .buttonStyle(.plain)
    }

    private func tile(id: String, url: URL, named: Bool, active: Bool) -> some View {
        let name = (FileManager.default.displayName(atPath: url.path) as NSString).deletingPathExtension
        return Button {
            Task { await workspace.open(id) }
        } label: {
            VStack(spacing: 3) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable().frame(width: 48, height: 48)
                    .overlay { if workspace.opening == id { ProgressView().controlSize(.small) } }
                if named {
                    Text(name).lineLimit(1).font(.caption)
                } else {
                    Circle().frame(width: 4, height: 4).opacity(active ? 1 : 0)
                }
            }
            .frame(width: named ? 82 : 52)
            .contentShape(Rectangle())
        }
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}
