import SwiftUI

extension EnvironmentValues {
    @Entry var studioMotionEnabled: Bool = true
}

/// Read once at the component that moves. No page-wide animation transaction
/// runs while a text view is composing or a Pencil stroke is being sampled.
@propertyWrapper struct StudioQuiet: DynamicProperty {
    @Environment(\.accessibilityReduceMotion) private var system
    @Environment(\.studioMotionEnabled) private var enabled
    #if os(macOS)
    @Environment(\.calmNotebook) private var calm
    var wrappedValue: Bool { system || calm || !enabled }
    #else
    var wrappedValue: Bool { system || !enabled }
    #endif
}

/// The label and accessible value belong to the button. This drawing is silent.
/// A pulse is emitted only for a newly checked task, never on cell reuse.
struct StudioCheckmark: View {
    let checked: Bool
    @StudioQuiet private var still
    @State private var pulse = 0
    var body: some View {
        ZStack {
            if !still {
                Circle().stroke(Color.accentColor, lineWidth: 1.4)
                    .keyframeAnimator(initialValue: Ring(), trigger: pulse) { ring, frame in
                        ring.scaleEffect(frame.scale).opacity(frame.alpha)
                    } keyframes: { _ in
                        KeyframeTrack(\.scale) {
                            MoveKeyframe(0.86)
                            CubicKeyframe(1.5, duration: StudioTiming.confirm)
                        }
                        KeyframeTrack(\.alpha) {
                            MoveKeyframe(0.56)
                            LinearKeyframe(0, duration: StudioTiming.confirm)
                        }
                    }
            }
            Image(systemName: checked ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(checked ? Color.accentColor : Color.secondary)
                .contentTransition(still ? .identity : .symbolEffect(.replace))
                .animation(still ? nil : StudioTiming.spring, value: checked)
        }
        .frame(width: 23, height: 23)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
        .onChange(of: checked) { if checked && !still { pulse &+= 1 } }
    }
    private struct Ring {
        var scale: CGFloat = 1
        var alpha: Double = 0
    }
}

/// Preserve the editor's size, selection and VoiceOver value while the icon
/// responds to the store. Never animate a successful save on first appearance.
struct StudioSaveLabel: View {
    let pending: Bool
    @StudioQuiet private var still
    @State private var waiting = false
    @State private var receipt = 0

    var body: some View {
        Label {
            Text(pending ? "Saving" : "Saved")
        } icon: {
            Image(systemName: pending ? "clock" : "checkmark.circle")
                .symbolEffect(.bounce, value: receipt)
                .symbolEffectsRemoved(still)
        }
        .foregroundStyle(.secondary)
        .onChange(of: pending) { _, now in waiting = !now && !still }
        .onChange(of: still) { if still { waiting = false } }
        .task(id: waiting) {
            guard waiting else { return }
            do {
                try await Task.sleep(for: .seconds(StudioTiming.settle + StudioTiming.count))
                if !pending && !still && !Task.isCancelled { receipt &+= 1 }
                waiting = false
            } catch { /* Superseded or the note was closed. */ }
        }
    }
}

/// Only the glyph scales. Its hit area remains a full 44 points wide.
struct StudioTouch: ViewModifier {
    let pressed: Bool
    var calm = false
    @StudioQuiet private var still
    func body(content: Content) -> some View {
        let animated = !calm && !still
        content
            .scaleEffect(animated && pressed ? StudioTiming.pressScale : 1)
            .opacity(pressed ? 0.72 : 1)
            .animation(!animated ? nil : (pressed ? StudioTiming.out(StudioTiming.press) : StudioTiming.spring),
                       value: pressed)
    }
}

/// Six short rays on a deliberate star. No per-row timer or canvas work
/// while browsing. The effect cannot cover the preview button's hit area.
struct StudioSpark: View {
    let selected: Bool
    @StudioQuiet private var still
    @State private var spark = false

    var body: some View {
        ZStack {
            Color.clear
            if spark && !still {
                Rays()
                .task {
                    do {
                        try await Task.sleep(for: .seconds(StudioTiming.confirm))
                        spark = false
                    } catch { }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .onChange(of: selected) { spark = selected && !still }
        .onChange(of: still) { if still { spark = false } }
        .onDisappear { spark = false }
    }

    private struct Rays: View {
        @State private var out = false
        var body: some View {
            ZStack {
                ForEach(0..<6) { index in
                    Capsule().fill(Color.primary.opacity(0.62))
                        .frame(width: 1.5, height: 4)
                        .offset(y: -17)
                        .rotationEffect(.degrees(Double(index) * 60))
                }
            }
            .scaleEffect(out ? 1.14 : 0.62).opacity(out ? 0 : 1)
            .onAppear {
                withAnimation(StudioTiming.out(StudioTiming.confirm)) { out = true }
            }
        }
    }
}

/// A fraction of a fixed track, clipped after scaling. A mirrored origin
/// makes the right beam reaction grow from its own support. UI motion is
/// optional and never drives the underlying measurement.
struct StudioMeter: View {
    let fraction: Double
    let tint: Color
    var trailing = false
    var live = false
    @StudioQuiet private var still

    var body: some View {
        ZStack {
            Rectangle().fill(tint.opacity(0.16))
            Rectangle().fill(tint)
                .scaleEffect(x: min(1, max(0, CGFloat(fraction))), y: 1,
                             anchor: trailing ? .trailing : .leading)
                .animation(still || live ? nil : StudioTiming.out(StudioTiming.settle), value: fraction)
        }
        .frame(maxWidth: .infinity).frame(height: 6)
        .clipShape(Capsule()).accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct StudioDigits: ViewModifier {
    let value: Int
    var direct = false
    @StudioQuiet private var still
    func body(content: Content) -> some View {
        content.monospacedDigit()
            .contentTransition(still || direct ? .identity : .numericText(value: Double(value)))
            .animation(still || direct ? nil : StudioTiming.out(StudioTiming.count), value: value)
    }
}
