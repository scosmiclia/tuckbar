import AppKit
import SwiftUI

@main
struct Tuckbar: App {
    @NSApplicationDelegateAdaptor(Agent.self) private var agent

    var body: some Scene {
        MenuBarExtra("Tuckbar", systemImage: "rectangle.split.2x1") {
            RunningApps()
        }
    }
}

final class Agent: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}

private struct RunningApps: View {
    @State private var apps: [NSRunningApplication] = []

    var body: some View {
        Section("Running Apps") {
            ForEach(apps, id: \.processIdentifier) { app in
                Button(app.localizedName ?? "Untitled") {
                    app.activate()
                }
            }
        }
        .onReceive(NSWorkspace.shared.publisher(for: \.runningApplications)) { running in
            apps = running.filter {
                $0.activationPolicy == .regular && $0 != .current
            }.sorted {
                ($0.localizedName ?? "").localizedStandardCompare($1.localizedName ?? "") == .orderedAscending
            }
        }
        Divider()
        Button("Quit Tuckbar") { NSApp.terminate(nil) }
            .keyboardShortcut("q")
    }
}
