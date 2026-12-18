import AppKit
import ApplicationServices
import SwiftUI

struct MenuExtra: Identifiable, Sendable {
    let id: UUID
    let pid: pid_t
    let bundleID: String
    let name: String
}

/// Keep live AX references only while the user is browsing menu extras.
private actor MenuLookup {
    private var elements: [UUID: AXUIElement] = [:]

    func items(pid: pid_t, bundleID: String, name: String, attribute: String) -> [MenuExtra] {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.12)
        var menu: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, attribute as CFString, &menu) == .success,
              let menu, CFGetTypeID(menu) == AXUIElementGetTypeID() else { return [] }
        var children: CFTypeRef?
        guard AXUIElementCopyAttributeValue(menu as! AXUIElement, kAXChildrenAttribute as CFString, &children) == .success,
              let items = children as? [AXUIElement] else { return [] }
        var results: [MenuExtra] = []
        for (index, item) in items.enumerated() {
            if Task.isCancelled { break }
            var actions: CFArray?
            guard AXUIElementCopyActionNames(item, &actions) == .success,
                  let names = actions as? [String], names.contains(kAXPressAction) else { continue }
            let id = UUID()
            elements[id] = item
            var title: CFTypeRef?
            AXUIElementCopyAttributeValue(item, kAXTitleAttribute as CFString, &title)
            let suffix = (title as? String).flatMap { $0.isEmpty ? nil : String($0.prefix(50)) }
            let label = items.count == 1 ? name : name + " · " + (suffix ?? String(index + 1))
            results.append(MenuExtra(id: id, pid: pid, bundleID: bundleID, name: label))
        }
        return results
    }

    func press(_ item: MenuExtra) -> Bool {
        guard AXIsProcessTrusted(), let element = elements[item.id] else { return false }
        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid == item.pid else { return false }
        return AXUIElementPerformAction(element, kAXPressAction as CFString) == .success
    }
}

struct MenuExtras: View {
    let close: () -> Void
    let failure: () -> Void
    @State private var lookup = MenuLookup()
    @State private var items: [MenuExtra] = []
    @State private var reading = false
    @State private var hint: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(reading ? "收起菜单栏项目" : "查看菜单栏项目…", systemImage: "menubar.rectangle") {
                reading.toggle()
            }
            if reading {
                if let hint { Text(hint).font(.caption).foregroundStyle(.secondary) }
                if !items.isEmpty {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0) {
                            ForEach(items) { item in
                                Button {
                                    let session = lookup
                                    close()
                                    Task {
                                        guard NSRunningApplication(processIdentifier: item.pid)?.bundleIdentifier == item.bundleID,
                                              await session.press(item) else { failure(); return }
                                    }
                                } label: {
                                    Label(item.name, systemImage: "menubar.arrow.up.rectangle")
                                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                        .frame(height: 28).contentShape(Rectangle())
                                }
                            }
                        }
                    }
                    .frame(height: CGFloat(min(4, items.count) * 28))
                }
            }
        }
        .task(id: reading) {
            lookup = MenuLookup()
            items = []
            guard reading else { return }
            guard AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) else {
                hint = "需要辅助功能权限来读取菜单入口。可继续使用收藏，或授权后重新展开。"
                return
            }
            hint = "正在查找可操作的入口…"
            let session = lookup
            let attribute = NSAccessibility.Attribute.extrasMenuBar.rawValue
            for app in NSWorkspace.shared.runningApplications {
                if Task.isCancelled { return }
                guard app.activationPolicy != .prohibited, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
                      let id = app.bundleIdentifier, let name = app.localizedName else { continue }
                let found = await session.items(pid: app.processIdentifier, bundleID: id, name: name, attribute: attribute)
                if Task.isCancelled { return }
                items.append(contentsOf: found)
            }
            hint = items.isEmpty ? "没有可用的菜单栏项目" : "点击将触发对应应用的菜单栏按钮。"
        }
    }
}
