import SwiftUI
import AppKit

/// A small rendering of the same objects that will enter the document.
/// This never snapshots the note or allocates a board-sized backing image.
@MainActor
struct DiagramGallery: View {
    let paper: BackgroundKind
    let insert: (BoardStencil) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Insert diagram").font(.headline)
                Spacer()
                Button("Close", systemImage: "xmark.circle.fill") { dismiss() }
                    .buttonStyle(.plain).labelStyle(.iconOnly)
                    .foregroundStyle(.secondary).keyboardShortcut(.cancelAction)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 2), spacing: 9) {
                ForEach(BoardStencil.allCases) { diagram in
                    DiagramTile(diagram: diagram, paper: paper) { insert(diagram) }
                }
            }
            Text("Move the pieces together or edit each one.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .padding(14).frame(width: 322)
    }
}

@MainActor
private struct DiagramTile: View {
    let diagram: BoardStencil
    let paper: BackgroundKind
    let insert: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false

    private var thumbnail: NSImage {
        var board = Board()
        board.background = paper == .dark || paper == .blueprint ? paper : .plain
        board.width = 1000
        board.height = 470
        board.elements = diagram.components(at: .init(x: 500, y: 235), scale: 1).map { source in
            var preview = source
            preview.width = max(9, preview.width * 2)
            return preview
        }
        return BoardRenderer.image(board: board, scale: 0.32)
    }

    var body: some View {
        Button(action: insert) {
            VStack(spacing: 4) {
                Image(nsImage: thumbnail).resizable().scaledToFill().frame(height: 63)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9)
                        .strokeBorder(hovering ? Color.accentColor : Color.secondary.opacity(0.28), lineWidth: hovering ? 2 : 1) }
                    .accessibilityHidden(true)
                Text(diagram.rawValue).font(.callout.weight(.medium)).lineLimit(1)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Insert " + diagram.rawValue)
        .onHover { hovering = $0 }
        .scaleEffect(hovering && !reduceMotion ? 1.025 : 1)
        .animation(reduceMotion ? nil : .snappy(duration: 0.18), value: hovering)
    }
}
