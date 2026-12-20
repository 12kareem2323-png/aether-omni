import AppKit
import SwiftUI

private enum CalmNotebookKey: EnvironmentKey { static let defaultValue = false }
private enum SimpleSurfacesKey: EnvironmentKey { static let defaultValue = false }
private enum KeepTopGlassKey: EnvironmentKey { static let defaultValue = true }
private enum ColourfulToolsKey: EnvironmentKey { static let defaultValue: Bool? = nil }

extension EnvironmentValues {
  var keepTopGlass: Bool {
    get { self[KeepTopGlassKey.self] }
    set { self[KeepTopGlassKey.self] = newValue }
  }
  var notebookGlass: NotebookGlass {
    NotebookGlass.resolve(lighter: simpleNotebookSurfaces, keepTop: keepTopGlass,
                          reducedTransparency: accessibilityReduceTransparency,
                          increasedContrast: colorSchemeContrast == .increased)
  }
  var simpleNotebookSurfaces: Bool {
    get { self[SimpleSurfacesKey.self] }
    set { self[SimpleSurfacesKey.self] = newValue }
  }
  var calmNotebook: Bool {
    get { self[CalmNotebookKey.self] }
    set { self[CalmNotebookKey.self] = newValue }
  }
  var colourfulTools: Bool? {
    get { self[ColourfulToolsKey.self] }
    set { self[ColourfulToolsKey.self] = newValue }
  }

  // macOS always wins. A student can also quiet the notebook independently.
  var notebookReduceMotion: Bool { accessibilityReduceMotion || calmNotebook }
}

/// Leave title bar, window state restoration, Cmd-W and the red button to
/// AppKit. No delegate replacement, window snapshots or polling.
struct NotebookWindow: NSViewRepresentable {
  let delegate: NotesAppDelegate
  let reduced: Bool

  final class Probe: NSView {
    weak var owner: NotesAppDelegate?
    var reduced = false
    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      guard let window else { return }
      owner?.window = window
      window.animationBehavior = reduced ? .none : .documentWindow
      // SwiftUI still owns the title, traffic lights, resizing and toolbars.
      // Let the same window material continue beneath the title bar.
      window.titlebarAppearsTransparent = true
      window.isMovableByWindowBackground = false
      window.alphaValue = 1
    }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
  }

  func makeNSView(context: Context) -> Probe {
    let control = Probe()
    control.owner = delegate
    control.reduced = reduced
    return control
  }

  func updateNSView(_ view: Probe, context: Context) {
    guard view.reduced != reduced else { return }
    view.reduced = reduced
    view.window?.animationBehavior = reduced ? .none : .documentWindow
  }
}

struct NotebookEntrance: ViewModifier {
  let delegate: NotesAppDelegate
  @Environment(\.notebookReduceMotion) private var reduced
  @Environment(\.simpleNotebookSurfaces) private var simple
  @State private var visible = false
  func body(content: Content) -> some View {
    content.background(NotebookWindow(delegate: delegate, reduced: reduced))
      .opacity(visible || reduced || simple ? 1 : 0.91)
      .onAppear {
        guard !visible else { return }
        withAnimation(reduced || simple ? nil : .easeOut(duration: 0.16)) { visible = true }
      }
  }
}

extension NotesAppDelegate {
  /// Called only after saving successfully and checkpointing open recordings.
  /// Avoid frame changes because macOS remembers a window's final resting size.
  func closeAfterSaving(_ sender: NSApplication) {
    guard let window, window.isVisible, !window.isMiniaturized,
          !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
          !UserDefaults.standard.bool(forKey: "AetherNotes.reduceMotion"),
          !UserDefaults.standard.bool(forKey: "AetherNotes.simpleSurfaces"),
          !window.styleMask.contains(.fullScreen) else {
      sender.reply(toApplicationShouldTerminate: true)
      return
    }
    NSAnimationContext.runAnimationGroup { context in
      context.duration = 0.13
      context.timingFunction = .init(name: .easeIn)
      window.animator().alphaValue = 0
    } completionHandler: {
      Task { @MainActor in sender.reply(toApplicationShouldTerminate: true) }
    }
  }
}

/// A short elastic response for checking an item, a quieter one for clearing it.
struct TaskTick: ViewModifier {
  let checked: Bool
  @Environment(\.notebookReduceMotion) private var reduced

  func body(content: Content) -> some View {
    let peak: CGFloat = checked ? 1.20 : 0.86
    content
      .keyframeAnimator(initialValue: CGFloat(1), trigger: reduced ? false : checked) { glyph, scale in
        glyph.scaleEffect(scale)
      } keyframes: { _ in
        CubicKeyframe(peak, duration: 0.09)
        SpringKeyframe(1, duration: 0.19, spring: .snappy)
      }
  }
}
