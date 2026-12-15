import AppKit
import SwiftUI

private struct BoardButtonSkin: ButtonStyle {
    let selected: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduced
    @Environment(\.accessibilityDifferentiateWithoutColor) private var differentiate
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: selected ? .semibold : .medium))
            .frame(minWidth: 27, minHeight: 27)
            .background(selected ? Color.accentColor.opacity(0.18) : Color.clear, in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                if selected {
                    RoundedRectangle(cornerRadius: 9).strokeBorder(Color.accentColor.opacity(differentiate ? 1 : 0.44))
                }
            }.contentShape(Rectangle())
            .opacity(enabled ? 1 : 0.36)
            .scaleEffect(!reduced && configuration.isPressed ? 0.88 : 1)
            .animation(reduced ? nil : .snappy(duration: 0.19), value: selected)
            .animation(reduced ? nil : .snappy(duration: 0.16), value: configuration.isPressed)
    }
}

@MainActor
struct LinkedBoardDock: View {
    @ObservedObject var session: DrawingSession
    let size: CGSize
    let update: (LinkedViewport, Bool) -> Void
    let fit: (Bool) -> Void
    @State private var remembered: [PenKind: BrushSettings] = [:]
    @State private var colours: [PenKind: InkColor] = [:]
    @State private var lastPen = PenKind.technical
    @State private var customColour = false
    @State private var showDiagrams = false

    private var camera: LinkedViewport { .init(zoom: session.zoom, origin: session.cameraOffset) }
    private var hasSelection: Bool { !session.selectedIDs.isEmpty }
    private var tool: DrawTool { session.tool }
    private let names = ["Graphite", "Blue", "Teal", "Red", "Amber", "Violet"]
    private let quick: [DrawTool] = [.select, .ink, .eraser, .arrow, .text]
    private var highlighter: Bool { tool == .ink && session.pen == .highlighter }

    var body: some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                ViewThatFits(in: .horizontal) {
                    Label(session.board.title, systemImage: "pencil.and.outline").font(.callout.weight(.semibold))
                        .lineLimit(1).fixedSize()
                    Text("Whiteboard").font(.callout.weight(.semibold))
                    Image(systemName: "pencil.and.outline")
                }.frame(maxWidth: .infinity, alignment: .leading).clipped()
                button("Undo whiteboard edit", "arrow.uturn.backward") { session.undo() }.disabled(!session.canUndo)
                button("Redo whiteboard edit", "arrow.uturn.forward") { session.redo() }.disabled(!session.canRedo)
                Divider().frame(height: 15).padding(.horizontal, 2)
                if size.width >= 395 {
                    button("Zoom out", "minus") { zoom(session.zoom / 1.3) }.disabled(session.zoom <= 0.005)
                }
                zoomMenu
                if size.width >= 395 {
                    button("Zoom in", "plus") { zoom(session.zoom * 1.3) }.disabled(session.zoom >= 16)
                }
                options
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    tools(extended: true)
                    Spacer(minLength: 2)
                    choices(full: true)
                }
                HStack(spacing: 6) {
                    tools(extended: false)
                    Spacer(minLength: 2)
                    choices(full: true)
                }
                HStack(spacing: 6) {
                    tools(extended: false)
                    Spacer(minLength: 2)
                    choices(full: false)
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 6) {
                        tools(extended: false)
                        choices(full: false)
                    }
                }.scrollIndicators(.hidden)
            }.frame(height: 31)
        }.padding(.horizontal, 10).padding(.vertical, 6).background(.thinMaterial)
            .menuStyle(.borderlessButton).menuIndicator(.hidden).controlSize(.small)
            .disabled(session.isInputActive)
    }

    private func zoom(_ factor: CGFloat) {
        update(camera.zoomed(to: factor, in: size), false)
    }

    private func button(_ name: String, _ symbol: String, selected: Bool = false, act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol) }
            .buttonStyle(BoardButtonSkin(selected: selected)).help(name).accessibilityLabel(name)
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var zoomMenu: some View {
        Menu {
            Button("Fit sheet", systemImage: "rectangle.arrowtriangle.2.inward") { fit(false) }
            Button("Fit drawing", systemImage: "viewfinder") { fit(true) }.disabled(session.board.elements.isEmpty)
            Divider()
            ForEach([25, 50, 100, 200, 400], id: \.self) { value in
                Button("\(value)%") { zoom(Double(value) / 100) }
            }
        } label: {
            Text("\(Int((session.zoom * 100).rounded()))%")
                .font(.caption.monospacedDigit().weight(.semibold)).frame(minWidth: 40, minHeight: 22)
        }.fixedSize().accessibilityLabel("Whiteboard zoom").accessibilityValue("\(Int((session.zoom * 100).rounded())) percent")
            .help("Fit the whole sheet or focus the drawing")
    }

    private func pick(_ pen: PenKind) {
        remembered[session.pen] = session.brushSettings
        colours[session.pen] = session.color
        session.tool = .ink
        if pen != .highlighter { lastPen = pen }
        if pen != session.pen {
            session.pen = pen
            if let settings = remembered[pen] { session.brushSettings = settings }
            if let colour = colours[pen] { session.color = colour }
            else if pen == .highlighter { session.color = .amber }
        }
        session.selectedIDs.removeAll()
    }

    private func choose(_ option: DrawTool) {
        if option == .ink { pick(lastPen); return }
        if session.pen == .highlighter && option != .select && option != .lasso && option != .eraser {
            pick(lastPen)
        }
        session.tool = option
        if option != .select && option != .lasso { session.selectedIDs.removeAll() }
    }

    private func tools(extended: Bool) -> some View {
        HStack(spacing: 2) {
            ForEach(quick) { option in
                button(option.rawValue, option.symbol, selected: tool == option && !highlighter) { choose(option) }
                if option == .ink {
                    button("Highlighter", "highlighter", selected: highlighter) { pick(.highlighter) }
                }
            }
            if extended {
                ForEach([DrawTool.lasso, .rectangle, .ellipse]) { option in
                    button(option.rawValue, option.symbol, selected: tool == option) { choose(option) }
                }
            }
            Menu {
                ForEach(DrawTool.allCases) { option in
                    Button(option.rawValue, systemImage: option.symbol) { choose(option) }
                }
            } label: {
                Image(systemName: quick.contains(tool) ? "square.on.circle" : tool.symbol)
                    .frame(width: 23, height: 25)
                    .background(quick.contains(tool) ? Color.clear : Color.accentColor.opacity(0.15),
                                in: RoundedRectangle(cornerRadius: 7))
            }.fixedSize().help("All tools · \(tool.rawValue)").accessibilityLabel("All tools")
            stencilMenu
        }.fixedSize()
    }

    private var stencilMenu: some View {
        button("Insert diagram", "square.grid.2x2", selected: showDiagrams) {
            showDiagrams = true
        }
        .popover(isPresented: $showDiagrams, arrowEdge: .bottom) {
            DiagramGallery(paper: session.board.background) { stencil in
                showDiagrams = false
                stencil.insert(into: session, viewport: size)
            }
        }
    }

    @ViewBuilder private func choices(full: Bool) -> some View {
        HStack(spacing: 6) {
            if hasSelection && (tool == .select || tool == .lasso) {
                if full { Text("\(session.selectedIDs.count) selected").font(.caption.weight(.semibold)) }
                button("Duplicate selection", "plus.square.on.square") { session.duplicateSelection() }
                button("Delete selection", "trash") { session.deleteSelection() }
            } else {
                Menu {
                    ForEach(PenKind.allCases) { pen in
                        Button(pen.name, systemImage: pen.symbol) { pick(pen) }.help(pen.detail)
                    }
                } label: {
                    Image(systemName: "paintbrush.pointed").frame(width: 22, height: 25)
                }.fixedSize().help("Brush · " + session.pen.name).accessibilityLabel("Brush · " + session.pen.name)
                if full {
                    HStack(spacing: 2) {
                        ForEach(InkColor.palette.indices, id: \.self) { i in
                            let swatch = InkColor.palette[i]
                            let picked = swatch == session.color
                            Button {
                                setColour(swatch)
                            } label: {
                                Circle().fill(Color(nsColor: BoardRenderer.visibleColor(swatch, board: session.board))).frame(width: 15, height: 15)
                                    .overlay { Circle().strokeBorder(.white.opacity(0.35), lineWidth: 0.5) }
                                    .frame(width: 21, height: 24)
                                    .overlay {
                                        if picked { Circle().strokeBorder(.primary, lineWidth: 1.3).frame(width: 21, height: 21) }
                                    }.contentShape(Rectangle())
                            }.buttonStyle(.plain).help(names[i]).accessibilityLabel(names[i] + " ink")
                                .accessibilityAddTraits(picked ? .isSelected : [])
                        }
                    }
                }
                Menu {
                    ForEach(InkColor.palette.indices, id: \.self) { i in
                        Button(names[i]) { setColour(InkColor.palette[i]) }
                    }
                    Divider()
                    Button("Custom colour…") { customColour = true }
                } label: {
                    Image(systemName: full ? "paintpalette" : "circle.fill")
                        .foregroundStyle(full ? Color.primary : Color(nsColor: BoardRenderer.visibleColor(session.color, board: session.board))).frame(width: 21, height: 25)
                }.fixedSize().accessibilityLabel("Ink colour").help("Ink colour")
                    .popover(isPresented: $customColour) {
                        ColorPicker("Custom colour", selection: Binding(get: { session.color.swift }, set: { value in
                            guard let c = NSColor(value).usingColorSpace(.sRGB) else { return }
                            setColour(.init(r: c.redComponent, g: c.greenComponent, b: c.blueComponent))
                        }), supportsOpacity: false).padding()
                    }
                Menu {
                    ForEach([1, 2, 4, 6, 9, 16, 24, 36], id: \.self) { w in
                        Button("\(w) pt") {
                            var brush = session.brushSettings
                            let ratio = brush.minWidth / max(0.15, brush.maxWidth)
                            brush.maxWidth = Double(w)
                            brush.minWidth = max(0.15, Double(w) * ratio)
                            session.brushSettings = brush
                        }
                    }
                    Divider()
                    Picker("Line style", selection: $session.dash) {
                        ForEach(["Solid", "Dashed", "Dotted", "Centre"], id: \.self) { Text($0).tag($0) }
                    }
                } label: {
                    Image(systemName: "lineweight").frame(width: 23, height: 25)
                }.fixedSize().help("Stroke width and line style").accessibilityLabel("Stroke width")
            }
        }.fixedSize()
    }

    private func setColour(_ colour: InkColor) {
        if tool == .eraser || tool == .select || tool == .lasso { pick(lastPen) }
        session.color = colour
    }

    private var options: some View {
        Menu {
            Picker("Paper", selection: Binding(get: { session.board.background }, set: { paper in
                guard paper != session.board.background else { return }
                session.checkpoint()
                session.board.background = paper
                session.changed()
            })) {
                ForEach(BackgroundKind.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            Toggle("Snap to grid", isOn: $session.snap)
            Toggle("Recognise shapes", isOn: $session.autoShape)
            Toggle("Fill shapes", isOn: $session.fillShapes)
            Toggle("Show ruler", isOn: $session.showRuler)
            Toggle("Show protractor", isOn: $session.showProtractor)
            Divider()
            Menu("Selection") {
                Button("Duplicate selection") { session.duplicateSelection() }
                Button("Bring to front") { session.moveLayer(forward: true) }
                Button("Send to back") { session.moveLayer(forward: false) }
                Button("Delete selection") { session.deleteSelection() }
            }.disabled(!hasSelection)
            Button("Fit sheet") { fit(false) }
            Button("Fit drawing") { fit(true) }.disabled(session.board.elements.isEmpty)
            Divider()
            Button("Export PNG…", systemImage: "square.and.arrow.up") {
                BoardSnapshot.save(session.board) { error in session.error = error }
            }
        } label: { Image(systemName: "slider.horizontal.3").frame(width: 25, height: 26) }
            .fixedSize().accessibilityLabel("Board options").help("Paper, snapping, selection and PNG export")
    }
}
