import SwiftUI

struct ApplicationIcon: View {
    let url: URL
    let size: CGFloat

    var body: some View {
        // Ask AppKit for a larger representation before SwiftUI resizes the icon.
        // NSWorkspace can share the original image between several views.
        let original = NSWorkspace.shared.icon(forFile: url.path)
        let image = original.copy() as? NSImage
        image?.size = NSSize(width: size * 2, height: size * 2)
        return Image(nsImage: image ?? original)
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}
