import SwiftUI
import UniformTypeIdentifiers

extension Position: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        CodableRepresentation(contentType: UTType(exportedAs: "org.tuckbar.position"))
            .visibility(.ownProcess)
    }
}

struct Ordering: ViewModifier {
    let workspace: Workspace
    let item: Position
    @State private var targeted = false

    func body(content: Content) -> some View {
        content
            .overlay {
                if targeted {
                    RoundedRectangle(cornerRadius: 10).stroke(Color.accentColor, lineWidth: 2)
                        .allowsHitTesting(false)
                }
            }
            .draggable(item)
            .dropDestination(for: Position.self) { items, _ in
                guard items.count == 1, let source = items.first else { return false }
                return workspace.move(source, to: item)
            } isTargeted: { targeted = $0 }
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { event in
                guard event.modifiers.contains(.shift) else { return .ignored }
                let step = event.key == .leftArrow || event.key == .upArrow ? -1 : 1
                if let target = workspace.store.layout.neighbor(item, offset: step) {
                    workspace.move(item, to: target)
                }
                return .handled
            }
    }
}
