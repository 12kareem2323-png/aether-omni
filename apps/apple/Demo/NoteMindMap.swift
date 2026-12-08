import SwiftUI

struct NoteMindMap: View {
  @ObservedObject var session: NotesSession
  let matches: [RelatedPage]
  let open: (URL) -> Void
  @State private var selection: URL?
  @State private var currentNote = false
  @Environment(\.dismiss) private var dismiss
  @Environment(\.accessibilityReduceMotion) private var reduceMotion

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Label("Mind map", systemImage: "point.3.connected.trianglepath.dotted").font(.title2.bold())
        Spacer()
        Button("Done") { dismiss() }.keyboardShortcut(.cancelAction)
      }
      Picker("Mind map", selection: $currentNote) {
        Text("Related notes").tag(false)
        Text("This note").tag(true)
      }.pickerStyle(.segmented).labelsHidden()
      if currentNote {
        MindMapPortView(session: session)
      } else if matches.isEmpty {
        ContentUnavailableView("No connections yet", systemImage: "link", description: Text("Create a [[page link]] or add another note about the same subject."))
      } else {
        let branch = Array(matches.prefix(6))
        GeometryReader { geometry in
          let size = geometry.size
          let center = CGPoint(x: size.width / 2, y: size.height / 2)
          let points = branch.indices.map { i in
            let angle = (Double(i) / Double(branch.count)) * 2 * .pi - .pi / 2
            return CGPoint(x: center.x + (center.x - 88) * cos(angle), y: center.y + (center.y - 36) * sin(angle))
          }
          ZStack {
            Canvas { context, _ in
              for i in branch.indices {
                var path = Path()
                path.move(to: center); path.addLine(to: points[i])
                let saved = branch[i].linked || branch[i].reason == "Links to this page"
                context.stroke(path, with: .color(saved ? session.vaultStyle.effectiveAccent : .secondary.opacity(0.7)), style: StrokeStyle(lineWidth: 1.5, dash: saved ? [] : [4, 5]))
              }
            }.accessibilityHidden(true)
            Text(session.title).font(.headline).lineLimit(2).multilineTextAlignment(.center)
              .padding(10).frame(maxWidth: 150).background(.regularMaterial, in: Capsule())
              .overlay { Capsule().strokeBorder(session.vaultStyle.effectiveAccent.opacity(0.7)) }.position(center)
            ForEach(branch.indices, id: \.self) { i in
              let result = branch[i]
              Button {
                withAnimation(reduceMotion ? nil : .snappy(duration: 0.18)) { selection = result.id }
              } label: {
                VStack(spacing: 2) {
                  Text(result.page.title).font(.system(.callout, design: session.vaultStyle.theme?.typeface.design ?? .default, weight: .medium)).lineLimit(2)
                  Text(result.id.deletingLastPathComponent().lastPathComponent).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }.padding(.horizontal, 8).padding(.vertical, 5).frame(width: 145)
                  .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 9))
                  .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(selection == result.id ? session.vaultStyle.effectiveAccent : .secondary.opacity(0.25)) }
              }.buttonStyle(.plain).position(points[i])
            }
          }
        }
        if let match = matches.first(where: { $0.id == selection }) {
          HStack {
            VStack(alignment: .leading, spacing: 2) {
              Text(match.page.title).font(.headline)
              Text(match.reason).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button("Open note") { open(match.id) }.keyboardShortcut(.defaultAction)
          }
        } else {
          Text("Solid lines show saved links. Dotted lines show shared topics.").font(.caption).foregroundStyle(.secondary)
        }
      }
    }.padding(20).frame(width: 610, height: 415)
    .background { if let theme = session.vaultStyle.theme { ZStack { theme.paper; PaperRuling(preset: theme) } } }
  }
}

