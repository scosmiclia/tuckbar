import Testing
@testable import Tuckbar

@Test func fixedEventVocabulary() {
    #expect(Signal("download:10") == .download(10))
    #expect(Signal("download:100") == .clear)
    #expect(Signal("brightness:0") == .brightness(0))
    #expect(Signal("interrupted") == .interrupted)
    #expect(Signal("waiting") == .waiting)
    for value in ["download:110", "download:-1", "download:", "open:file", "volume:60", "clear:1"] {
        #expect(Signal(value) == nil)
    }
}

@Test func activityPreemptionAndReturn() {
    func current(_ signal: Signal?, hud: Signal? = nil, expanded: Bool = false, issue: Bool = false,
                 restoring: String? = nil, music: Bool = true) -> Activity {
        Activity.current(expanded: expanded, hud: hud, issue: issue, restoring: restoring,
                         fraction: 0.5, signal: signal, music: music)
    }
    #expect(current(nil, music: false) == .quiet)
    #expect(current(nil) == .music)
    #expect(current(.download(20)) == .task("下载", 0.2))
    #expect(current(.waiting, restoring: "写作") == .task("写作", 0.5))
    #expect(current(.download(30), issue: true) == .problem)
    #expect(current(.interrupted, hud: .volume(60)) == .transient(.volume(60)))
    #expect(current(.interrupted, hud: .volume(60), expanded: true) == .panel)
    #expect(current(.interrupted) == .problem)
    #expect(current(.waiting) == .task("处理中", nil))
}
