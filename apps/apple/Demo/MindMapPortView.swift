import SwiftUI

struct MindMapPortView: View {
  @ObservedObject var session: NotesSession
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var tree: MindMapPort?
  @State private var collapsed: Set<Int> = []

  private let nodeWidth: CGFloat = 160
  private let columnWidth: CGFloat = 193
  private let rowHeight: CGFloat = 52

  var body: some View {
    Group {
      if let tree, !tree.nodes.isEmpty {
        diagram(tree)
        if tree.omitted > 0 {
          Text("Showing the first \(PluginNoteInsights.previewLimit) headings.")
            .font(.caption).foregroundStyle(.secondary)
        }
      } else if tree != nil {
        ContentUnavailableView("No headings yet", systemImage: "list.bullet.indent",
          description: Text("Add a Markdown heading to start a branch in this note."))
      } else {
        ProgressView("Reading headings")
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    }
    .task(id: session.textRevision) {
      let source = session.text, title = session.title
      let worker = Task.detached(priority: .userInitiated) {
        MindMapPort(markdown: source, title: title)
      }
      let result = await withTaskCancellationHandler { await worker.value } onCancel: { worker.cancel() }
      guard !Task.isCancelled else { return }
      collapsed.removeAll()
      tree = result
    }
  }

  private func diagram(_ tree: MindMapPort) -> some View {
    let visible = tree.placements(collapsed: collapsed)
    let centers = Dictionary(uniqueKeysWithValues: visible.map {
      ($0.id, CGPoint(x: nodeWidth / 2 + 8 + CGFloat($0.depth) * columnWidth,
                      y: rowHeight / 2 + CGFloat($0.row) * rowHeight))
    })
    let width = CGFloat(visible.map(\.depth).max() ?? 0) * columnWidth + nodeWidth + 16
    let height = (CGFloat(visible.map(\.row).max() ?? 0) + 1) * rowHeight

    return GeometryReader { viewport in
      ScrollView([.horizontal, .vertical]) {
        ZStack(alignment: .topLeading) {
          Canvas { context, _ in
            for placement in visible {
              guard let parent = tree.nodes[placement.id].parent,
                    let start = centers[parent], let end = centers[placement.id] else { continue }
              let left = CGPoint(x: start.x + nodeWidth / 2, y: start.y)
              let right = CGPoint(x: end.x - nodeWidth / 2, y: end.y)
              let midX = (left.x + right.x) / 2
              var edge = Path()
              edge.move(to: left)
              edge.addCurve(to: right, control1: CGPoint(x: midX, y: left.y), control2: CGPoint(x: midX, y: right.y))
              context.stroke(edge, with: .color(session.vaultStyle.effectiveAccent.opacity(0.65)), lineWidth: 1.5)
            }
          }.accessibilityHidden(true)
          ForEach(visible) { placement in
            if let center = centers[placement.id] {
              nodeView(tree.nodes[placement.id], depth: placement.depth).position(center)
            }
          }
        }
        .frame(width: width, height: height)
        .frame(minWidth: viewport.size.width, minHeight: viewport.size.height, alignment: .leading)
      }
    }
  }

  @ViewBuilder private func nodeView(_ node: MindMapPort.Node, depth: Int) -> some View {
    let hasChildren = !node.children.isEmpty
    let folded = collapsed.contains(node.id)
    let label = HStack(spacing: 5) {
      if hasChildren {
        Image(systemName: folded ? "chevron.right" : "chevron.down").font(.caption2)
      }
      Text(verbatim: node.title).lineLimit(2).multilineTextAlignment(.leading)
    }
    .padding(.horizontal, 10).frame(width: nodeWidth, height: 42, alignment: .leading)
    .font(.system(depth == 0 ? .headline : .callout, design: session.vaultStyle.theme?.typeface.design ?? .default))
    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(depth == 0 ? session.vaultStyle.effectiveAccent : .secondary.opacity(0.3)) }
    .help(node.title)

    if hasChildren {
      Button {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
          if folded { collapsed.remove(node.id) } else { collapsed.insert(node.id) }
        }
      } label: { label }
      .buttonStyle(.plain).accessibilityLabel(node.title)
      .accessibilityValue(folded ? "Collapsed" : "Expanded")
      .accessibilityHint(folded ? "Show child headings" : "Hide child headings")
    } else {
      label.accessibilityLabel(node.title)
    }
  }
}
