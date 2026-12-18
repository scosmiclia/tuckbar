import AppKit
import ApplicationServices

/// Coordinates use the Accessibility origin (top left of the primary display).
struct DisplayArea: Sendable {
    let number: UInt32
    let bounds: CGRect

    @MainActor static func current() -> [Self] {
        let screens = NSScreen.screens
        guard let top = screens.first?.frame.maxY else { return [] }
        return screens.compactMap { screen in
            let frame = screen.visibleFrame
            guard frame.width > 0, frame.height > 0 else { return nil }
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            return Self(number: number?.uint32Value ?? 0,
                        bounds: CGRect(x: frame.minX, y: top - frame.maxY,
                                       width: frame.width, height: frame.height))
        }
    }
}

struct SavedWindow: Codable, Equatable, Sendable {
    let display: UInt32
    let relative: CGRect
    var document: URL?

    var valid: Bool {
        relative.width > 0 && relative.height > 0 && relative.minX >= 0 && relative.minY >= 0
            && relative.maxX <= 1.00001 && relative.maxY <= 1.00001
            && (document.map(Self.local) ?? true)
    }

    static func local(_ url: URL) -> Bool {
        url.isFileURL && (url.host ?? "").isEmpty && url.path.hasPrefix("/") && !url.path.hasPrefix("//")
    }

    static func readable(_ url: URL) -> Bool {
        guard local(url), let values = try? url.resourceValues(forKeys: [
            .isRegularFileKey, .isReadableKey, .isExecutableKey, .isSymbolicLinkKey, .volumeIsLocalKey
        ]) else { return false }
        return values.isRegularFile == true && values.isReadable == true && values.isExecutable != true
            && values.isSymbolicLink != true && values.volumeIsLocal == true
    }

    init?(frame: CGRect, areas: [DisplayArea], document: URL?) {
        func overlap(_ screen: DisplayArea) -> CGFloat {
            let visible = screen.bounds.intersection(frame)
            return visible.isNull ? 0 : visible.width * visible.height
        }
        guard let screen = areas.max(by: { overlap($0) < overlap($1) }), overlap(screen) > 0 else { return nil }
        let b = screen.bounds
        let w = min(1, frame.width / b.width)
        let h = min(1, frame.height / b.height)
        display = screen.number
        relative = CGRect(x: min(1 - w, max(0, (frame.minX - b.minX) / b.width)),
                          y: min(1 - h, max(0, (frame.minY - b.minY) / b.height)),
                          width: w, height: h)
        self.document = document
    }

    func frame(in areas: [DisplayArea]) -> CGRect? {
        guard valid, let screen = areas.first(where: { $0.number == display }) ?? areas.first else { return nil }
        let b = screen.bounds
        return CGRect(x: b.minX + relative.minX * b.width, y: b.minY + relative.minY * b.height,
                      width: relative.width * b.width, height: relative.height * b.height).integral.intersection(b)
    }
}

/// AX calls can wait for another process. Keep all AX references off the UI thread.
actor WindowAccess {
    private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var object: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &object) == .success else { return nil }
        return object
    }

    private func application(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.35)
        return app
    }

    private func focused(_ app: AXUIElement) -> AXUIElement? {
        for key in [kAXFocusedWindowAttribute, kAXMainWindowAttribute] {
            if let value = attribute(app, key), CFGetTypeID(value) == AXUIElementGetTypeID() {
                return (value as! AXUIElement)
            }
        }
        return nil
    }

    private func document(_ window: AXUIElement) -> URL? {
        guard let raw = attribute(window, kAXDocumentAttribute) as? String,
              let url = URL(string: raw), SavedWindow.local(url) else { return nil }
        return url.standardizedFileURL
    }

    private func standard(_ window: AXUIElement) -> Bool {
        guard (attribute(window, kAXSubroleAttribute) as? String) == kAXStandardWindowSubrole else { return false }
        guard (attribute(window, kAXMinimizedAttribute) as? Bool) != true else { return false }
        return (attribute(window, "AXFullScreen") as? Bool) != true
    }

    func capture(pid: pid_t, areas: [DisplayArea], includeDocument: Bool) -> SavedWindow? {
        guard AXIsProcessTrusted(), let window = focused(application(pid)), standard(window),
              let p = attribute(window, kAXPositionAttribute), CFGetTypeID(p) == AXValueGetTypeID(),
              let s = attribute(window, kAXSizeAttribute), CFGetTypeID(s) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(p as! AXValue, .cgPoint, &point),
              AXValueGetValue(s as! AXValue, .cgSize, &size) else { return nil }
        let url = includeDocument ? document(window).flatMap { SavedWindow.readable($0) ? $0 : nil } : nil
        return SavedWindow(frame: CGRect(origin: point, size: size), areas: areas, document: url)
    }

    func restore(pid: pid_t, saved: SavedWindow, frame: CGRect) async -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let app = application(pid)
        for attempt in 0..<10 {
            if attempt > 0 { try? await Task.sleep(for: .milliseconds(150)) }
            guard !Task.isCancelled else { return false }
            let window: AXUIElement?
            if let url = saved.document {
                let windows = attribute(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
                window = windows.first { document($0) == url.standardizedFileURL }
            } else {
                window = focused(app)
            }
            guard let window, standard(window) else { continue }
            var origin = frame.origin
            var size = frame.size
            guard let point = AXValueCreate(.cgPoint, &origin), let dimensions = AXValueCreate(.cgSize, &size)
            else { return false }
            let resized = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, dimensions)
            let moved = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, point)
            return resized == .success && moved == .success
        }
        return false
    }
}
