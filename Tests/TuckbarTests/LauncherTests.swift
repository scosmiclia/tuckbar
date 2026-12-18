import Foundation
import Testing
@testable import Tuckbar

private func app(_ id: String, _ pid: Int32, active: Bool = false) -> RunningApp {
    RunningApp(id: id, pid: pid, url: URL(fileURLWithPath: "/Demo/" + id + ".app"), isFrontmost: active)
}

@Test func activationDoesNotReorder() {
    let a = app("Ink", 1)
    let b = app("Orbit", 2)
    let front = app("Orbit", 2, active: true)
    #expect(orderedApps(previous: [a, b], snapshot: [front, a]) == [a, front])
}

@Test func duplicateProcessesPreferForeground() {
    let old = app("Ink", 1)
    let front = app("Ink", 2, active: true)
    for snapshot in [[old, front], [front, old]] {
        #expect(orderedApps(previous: [], snapshot: snapshot) == [front])
    }
}

@Test func quitRelaunchAndEmptyDesktop() {
    let old = [app("Ink", 1), app("Orbit", 2)]
    let relaunched = app("Orbit", 3)
    let new = app("Memo", 4)
    #expect(orderedApps(previous: old, snapshot: [new, relaunched]) == [relaunched, new])
    #expect(orderedApps(previous: old, snapshot: []) == [])
}

@Test func runningTargetSkipsLaunch() {
    let target = LaunchTarget.resolve(id: "Ink", running: [app("Ink", 4)]) { _ in
        Issue.record("A running application must not be resolved for a second launch")
        return nil
    }
    #expect(target == .running(4))
}

@Test func installedAndMissingTargets() {
    let url = app("Orbit", 1).url
    #expect(LaunchTarget.resolve(id: "Orbit", running: [], installed: { _ in url }) == .installed(url))
    #expect(LaunchTarget.resolve(id: "Ink", running: [], installed: { _ in nil }) == .missing)
}

@Test func presetsHaveStableKeys() {
    #expect(Set(AppGroup.presets.map(\.id)).count == AppGroup.presets.count)
    for group in AppGroup.presets {
        #expect(Set(group.members).count == group.members.count)
        #expect(!group.members.isEmpty)
    }
}
