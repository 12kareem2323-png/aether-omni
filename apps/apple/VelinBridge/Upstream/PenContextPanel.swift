import SwiftUI
import AppKit

struct PenContextPanel: View {
    @ObservedObject var session: DrawingSession
    var onDismiss: () -> Void
    @State private var hex = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Pen menu").font(.headline); Spacer(); Button(action: onDismiss) { Image(systemName: "xmark") }.buttonStyle(.plain) }
            Picker("Brush", selection: $session.pen) { ForEach(PenKind.allCases) { Text($0.name).tag($0) } }
            ColorPicker("Colour wheel", selection: Binding(get: { session.color.swift }, set: { value in
                if let c = NSColor(value).usingColorSpace(.sRGB) { session.color = InkColor(r: c.redComponent, g: c.greenComponent, b: c.blueComponent, a: c.alphaComponent) }
            }))
            HStack {
                TextField("#RRGGBB", text: $hex).textFieldStyle(.roundedBorder).font(.system(.caption, design: .monospaced))
                Button("Set") { if let colour = InkColor.parseHex(hex) { session.color = colour } else { session.status = "Enter a hex colour such as #147D91" } }
            }
            Toggle("Hold to straighten", isOn: $session.autoShape)
            HStack { Text("New line length"); TextField("mm", value: $session.fixedLineLengthMM, format: .number).textFieldStyle(.roundedBorder).frame(width: 80); Text("mm") }.font(.caption)
            Text("Set 0 for free length. Hold at the end to snap; the last line's exact length can be edited below.").font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button("Dimension last line") {
                if let line = session.board.elements.last(where: { [.line, .dimension].contains($0.kind) }) { session.pendingDimensionID = line.id; onDismiss() }
                else { session.status = "Draw or straighten a line first" }
            }
        }.padding(18).frame(width: 310).background(GlassSurface())
        .onAppear { hex = session.color.hexString }
        .onChange(of: session.color) { _, _ in hex = session.color.hexString }
    }
}
