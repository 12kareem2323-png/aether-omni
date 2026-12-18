import Combine
import SwiftUI

/// The system accessibility settings take priority over either user switch.
/// The middle setting keeps a small live material under the window controls.
enum NotebookGlass: Equatable {
  case full, topOnly, solid, accessible

  static func resolve(lighter: Bool, keepTop: Bool, reducedTransparency: Bool,
                      increasedContrast: Bool) -> Self {
    if reducedTransparency || increasedContrast { return .accessible }
    if !lighter { return .full }
    return keepTop ? .topOnly : .solid
  }

  var hasTopGlass: Bool { self == .full || self == .topOnly }

  func limitingArea(_ limit: Bool) -> Self {
    self == .full && limit ? .topOnly : self
  }
}

/// Only the background changes. The document, text selection, toolbar
/// controls and saved appearance settings stay in place across power changes.
struct AdaptiveWindowGlass: View {
  @AppStorage("AetherNotes.adaptiveGlass") private var adaptive = true
  @State private var constrained = Self.needsLighterSurface

  static func shouldLimit(lowPower: Bool, thermal: ProcessInfo.ThermalState) -> Bool {
    lowPower || thermal == .serious || thermal == .critical
  }

  private static var needsLighterSurface: Bool {
    let info = ProcessInfo.processInfo
    return shouldLimit(lowPower: info.isLowPowerModeEnabled, thermal: info.thermalState)
  }

  var body: some View {
    WindowGlass(limitArea: adaptive && constrained)
      .onReceive(NotificationCenter.default.publisher(for: .NSProcessInfoPowerStateDidChange)
        .merge(with: NotificationCenter.default.publisher(for: ProcessInfo.thermalStateDidChangeNotification))
        .receive(on: RunLoop.main)) { _ in
          constrained = Self.needsLighterSurface
        }
      .onAppear { constrained = Self.needsLighterSurface }
  }
}

/// AppKit samples the windows behind the workspace as the user moves it.
private struct DesktopMaterial: NSViewRepresentable {
  let frosted: Bool
  func makeNSView(context: Context) -> NSVisualEffectView {
    let view = NSVisualEffectView()
    view.blendingMode = .behindWindow
    view.state = .followsWindowActiveState
    return view
  }
  func updateNSView(_ view: NSVisualEffectView, context: Context) {
    let material: NSVisualEffectView.Material = frosted ? .sidebar : .underWindowBackground
    if view.material != material { view.material = material }
  }
}

/// One backing view spans the split view. Separate behind-window blurs on
/// the three panes overlap when SwiftUI extends the detail under the sidebar.
struct WindowGlass: View {
  static let strip: CGFloat = 148
  var limitArea = false
  @Environment(\.notebookGlass) private var preferredGlass
  @Environment(\.notebookReduceMotion) private var reduceMotion
  @Environment(\.noteTheme) private var theme
  @Environment(\.colorScheme) private var scheme
  @AppStorage("AetherNotes.windowReflections") private var reflections = true

  var body: some View {
    let look = StudioLook(preset: theme)
    let glass = preferredGlass.limitingArea(limitArea)
    let base = Color(nsColor: .windowBackgroundColor)
    ZStack(alignment: .top) {
      switch glass {
      case .full:
        DesktopMaterial(frosted: true)
      case .topOnly:
        VStack(spacing: 0) {
          DesktopMaterial(frosted: true)
            .frame(height: Self.strip)
            .overlay {
              // Fade into the same solid as the rest of the window without
              // blurring the area below or leaving an edge across a list.
              LinearGradient(stops: [.init(color: base.opacity(0), location: 0.3),
                                     .init(color: base, location: 0.99)],
                             startPoint: .top, endPoint: .bottom)
            }
          base
        }
      case .solid, .accessible:
        base
      }
      if glass.hasTopGlass {
        LinearGradient(colors: [look.accent.opacity(scheme == .dark ? 0.26 : 0.18),
                                look.contrasting.opacity(0.09), .clear],
                       startPoint: .top, endPoint: .bottom)
          .frame(height: Self.strip)
          .overlay {
            if reflections && !reduceMotion { WindowReflection(tint: look.contrasting) }
          }
      }
    }
    .accessibilityHidden(true).allowsHitTesting(false)
  }
}

struct WorkspaceBackdrop: View {
  var frosted = false
  var windowPane = false
  @Environment(\.notebookGlass) private var glass
  @Environment(\.noteTheme) private var theme

  var body: some View {
    let look = StudioLook(preset: theme)
    ZStack {
      if !windowPane {
        if glass == .full { DesktopMaterial(frosted: frosted) }
        else { Color(nsColor: .windowBackgroundColor) }
      }
      if glass != .accessible {
        let tone = theme?.paper ?? NotebookPalette.chrome
        tone.opacity(frosted ? 0.48 : 0.58)
        LinearGradient(colors: [look.accent.opacity(frosted ? 0.10 : 0.13), .clear, look.contrasting.opacity(0.085)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
        if glass == .full && !frosted {
          RadialGradient(colors: [look.contrasting.opacity(0.12), .clear],
                         center: .topTrailing, startRadius: 4, endRadius: 430)
        }
      } else {
        Color(nsColor: .windowBackgroundColor)
      }
    }
    .accessibilityHidden(true).allowsHitTesting(false)
  }
}

extension View {
  func notebookBar(radius: CGFloat) -> some View {
    modifier(NotebookBar(radius: radius))
  }

  func workspaceGlass(radius: CGFloat, tint: Color? = nil, interactive: Bool = false) -> some View {
    modifier(WorkspaceGlassSurface(radius: radius, tint: tint, interactive: interactive))
  }

  @ViewBuilder func groupWorkspaceGlass() -> some View {
    if #available(macOS 26.0, *) {
      GlassEffectContainer(spacing: 4) { self }
    } else {
      self
    }
  }
}

/// Keep the controls as one surface. The colour, rim and moving highlight
/// are decorative. They must never take a click or change the editor inset.
private struct NotebookBar: ViewModifier {
  let radius: CGFloat
  @Environment(\.notebookGlass) private var glass
  @Environment(\.noteTheme) private var theme
  @Environment(\.colorScheme) private var scheme

  @ViewBuilder func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    let look = StudioLook(preset: theme)
    if glass == .accessible {
      content.background(Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay { shape.strokeBorder(.primary.opacity(0.48)).allowsHitTesting(false) }
    } else {
      let dark = scheme == .dark
      content.background {
        // Changing the material updates just the background, leaving an
        // active text field and its native first responder mounted.
        ZStack {
          if glass.hasTopGlass {
            if #available(macOS 26.0, *) {
              Color.clear.glassEffect(.regular, in: shape)
            } else {
              shape.fill(.regularMaterial)
            }
          } else {
            shape.fill(Color(nsColor: .controlBackgroundColor))
          }
          shape.fill(LinearGradient(colors: [
            look.accent.opacity(dark ? 0.16 : 0.09), .white.opacity(dark ? 0.035 : 0.14),
            look.contrasting.opacity(dark ? 0.12 : 0.065)
          ], startPoint: .topLeading, endPoint: .bottomTrailing))
          shape.strokeBorder(LinearGradient(colors: [
            .white.opacity(dark ? 0.43 : 0.88), look.accent.opacity(0.13),
            look.contrasting.opacity(dark ? 0.32 : 0.19)
          ], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
        }
        .allowsHitTesting(false).accessibilityHidden(true)
      }
    }
  }
}

private struct WorkspaceGlassSurface: ViewModifier {
  @Environment(\.simpleNotebookSurfaces) private var simple
  let radius: CGFloat
  let tint: Color?
  let interactive: Bool
  @Environment(\.notebookReduceMotion) private var reduced
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorSchemeContrast) private var contrast

  @ViewBuilder func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    if reduceTransparency || contrast == .increased {
      content.background(Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay { shape.strokeBorder(Color.primary.opacity(0.38)).allowsHitTesting(false) }
    } else if simple {
      content.background(Color.primary.opacity(0.05), in: shape)
        .background(tint?.opacity(0.16) ?? .clear, in: shape)
        .overlay { shape.strokeBorder(.primary.opacity(0.09)).allowsHitTesting(false) }
    } else if #available(macOS 26.0, *) {
      let glass = Glass.regular.tint(tint)
      content.glassEffect(glass.interactive(interactive && !reduced), in: shape)
    } else {
      content.background(tint ?? .clear, in: shape)
        .background(.regularMaterial, in: shape)
        .overlay { shape.strokeBorder(.separator).allowsHitTesting(false) }
    }
  }
}

/// Reposition one translucent highlight when AppKit moves the window between
/// screens. There is no display link or idle animation.
private struct WindowReflection: NSViewRepresentable {
  let tint: Color
  final class Surface: NSView {
    let light = CAGradientLayer()
    var tint: NSColor?
    override init(frame: NSRect) {
      super.init(frame: frame)
      wantsLayer = true
      light.type = .radial
      layer?.addSublayer(light)
    }
    required init?(coder: NSCoder) { nil }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
      if let window { NotificationCenter.default.removeObserver(self, name: nil, object: window) }
      super.viewWillMove(toWindow: newWindow)
      if let newWindow {
        // Layout updates the layer on resize. A second notification would
        // run this calculation twice per frame during a live resize.
        for name in [NSWindow.didMoveNotification, NSWindow.didChangeScreenNotification] {
          NotificationCenter.default.addObserver(self, selector: #selector(reposition), name: name, object: newWindow)
        }
      }
    }
    override func layout() { super.layout(); reposition() }
    @objc func reposition() {
      guard let window, let screen = window.screen?.visibleFrame, screen.width > 0, screen.height > 0 else { return }
      let x = min(1, max(0, (window.frame.midX - screen.minX) / screen.width))
      let y = min(1, max(0, (window.frame.midY - screen.minY) / screen.height))
      let start = CGPoint(x: 0.14 + x * 0.72, y: 0.72 + y * 0.24)
      guard light.frame != bounds || light.startPoint != start else { return }
      CATransaction.begin(); CATransaction.setDisableActions(true)
      light.frame = bounds
      light.startPoint = start
      light.endPoint = CGPoint(x: light.startPoint.x + 0.34, y: light.startPoint.y + 0.65)
      CATransaction.commit()
    }
  }
  func makeNSView(context: Context) -> Surface { Surface(frame: .zero) }
  func updateNSView(_ view: Surface, context: Context) {
    let color = NSColor(tint).usingColorSpace(.sRGB) ?? .systemPurple
    guard view.tint != color else { return }
    view.tint = color
    view.light.colors = [color.withAlphaComponent(0.15).cgColor, color.withAlphaComponent(0).cgColor]
    view.reposition()
  }
}
