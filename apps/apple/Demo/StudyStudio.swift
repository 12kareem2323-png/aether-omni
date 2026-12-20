import Foundation
import SwiftUI
import AVKit

/// The sheet state, visible diagram and Markdown all use integer tenths of a
/// metre. A range input produces one of 17 positions and never a rounded load.
struct BeamBalance: Hashable, Sendable {
    static let steps = 2...18
    let step: Int
    init(_ step: Int = 10) {
        self.step = min(Self.steps.upperBound, max(Self.steps.lowerBound, step))
    }
    var right: Int { step * 6 }
    var left: Int { 120 - right }
    var moment: Int { right * 2 }
    var distance: String { "\(step / 10).\(step % 10)" }
    var title: String { "Balancing a beam · \(distance) m" }
    var description: String {
        "A 120 N point load acts \(distance) m from the left support on a simply supported 2 m beam. Ignore the beam’s own weight."
    }
    var reactions: String {
        "Left support \(left) newtons upwards. Right support \(right) newtons upwards."
    }
    var working: [String] {
        ["120 N × \(distance) m = \(moment) N·m",
         "Right reaction = \(moment) N·m ÷ 2 m = \(right) N upwards",
         "Left reaction = 120 N − \(right) N = \(left) N upwards"]
    }
    func markdown(drawing: String) -> String {
        """
        # \(title)

        \(description)

        \(drawing)

        ## Reactions

        Taking moments about the left support

        \(working.joined(separator: "\n\n"))

        ## Check my reasoning

        - [ ] Label both reactions on the diagram
        - [ ] Explain what changes if the load moves towards the left support

        """
    }
}

/// Native counterpart to the two website treatments. Keep the typography and
/// symbol variants here so the notebook and lessons always change together.
enum StudyStudio: String, CaseIterable, Sendable, Identifiable {
    case blue = "Blue Hour"
    case sticker = "Sticker Book"
    var id: Self { self }
    var opposite: Self { self == .blue ? .sticker : .blue }
    var symbol: String { self == .blue ? "moon.stars" : "sun.max.fill" }
    var scheme: ColorScheme { self == .blue ? .dark : .light }
    var design: Font.Design { self == .blue ? .default : .rounded }
    var weight: Font.Weight { self == .blue ? .medium : .heavy }
    var radius: CGFloat { self == .blue ? 12 : 22 }
    var canvas: Color { Self.rgb(self == .blue ? 0x171721 : 0xdceeff) }
    var card: Color { Self.rgb(self == .blue ? 0x1e1e2a : 0xffffff) }
    var interactive: Color { Self.rgb(self == .blue ? 0x272735 : 0xe9ccff) }
    var ink: Color { Self.rgb(self == .blue ? 0xededf3 : 0x000000) }
    var secondary: Color { Self.rgb(self == .blue ? 0xc3c3cc : 0x272735) }
    var action: Color { Self.rgb(self == .blue ? 0x5266eb : 0x000000) }
    var outline: Color { self == .blue ? .clear : .black }
    static func rgb(_ hex: UInt32) -> Color {
        Color(.sRGB, red: Double(hex >> 16) / 255, green: Double(hex >> 8 & 255) / 255,
              blue: Double(hex & 255) / 255, opacity: 1)
    }
    static func resource(_ asset: String, _ ext: String) -> URL? {
        Bundle.main.url(forResource: asset, withExtension: ext, subdirectory: "studio")
    }
    @MainActor private static func art(_ name: String) -> Image? {
        guard let url = resource(name, "webp") else { return nil }
        #if os(macOS)
        return NSImage(contentsOf: url).map { Image(nsImage: $0) }
        #else
        return UIImage(contentsOfFile: url.path).map { Image(uiImage: $0) }
        #endif
    }
    @MainActor private static let mountains = art("blue-hour")
    @MainActor private static let loop = art("ribbon")
    @MainActor var image: Image? { self == .blue ? Self.mountains : Self.loop }
}

struct StudioPanorama: View {
    let studio: StudyStudio
    var body: some View {
        GeometryReader { box in
            ZStack {
                studio.canvas
                if let art = studio.image {
                    if studio == .blue {
                        art.resizable().scaledToFill()
                            .frame(width: box.size.width, height: box.size.height, alignment: .bottom)
                        Color.black.opacity(0.24)
                    } else {
                        art.resizable().scaledToFit()
                            .frame(width: box.size.width * 0.66, height: box.size.height * 1.2)
                            .offset(x: box.size.width * 0.33)
                    }
                }
            }
            .frame(width: box.size.width, height: box.size.height)
            .clipped()
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// One local spring per pressed control. No timer, per-frame state on the
/// editor or animation of text insertion. Reduced motion keeps tonal feedback.
struct StudioPress: ButtonStyle {
    var calm = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(StudioTouch(pressed: configuration.isPressed, calm: calm))
    }
}

struct BeamStudio: View {
    let studio: StudyStudio
    var calm = false
    let create: @MainActor (BeamBalance) async -> Bool
    @Environment(\.dismiss) private var dismiss
    @StudioQuiet private var reduce
    @Environment(\.scenePhase) private var scene
    @State private var beam = BeamBalance()
    @State private var saving = false
    @State private var failed = false
    @State private var showingSteps = false
    @State private var playing = false
    @State private var dragging = false
    @State private var film: AVPlayer?
    private var still: Bool { reduce || calm }
    private var titleFont: Font { .system(.title2, design: studio.design, weight: studio.weight) }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Label("Beam lab", systemImage: "ruler")
                    .font(.system(.headline, design: studio.design, weight: studio.weight))
                Spacer()
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.body.bold()).frame(width: 44, height: 44).contentShape(Circle())
                }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
                    .accessibilityLabel("Close beam lab").accessibilityIdentifier("beam.close")
            }.padding(.horizontal, 22).padding(.top, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Which support carries more?").font(titleFont).accessibilityAddTraits(.isHeader)
                    Text("Move the 120 N load along the 2 m beam. Ignore the beam’s own weight.")
                        .font(.body).foregroundStyle(studio.secondary).fixedSize(horizontal: false, vertical: true)
                    controls
                    DisclosureGroup("See the calculation", isExpanded: $showingSteps) {
                        VStack(alignment: .leading, spacing: 9) {
                            Text("Take moments about the left support.").foregroundStyle(studio.secondary)
                            ForEach(beam.working.indices, id: \.self) { i in
                                Text(beam.working[i]).monospacedDigit()
                            }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 10)
                            .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                    }.accessibilityIdentifier("beam.steps")
                    if let url = StudyStudio.resource("moments", "mp4") {
                        if let film {
                            VideoPlayer(player: film).aspectRatio(16/9, contentMode: .fit)
                                .clipShape(.rect(cornerRadius: studio.radius))
                                .accessibilityLabel("Worked example at half a metre")
                            Button("Close example") { stopVideo() }
                        } else {
                            Button {
                                playing = false
                                let player = AVPlayer(url: url)
                                film = player
                                player.play()
                            } label: {
                                Label("Watch the 0.5 m example", systemImage: "play.circle").padding(.vertical, 6)
                            }.accessibilityIdentifier("beam.lesson")
                        }
                    }
                    if failed {
                        Text("The note couldn’t be saved. Check the folder and try again.")
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }.padding(.horizontal, 22).padding(.vertical, 14).frame(maxWidth: 560)
            }
            Button {
                guard !saving else { return }
                saving = true
                playing = false
                stopVideo()
                let selection = beam
                Task { @MainActor in
                    defer { saving = false }
                    if await create(selection) { dismiss() } else { failed = true }
                }
            } label: {
                Label(saving ? "Saving…" : "Keep in a new note", systemImage: "square.and.pencil")
                    .font(.system(.headline, design: studio.design, weight: .medium))
                    .foregroundStyle(.white).padding(.vertical, 14).frame(maxWidth: 520, minHeight: 46)
                    .background(studio.action, in: Capsule()).contentShape(Capsule())
            }.buttonStyle(StudioPress(calm: calm))
                .accessibilityIdentifier("beam.keep")
                .padding(.horizontal, 22).padding(.vertical, 12)
        }
        #if os(macOS)
        .frame(width: 510, height: 610)
        #endif
        .background(studio.canvas).foregroundStyle(studio.ink)
        .tint(studio.ink).buttonStyle(.plain)
        .disabled(saving).interactiveDismissDisabled(saving)
        .onDisappear { playing = false; stopVideo() }
        .onChange(of: scene) { if scene != .active { playing = false; film?.pause() } }
        .onChange(of: still) { if still { playing = false } }
        .task(id: playing) { if playing && !still { await demonstrate() } }
    }

    private var controls: some View {
        VStack(spacing: 10) {
            BeamPlot(beam: beam, studio: studio, direct: dragging || still)
            ViewThatFits(in: .horizontal) {
                HStack { readout; Spacer(); actions }
                VStack { readout; actions }
            }
            Slider(value: Binding(get: { Double(beam.step) }, set: { step in
                playing = false
                beam = BeamBalance(Int(step.rounded()))
            }), in: 2...18, step: 1) { Text("Distance from left") } onEditingChanged: { active in
                dragging = active
                if active { playing = false }
            }
                .accessibilityValue("\(beam.distance) metres. \(beam.reactions)")
                .accessibilityIdentifier("beam.range")
        }.padding(16).background(studio.card, in: .rect(cornerRadius: studio.radius))
            .overlay { RoundedRectangle(cornerRadius: studio.radius).strokeBorder(studio.outline) }
    }
    private var readout: some View {
        Text("\(beam.distance) m from left")
            .modifier(StudioDigits(value: beam.step, direct: dragging || still))
            .font(.headline).fixedSize(horizontal: true, vertical: false)
            .accessibilityIdentifier("beam.distance")
    }
    private var actions: some View {
        HStack(spacing: 8) {
            Button("Centre") { playing = false; beam = BeamBalance() }
                .accessibilityIdentifier("beam.centre")
            if !still {
                Button(playing ? "Pause" : "Play") {
                    stopVideo()
                    playing.toggle()
                }.accessibilityIdentifier("beam.play")
            }
        }.buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.regular)
    }
    private func stopVideo() {
        film?.pause()
        film = nil
    }
    private func demonstrate() async {
        let start = beam.step
        for target in start == 10 ? [5, 15, 10] : [10, start] {
            while beam.step != target {
                do { try await Task.sleep(for: .seconds(StudioTiming.step)) } catch { return }
                guard !Task.isCancelled, playing && !still else { return }
                beam = BeamBalance(beam.step + (beam.step < target ? 1 : -1))
            }
        }
        if !Task.isCancelled { playing = false }
    }
}

private struct BeamPlot: View {
    let beam: BeamBalance
    let studio: StudyStudio
    let direct: Bool
    var body: some View {
        VStack(spacing: 4) {
            GeometryReader { geometry in
                let width = geometry.size.width
                let span = width * 0.76
                let left = (width - span) / 2
                let x = left + span * CGFloat(beam.step) / 20
                ZStack(alignment: .topLeading) {
                    Canvas { context, _ in
                        var path = Path()
                        path.addRoundedRect(in: CGRect(x: left - 13, y: 67, width: span + 26, height: 9),
                                            cornerSize: .init(width: 2, height: 2))
                        context.fill(path, with: .color(studio.ink))
                        for i in [0, 1] {
                            let centre = left + CGFloat(i) * span
                            var triangle = Path()
                            triangle.move(to: CGPoint(x: centre, y: 79))
                            triangle.addLine(to: CGPoint(x: centre - 11, y: 94))
                            triangle.addLine(to: CGPoint(x: centre + 11, y: 94))
                            triangle.closeSubpath()
                            if i == 1 {
                                for delta: CGFloat in [-8, 0, 8] {
                                    triangle.addEllipse(in: CGRect(x: centre + delta - 2.5, y: 97, width: 5, height: 5))
                                }
                            }
                            context.stroke(triangle, with: .color(studio.ink), lineWidth: 1.8)
                            let force = CGFloat(i == 0 ? beam.left : beam.right)
                            let a = centre
                            let base: CGFloat = i == 0 ? 98 : 106
                            var arrow = Path()
                            arrow.move(to: CGPoint(x: a, y: base + 11 + force * 0.32))
                            arrow.addLine(to: CGPoint(x: a, y: base))
                            arrow.addLine(to: CGPoint(x: a - 5, y: base + 6))
                            arrow.move(to: CGPoint(x: a, y: base))
                            arrow.addLine(to: CGPoint(x: a + 5, y: base + 6))
                            context.stroke(arrow, with: .color(studio.ink), style: .init(lineWidth: 2.7, lineCap: .round))
                        }
                    }
                    VStack(spacing: 3) {
                        Text("120 N").font(.system(size: 15, weight: .semibold))
                        Image(systemName: "arrow.down").font(.system(size: 27, weight: .semibold))
                    }.position(x: x, y: 33)
                        // The load, reactions and equation share one exact position.
                        .transaction { $0.animation = nil }
                }
            }.frame(height: 156)
            HStack {
                Text("↑ \(beam.left) N").modifier(StudioDigits(value: beam.left, direct: direct))
                Spacer(minLength: 5)
                Text("↑ \(beam.right) N").modifier(StudioDigits(value: beam.right, direct: direct))
            }.font(.system(.headline, design: studio.design, weight: studio.weight))
            HStack(spacing: 12) {
                StudioMeter(fraction: Double(beam.left) / 120, tint: studio.ink, live: true)
                Text("120 N total").font(.caption).foregroundStyle(studio.secondary)
                    .fixedSize(horizontal: false, vertical: true).layoutPriority(1)
                StudioMeter(fraction: Double(beam.right) / 120, tint: studio.ink, trailing: true, live: true)
            }.padding(.top, 4)
        }.accessibilityElement(children: .ignore)
            .accessibilityLabel("Reactions").accessibilityValue(Text(beam.reactions))
            .accessibilityIdentifier("beam.reactions")
    }
}
