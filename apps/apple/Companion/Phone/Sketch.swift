import PencilKit
import SwiftUI

/// Only local Aether sketch IDs can resolve here. Arbitrary Markdown links
/// never trigger file reads or remote image requests.
struct SketchRef: Identifiable, Hashable, Sendable {
    let id: UUID
    private static let start = "![Sketch](_assets/sketch-"
    var markdown: String { Self.start + id.uuidString + ".png)" }

    static func last(in text: String) -> SketchRef? {
        guard let range = text.range(of: start, options: .backwards) else { return nil }
        let rest = text[range.upperBound...]
        guard rest.dropFirst(36).hasPrefix(".png)"),
              let id = UUID(uuidString: String(rest.prefix(36))) else { return nil }
        return SketchRef(id: id)
    }

    func save(pixels: Data, ink: Data, expected: SketchRevision?) async throws {
        try await PocketStore.live.saveSketch(self, pixels: pixels, ink: ink, expected: expected)
    }

    func read(ink: Bool = false) async throws -> Data {
        try await PocketStore.live.sketchData(self, ink: ink)
    }
}

struct SketchStrip: View {
    let reference: SketchRef
    let add: () -> Void
    let edit: () -> Void
    @State private var image: UIImage?
    @State private var show = false
    @State private var missing = false

    var body: some View {
        // A conditional Group with no image has no view on which to start
        // the asynchronous load. Keep this container alive from first render.
        VStack(spacing: 0) {
            if let image {
                HStack(spacing: 12) {
                    Button { show = true } label: {
                        Image(uiImage: image).resizable().scaledToFit()
                            .frame(width: 82, height: 54).background(.white, in: .rect(cornerRadius: 8))
                            .clipShape(.rect(cornerRadius: 8))
                    }.accessibilityLabel("View sketch").accessibilityIdentifier("sketch.view")
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Latest sketch").font(.subheadline.weight(.semibold))
                        Button("Edit drawing", action: edit).font(.footnote).accessibilityIdentifier("sketch.edit")
                    }
                    Spacer()
                    ShareLink(item: Image(uiImage: image), preview: SharePreview("Sketch", image: Image(uiImage: image)))
                        .labelStyle(.iconOnly)
                    Button("Add drawing", systemImage: "plus.circle", action: add).labelStyle(.iconOnly)
                }.padding(.horizontal, 22).padding(.vertical, 8)
            } else if missing {
                Label("Sketch file unavailable", systemImage: "photo.badge.exclamationmark")
                    .font(.footnote).foregroundStyle(.secondary).padding(10)
            } else {
                ProgressView("Loading drawing").font(.footnote).padding(8)
            }
        }
        .task(id: reference) { await load() }
        .sheet(isPresented: $show) {
            NavigationStack {
                if let image { Image(uiImage: image).resizable().scaledToFit() }
            }.presentationDragIndicator(.visible)
        }
    }

    private func load() async {
        missing = false
        image = nil
        let data = try? await reference.read()
        guard !Task.isCancelled else { return }
        image = data.flatMap { data in UIImage(data: data) }
        missing = image == nil
    }
}

struct SketchEditor: View {
    var existing: SketchRef?
    var keepBoth: ((SketchExport) async throws -> Void)?
    let insert: (SketchRef) async -> Void
    private enum Pen: String, CaseIterable, Identifiable {
        case fine = "Pen", highlight = "Highlighter", eraser = "Eraser", lasso = "Lasso"
        var id: Self { self }
        var icon: String {
            switch self {
            case .fine: "pencil.tip"
            case .highlight: "highlighter"
            case .eraser: "eraser"
            case .lasso: "lasso"
            }
        }
    }

    @StateObject private var surface = SketchSession()
    private var canvas: PKCanvasView { surface.canvas }
    @State private var pen: Pen = .fine
    @State private var color = UIColor.systemIndigo
    @State private var paper = SketchPaper.plain
    @Namespace private var penSelection
    @Namespace private var toneSelection
    @State private var undoPulse = 0
    @State private var redoPulse = 0
    @State private var ruler = false
    @State private var pencilOnly = false
    @State private var nib = 1
    @State private var showPaper = false
    @State private var presets = false
    @StudioQuiet private var reduceMotion
    @Environment(\.dynamicTypeSize) private var typeScale
    @State private var saving = false
    @State private var error: String?
    @State private var discarding = false
    @State private var loaded = false
    @State private var initialRevision: SketchRevision?
    @State private var initialDrawing: PKDrawing?
    @State private var initialPaper: SketchPaper = .plain
    @State private var conflict = false
    @State private var hasInk = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let error { Text(error).font(.footnote).foregroundStyle(.red).padding() }
                colors
                ZStack {
                    PencilSurface(view: surface.viewport, paper: paper, hasInk: $hasInk)
                        .accessibilityIdentifier("sketch.canvas")
                        .disabled(!loaded || saving)
                    if saving {
                        ProgressView("Saving sketch…").padding()
                            .background(.regularMaterial, in: .rect(cornerRadius: 16))
                    }
                }
                .clipShape(.rect(cornerRadius: 18, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(.quaternary, lineWidth: 0.7))
                .padding(.horizontal, 8)
                tools
            }
            .navigationTitle(existing == nil ? "Sketch" : "Edit sketch")
            .navigationBarTitleDisplayMode(.inline)
            .background(Color(uiColor: .secondarySystemBackground))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if !loaded || !changed { dismiss() }
                        else { discarding = true }
                    }.disabled(saving).accessibilityIdentifier("sketch.cancel")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Fit drawing", systemImage: "arrow.up.left.and.arrow.down.right") { surface.viewport.fit() }
                        .labelStyle(.iconOnly).accessibilityIdentifier("sketch.fit")
                        .disabled(!loaded || saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(existing == nil ? "Insert" : "Save") { save() }
                        .disabled(!loaded || !hasInk || saving)
                        .accessibilityIdentifier("sketch.insert")
                }
            }
            .interactiveDismissDisabled(saving || hasInk || (existing != nil && loaded))
            .alert("This drawing changed elsewhere", isPresented: $conflict) {
                Button("Keep both") { save(asCopy: true) }
                Button("Keep editing", role: .cancel) {}
            } message: {
                Text("Keep both saves your sketch in a new note called Recovered drawing. The original stays as it is in Files.")
            }
            .confirmationDialog("Discard drawing changes?", isPresented: $discarding, titleVisibility: .visible) {
                Button("Discard changes", role: .destructive) { dismiss() }
                Button("Keep drawing", role: .cancel) {}
            }
            .task {
                guard !loaded else { return }
                updateTool()
                if let existing {
                    do {
                        let source = try await PocketStore.live.openSketch(existing)
                        let drawing = try PKDrawing(data: source.ink)
                        let bounds = drawing.bounds
                        guard !drawing.strokes.isEmpty, !bounds.isInfinite, !bounds.isNull,
                              [bounds.minX, bounds.minY, bounds.maxX, bounds.maxY].allSatisfy({ $0.isFinite && abs($0) < 200_000 }),
                              max(bounds.width, bounds.height) <= 12_000 else { throw PocketError.largeSketch }
                        canvas.drawing = drawing
                        surface.viewport.fit()
                        initialDrawing = drawing
                        initialRevision = source.revision
                        if let preview = source.preview { paper = SketchPaper.fromPreview(preview) }
                        initialPaper = paper
                        hasInk = !canvas.drawing.strokes.isEmpty
                    } catch {
                        self.error = "The original Pencil drawing is unavailable. You can still share the preview."
                        return
                    }
                }
                loaded = true
            }
        }
        .presentationSizing(.page)
    }

    private var colors: some View {
        HStack(spacing: 0) {
            ForEach([UIColor.black, .systemIndigo, .systemTeal, .systemOrange, .systemRed], id: \.self) { shade in
                let active = color == shade && (pen == .fine || pen == .highlight)
                Button {
                    if pen == .eraser || pen == .lasso { pen = .fine }
                    color = shade
                    updateTool()
                } label: {
                    ZStack {
                        if active {
                            Circle().stroke(Color(uiColor: shade), lineWidth: 1.5)
                                .frame(width: 32, height: 32)
                                .matchedGeometryEffect(id: "ink", in: toneSelection)
                                .allowsHitTesting(false)
                        }
                        Circle().fill(Color(uiColor: shade)).frame(width: 24, height: 24)
                            .overlay(Circle().stroke(Color.primary.opacity(0.4), lineWidth: 0.75))
                        if active { Image(systemName: "checkmark").font(.caption.bold()).foregroundStyle(.white) }
                    }.frame(minWidth: 35, maxWidth: 44, minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(StudioPress())
                .accessibilityLabel(shade == .black ? "Black" : shade == .systemIndigo ? "Indigo" :
                    shade == .systemTeal ? "Teal" : shade == .systemOrange ? "Orange" : "Red")
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            Spacer(minLength: 0)
            Button {
                presets = true
            } label: {
                Image(systemName: "paintpalette")
                    .font(.system(size: 18, weight: .medium))
                    .frame(width: 44, height: 44).contentShape(Rectangle())
            }
            .accessibilityLabel("Pen presets").accessibilityIdentifier("sketch.pens")
            .popover(isPresented: $presets, arrowEdge: .top) {
                InkChoiceWheel(active: inkChoices.first(where: {
                    $0.shade == self.color && $0.width == nib && pen == .fine
                })?.id, choices: inkChoices) { choice in
                    if let choice {
                        pen = .fine
                        color = choice.shade
                        nib = choice.width
                        updateTool()
                    }
                    presets = false
                }
                .presentationCompactAdaptation(typeScale > .xLarge ? .sheet : .popover)
            }
            historyControl(forward: false, pulse: undoPulse)
            historyControl(forward: true, pulse: redoPulse)
        }.padding(.horizontal, 4).frame(maxWidth: 430).labelStyle(.iconOnly)
            .animation(reduceMotion ? nil : StudioTiming.spring, value: color)
            .disabled(!loaded || saving)
    }

    private var inkChoices: [InkChoice] {
        [
            .init(name: "Line", shade: .black, ink: "Black", width: 0),
            .init(name: "Label", shade: .systemIndigo, ink: "Indigo", width: 1),
            .init(name: "Title", shade: .systemIndigo, ink: "Indigo", width: 2),
            .init(name: "Mark", shade: .systemRed, ink: "Red", width: 2),
            .init(name: "Edit", shade: .systemRed, ink: "Red", width: 0),
            .init(name: "Check", shade: .systemTeal, ink: "Teal", width: 1)
        ]
    }

    private func historyControl(forward: Bool, pulse: Int) -> some View {
        Button {
            guard let history = canvas.undoManager else { return }
            if forward && history.canRedo {
                history.redo()
                if !reduceMotion { redoPulse &+= 1 }
            } else if !forward && history.canUndo {
                history.undo()
                if !reduceMotion { undoPulse &+= 1 }
            }
        } label: {
            Image(systemName: forward ? "arrow.uturn.forward" : "arrow.uturn.backward")
                .symbolEffect(.bounce, value: pulse)
                .symbolEffectsRemoved(reduceMotion)
                .frame(width: 44, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(forward ? "Redo" : "Undo")
        .accessibilityIdentifier(forward ? "sketch.redo" : "sketch.undo")
    }

    private var tools: some View {
        HStack(spacing: 1) {
            ForEach(Pen.allCases) { tool in
                control(tool.rawValue, symbol: tool.icon, selected: tool == pen, penTool: true) {
                    pen = tool
                    updateTool()
                }.accessibilityIdentifier("sketch.tool.\(tool.id.rawValue.lowercased())")
            }
            Divider().frame(height: 22).padding(.horizontal, 3)
            control("Ruler", symbol: "ruler", selected: ruler) {
                ruler.toggle()
                canvas.isRulerActive = ruler
            }.accessibilityIdentifier("sketch.ruler")
            control("Paper and pen", symbol: "slider.horizontal.3", selected: showPaper) {
                showPaper = true
            }.accessibilityIdentifier("sketch.paper")
        }.padding(.horizontal, 6).padding(.vertical, 5)
            .frame(maxWidth: 388)
            .modifier(NotebookPalette())
            .padding(10)
            .disabled(!loaded || saving)
            .sheet(isPresented: $showPaper) { options }
    }

    private func control(_ label: String, symbol: String, selected: Bool, penTool: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: selected ? .semibold : .medium))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(Color.primary)
                .frame(minWidth: 44, maxWidth: .infinity, minHeight: 44)
                .background {
                    if selected {
                        if penTool && !reduceMotion {
                            Capsule().fill(Color.indigo.opacity(0.20))
                                .overlay { Capsule().strokeBorder(.indigo.opacity(0.74)) }
                                .matchedGeometryEffect(id: "pen", in: penSelection)
                                .allowsHitTesting(false)
                        } else {
                            Capsule().fill(Color.indigo.opacity(0.20))
                                .overlay { Capsule().strokeBorder(.indigo.opacity(0.74)) }
                        }
                    }
                }
                .contentShape(Capsule())
        }
        .animation(reduceMotion ? nil : StudioTiming.spring, value: selected)
        .accessibilityLabel(label).accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(label, systemImage: symbol) }
        .help(label)
    }

    private var options: some View {
        NavigationStack {
            Form {
                Section("Paper") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: typeScale.isAccessibilitySize ? 2 : 4)) {
                        ForEach(SketchPaper.allCases) { style in
                            Button {
                                paper = style
                            } label: {
                                VStack {
                                    PaperUnderlay(paper: style).frame(height: 56)
                                        .clipShape(.rect(cornerRadius: 10))
                                        .overlay(RoundedRectangle(cornerRadius: 10)
                                            .stroke(style == paper ? Color.indigo : .secondary.opacity(0.26),
                                                    lineWidth: style == paper ? 2 : 0.5))
                                    Text(style.rawValue).font(.caption).foregroundStyle(.primary)
                                }
                            }.buttonStyle(.plain).accessibilityAddTraits(style == paper ? .isSelected : [])
                                .accessibilityIdentifier("sketch.paper.\(style.rawValue.lowercased())")
                        }
                    }.padding(.vertical, 5)
                }
                Section("Line width") {
                    Picker("Line width", selection: $nib) {
                        Text("Fine").tag(0)
                        Text("Medium").tag(1)
                        Text("Thick").tag(2)
                    }.pickerStyle(.segmented).onChange(of: nib) { _, _ in updateTool() }
                }
                if UIDevice.current.userInterfaceIdiom == .pad {
                    Section {
                        Toggle("Draw only with Apple Pencil", isOn: $pencilOnly)
                            .onChange(of: pencilOnly) { _, enabled in
                                canvas.drawingPolicy = enabled ? .pencilOnly : .anyInput
                            }
                    } footer: { Text("Leave off to draw with a finger. This applies only to the open drawing.") }
                }
            }
            .navigationTitle("Paper and pen").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showPaper = false }.accessibilityIdentifier("sketch.paper.done")
                }
            }
        }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }

    private func updateTool() {
        switch pen {
        case .eraser: canvas.tool = PKEraserTool(.vector)
        case .lasso: canvas.tool = PKLassoTool()
        case .fine: canvas.tool = PKInkingTool(.pen, color: color, width: [2.0, 3.5, 6.5][nib])
        case .highlight: canvas.tool = PKInkingTool(.marker, color: color, width: [11, 18, 27][nib])
        }
    }

    // Only compare snapshots when the student finishes. Zooming, panning
    // and choosing a tool must never re-encode the original sketch.
    private var changed: Bool {
        guard let initialDrawing else { return !canvas.drawing.strokes.isEmpty }
        return paper != initialPaper || canvas.drawing != initialDrawing
    }

    private func save(asCopy: Bool = false) {
        guard !saving, !canvas.drawing.strokes.isEmpty else { return }
        if existing != nil, !changed, initialRevision?.preview != nil, !asCopy {
            dismiss()
            return
        }
        saving = true
        error = nil
        let drawing = canvas.drawing
        Task {
            defer { saving = false }
            do {
                let export = try await SketchExport.make(drawing, paper: paper)
                if asCopy, let keepBoth {
                    try await keepBoth(export)
                } else {
                    let reference = existing ?? SketchRef(id: UUID())
                    try await reference.save(pixels: export.png, ink: export.ink, expected: initialRevision)
                    await insert(reference)
                }
                dismiss()
            } catch PocketError.changed where keepBoth != nil && !asCopy {
                conflict = true
            } catch { self.error = error.localizedDescription }
        }
    }
}

private struct PencilSurface: UIViewRepresentable {
    let view: SketchViewport
    let paper: SketchPaper
    @Binding var hasInk: Bool
    func makeCoordinator() -> Coordinator { Coordinator($hasInk) }
    func makeUIView(context: Context) -> SketchViewport {
        context.coordinator.viewport = view
        view.canvas.delegate = context.coordinator
        return view
    }
    func updateUIView(_ uiView: SketchViewport, context: Context) { uiView.show(paper) }
    static func dismantleUIView(_ view: SketchViewport, coordinator: Coordinator) { view.canvas.delegate = nil }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        weak var viewport: SketchViewport?
        let hasInk: Binding<Bool>
        init(_ hasInk: Binding<Bool>) { self.hasInk = hasInk }
        func scrollViewDidScroll(_ scrollView: UIScrollView) { viewport?.updatePaper() }
        func scrollViewDidZoom(_ scrollView: UIScrollView) { viewport?.updatePaper() }
        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            // PencilKit owns live updates. Only invalidate SwiftUI when
            // undo, erase or a first stroke changes whether saving is possible.
            let ready = !canvasView.drawing.strokes.isEmpty
            if hasInk.wrappedValue != ready { hasInk.wrappedValue = ready }
        }
    }
}

/// Presets change the next pen only. The saved PKDrawing and undo stack are
/// untouched. A list keeps large type, VoiceOver and short windows comfortable.
private struct InkChoice: Identifiable {
    let name: String
    let shade: UIColor
    let ink: String
    let width: Int
    var id: String { name }
    var size: String { ["Fine", "Medium", "Thick"][width] }
}

private struct InkChoiceWheel: View {
    let active: String?
    let choices: [InkChoice]
    let select: (InkChoice?) -> Void
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.verticalSizeClass) private var height
    @StudioQuiet private var still
    @State private var expanded = false

    var body: some View {
        Group {
            if type > .xLarge || voiceOver || height == .compact {
                ScrollView {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Pen presets").font(.headline).accessibilityAddTraits(.isHeader)
                        ForEach(choices) { choice in swatch(choice, compact: false) }
                        Button("Close") { select(nil) }.frame(minHeight: 44)
                    }.padding(16)
                }.frame(idealWidth: 310, idealHeight: 480)
            } else {
                ZStack {
                    ForEach(Array(choices.enumerated()), id: \.element.id) { index, choice in
                        let angle = Double(index) * .pi / 3
                        let x = CGFloat(101 * sin(angle))
                        let y = CGFloat(-99 * cos(angle))
                        swatch(choice, compact: true)
                            .offset(x: x, y: y)
                            .animation(nil, value: expanded)
                    }
                    Button { select(nil) } label: {
                        VStack(spacing: 5) {
                            Image(systemName: "xmark").font(.callout)
                            Text("Pens").font(.caption)
                        }
                        .frame(width: 68, height: 68)
                        .background(.quaternary, in: Circle()).contentShape(Circle())
                    }
                    .accessibilityLabel("Close pen presets")
                    .accessibilityIdentifier("sketch.pens.close")
                }
                .frame(width: 272, height: 278)
            }
        }
        .labelStyle(.titleAndIcon)
        .buttonStyle(StudioPress())
        .onAppear { expanded = true }
    }

    private func swatch(_ choice: InkChoice, compact: Bool) -> some View {
        let selected = active == choice.id
        return Button {
            select(choice)
        } label: {
            let layout = compact ? AnyLayout(VStackLayout(spacing: 5)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                // A small white swatch keeps even black strokes visible in dark mode.
                Path { p in
                    p.move(to: CGPoint(x: 4, y: 11))
                    p.addCurve(to: CGPoint(x: 40, y: 6),
                               control1: CGPoint(x: 15, y: -4), control2: CGPoint(x: 26, y: 22))
                }
                .stroke(Color(uiColor: choice.shade), style: StrokeStyle(
                    lineWidth: [1.5, 3, 6][choice.width], lineCap: .round))
                .frame(width: 44, height: 17).background(.white, in: Capsule())
                Text(compact ? choice.name : "\(choice.name) · \(choice.ink) · \(choice.size)")
                    .font(compact ? .caption.weight(.medium) : .body)
                    .foregroundStyle(.primary).fixedSize(horizontal: false, vertical: true)
                if !compact { Spacer(minLength: 0) }
            }
            .scaleEffect(still || expanded ? 1 : 0.84)
            .opacity(still || expanded ? 1 : 0.6)
            .animation(still ? nil : StudioTiming.spring, value: expanded)
            .padding(compact ? 0 : 10)
            .frame(minWidth: compact ? 78 : nil, minHeight: compact ? 66 : 48)
            .background(selected ? Color.indigo.opacity(0.14) : Color.secondary.opacity(0.07),
                        in: .rect(cornerRadius: 20))
            .overlay { if selected { RoundedRectangle(cornerRadius: 20).strokeBorder(.indigo, lineWidth: 1.5) } }
            .contentShape(.rect(cornerRadius: 20))
        }
        .accessibilityLabel("\(choice.name), \(choice.ink), \(choice.size) pen")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("sketch.preset." + choice.name.lowercased())
    }
}
