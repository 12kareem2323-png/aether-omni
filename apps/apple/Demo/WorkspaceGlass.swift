import SwiftUI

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
    view.material = frosted ? .sidebar : .underWindowBackground
  }
}

struct WorkspaceBackdrop: View {
  var frosted = false
  @AppStorage("AetherNotes.windowReflections") private var reflections = true
  @Environment(\.notebookReduceMotion) private var reduceMotion
  @Environment(\.noteTheme) private var theme
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    Group {
      if reduceTransparency || contrast == .increased {
        Color(nsColor: .windowBackgroundColor)
      } else {
        DesktopMaterial(frosted: frosted)
      }
    }.overlay {
      if contrast != .increased {
        let look = StudioLook(preset: theme)
        let tone = theme?.paper ?? NotebookPalette.chrome
        ZStack {
          tone.opacity(frosted ? 0.53 : 0.66)
          LinearGradient(colors: [look.accent.opacity(frosted ? 0.12 : 0.15), .clear, look.contrasting.opacity(0.085)],
                         startPoint: .topLeading, endPoint: .bottomTrailing)
          RadialGradient(colors: [look.contrasting.opacity(frosted ? 0.05 : 0.12), .clear],
                         center: .topTrailing, startRadius: 4, endRadius: 430)
        }
      }
    }.overlay {
      if frosted && reflections && !reduceMotion && !reduceTransparency && contrast != .increased {
        WindowReflection(tint: theme?.accent ?? NotebookPalette.accent)
      }
    }
      .accessibilityHidden(true).allowsHitTesting(false)
  }
}

extension View {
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

private struct WorkspaceGlassSurface: ViewModifier {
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
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification] {
          NotificationCenter.default.addObserver(self, selector: #selector(reposition), name: name, object: newWindow)
        }
      }
    }
    override func layout() { super.layout(); reposition() }
    @objc func reposition() {
      guard let window, let screen = window.screen?.visibleFrame, screen.width > 0, screen.height > 0 else { return }
      let x = (window.frame.midX - screen.minX) / screen.width
      let y = (window.frame.midY - screen.minY) / screen.height
      CATransaction.begin(); CATransaction.setDisableActions(true)
      light.frame = bounds
      light.startPoint = CGPoint(x: 0.10 + x * 0.65, y: 0.36 + y * 0.54)
      light.endPoint = CGPoint(x: light.startPoint.x + 0.85, y: light.startPoint.y + 0.65)
      CATransaction.commit()
    }
  }
  func makeNSView(context: Context) -> Surface { Surface(frame: .zero) }
  func updateNSView(_ view: Surface, context: Context) {
    let color = NSColor(tint).usingColorSpace(.sRGB) ?? .systemPurple
    view.light.colors = [color.withAlphaComponent(0.15).cgColor, color.withAlphaComponent(0).cgColor]
    view.reposition()
  }
}
