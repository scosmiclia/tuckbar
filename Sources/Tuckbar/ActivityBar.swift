import SwiftUI

extension ActivityCenter {
    func current(in workspace: Workspace) -> Activity {
        if !expanded, hud == nil, workspace.failure == nil, workspace.store.warning == nil,
           !workspace.busy, let note = workspace.confirmation { return .confirmation(note) }
        return Activity.current(expanded: expanded, hud: hud, issue: workspace.failure != nil || workspace.store.warning != nil,
                         restoring: workspace.capturing ? "保存窗口" : workspace.resuming,
                         fraction: workspace.capturing ? 0 : Double(workspace.completed) / Double(max(1, workspace.total)),
                         signal: signal, music: playing)
    }
}

struct ActivityBar: View {
    @ObservedObject var workspace: Workspace
    @ObservedObject var center: ActivityCenter
    let notch: CGFloat
    let resize: (CGSize) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let current = center.current(in: workspace)
        let attached = notch > 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: attached ? 0 : 16, bottomLeadingRadius: 16,
                                           bottomTrailingRadius: 16, topTrailingRadius: attached ? 0 : 16)
        Group {
            if current == .panel {
                deck.padding(16).frame(width: 334)
            } else if case .task(let name, let fraction) = current, attached {
                Button { center.expanded = true } label: {
                    TideLine(fraction: fraction, moving: workspace.options.animate && !reduceMotion)
                        .frame(width: notch + 12, height: 12).contentShape(Rectangle())
                        .id(fraction == nil && !reduceMotion && workspace.options.animate)
                }
                .accessibilityLabel(name)
                .accessibilityValue(fraction.map { String(Int($0 * 100)) + "%" } ?? "处理中")
                .help(name)
            } else {
                Button { center.expanded = true } label: {
                    summary(current)
                        .frame(minWidth: attached ? notch : 112, minHeight: 22)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .contentShape(Rectangle())
                }
                .help("打开活动面板")
            }
        }
        .buttonStyle(.plain)
        .foregroundStyle(.white)
        .background(Color.black.opacity(attached || workspace.options.opaque ? 1 : 0.9), in: shape)
        .clipShape(shape)
        .fixedSize()
        .animation(workspace.options.animate && !reduceMotion ? .easeOut(duration: 0.18) : nil,
                   value: center.expanded)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { resize($0) }
        .onExitCommand { center.expanded = false }
    }

    @ViewBuilder
    private func summary(_ state: Activity) -> some View {
        switch state {
        case .confirmation(let text):
            Label(text, systemImage: "checkmark").font(.callout)
        case .music:
            Label(center.title ?? "音乐", systemImage: "waveform")
                .lineLimit(1).frame(maxWidth: 220).font(.callout)
        case .problem:
            Label(workspace.failure == nil && workspace.store.warning == nil ? "任务中断" : "查看提示", systemImage: "exclamationmark.circle")
                .foregroundStyle(.orange)
        case .task(let label, let fraction):
            HStack(spacing: 7) {
                Text(label).lineLimit(1).frame(maxWidth: 110).font(.caption)
                if let fraction {
                    ProgressView(value: fraction).progressViewStyle(.linear).frame(width: 78).tint(.cyan)
                    Text(fraction, format: .percent.precision(.fractionLength(0))).font(.caption).monospacedDigit()
                } else if reduceMotion || !workspace.options.animate {
                    Image(systemName: "ellipsis")
                } else {
                    ProgressView().controlSize(.small)
                }
            }
        case .transient(let hud):
            switch hud {
            case .volume(let v): Label("音量 \(v)%", systemImage: "speaker.wave.2")
            case .brightness(let v): Label("亮度 \(v)%", systemImage: "sun.max")
            default: Label("音频输出已切换", systemImage: "headphones")
            }
        case .panel, .quiet: EmptyView()
        }
    }

    private var deck: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                Text("活动").font(.headline)
                Spacer()
                Button("收起", systemImage: "chevron.up") { center.expanded = false }.labelStyle(.iconOnly)
            }
            if let name = workspace.resuming {
                HStack {
                    Text("继续 · " + name).lineLimit(1)
                    Spacer()
                    Button("停止") { workspace.cancelResume() }
                }
            }
            if let warning = workspace.store.warning { Text(warning).font(.callout) }
            if let failure = workspace.failure {
                Text(failure).lineLimit(3)
                HStack {
                    if let id = workspace.retryID, let group = workspace.store.layout.group(id) {
                        if let app = workspace.missingDocuments.first {
                            Button("重新定位…") { workspace.bindDocument(groupID: id, appID: app) }
                        }
                        Button("重试") { workspace.resume(group) }
                    }
                    Button("忽略") { workspace.clearFailure() }
                }.foregroundStyle(.cyan)
            }
            if let signal = center.signal {
                HStack {
                    switch signal {
                    case .download(let v): Label("下载 \(v)%", systemImage: "arrow.down.circle")
                    case .interrupted: Label("任务中断", systemImage: "exclamationmark.circle")
                    default: Label("处理中", systemImage: "hourglass")
                    }
                    Spacer()
                    Button("清除提示") { center.clearSignal() }
                }
            }
            if workspace.options.music {
                HStack {
                    Text(center.title ?? "音乐").lineLimit(1)
                    Spacer()
                    playback("上一首", "backward.fill", .previous)
                    playback(center.playing ? "暂停" : "播放", center.playing ? "pause.fill" : "play.fill", .toggle)
                    playback("下一首", "forward.fill", .next)
                }
                if let error = center.audioError { Text(error).foregroundStyle(.orange) }
            }
            if let volume = center.volume {
                HStack {
                    Image(systemName: "speaker.wave.2")
                    Slider(value: Binding(get: { Double(center.volume ?? volume) }, set: { newValue in center.setVolume(newValue) }), in: 0...100)
                        .accessibilityLabel("系统输出音量")
                    Text("\(volume)%").monospacedDigit()
                }
            }
            if center.signal == nil && workspace.failure == nil && workspace.store.warning == nil && !workspace.busy &&
                !workspace.options.music && center.volume == nil {
                Text("暂无活动").foregroundStyle(.secondary)
            }
        }
    }

    private func playback(_ label: String, _ symbol: String, _ action: ActivityCenter.Playback) -> some View {
        Button(label, systemImage: symbol) { center.control(action) }
            .labelStyle(.iconOnly).frame(width: 25, height: 24).help(label)
    }
}

private struct TideLine: View {
    let fraction: Double?
    let moving: Bool
    @State private var right = false

    var body: some View {
        GeometryReader { proxy in
            let width = proxy.size.width
            let curve = Path { path in
                path.move(to: CGPoint(x: 6, y: 1))
                path.addQuadCurve(to: CGPoint(x: 17, y: 8), control: CGPoint(x: 9, y: 8))
                path.addLine(to: CGPoint(x: width - 17, y: 8))
                path.addQuadCurve(to: CGPoint(x: width - 6, y: 1), control: CGPoint(x: width - 9, y: 8))
            }
            let start: CGFloat = fraction == nil && right && moving ? 0.7 : 0
            let length = CGFloat(fraction ?? 0.3)
            curve.stroke(.white.opacity(0.28), lineWidth: 2)
            curve.trim(from: start, to: min(1, start + max(length, 0.025)))
                .stroke(.cyan, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                .animation(moving ? .easeOut(duration: 0.2) : nil, value: fraction)
        }
        .onAppear {
            if fraction == nil && moving {
                withAnimation(.easeInOut(duration: 1.3).repeatForever(autoreverses: true)) { right = true }
            }
        }
    }
}
