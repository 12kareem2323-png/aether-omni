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
    }.overlay { if let theme, contrast != .increased { theme.accent.opacity(frosted ? 0.09 : 0.13) } }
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
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorSchemeContrast) private var contrast

  @ViewBuilder func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    if reduceTransparency || contrast == .increased {
      content.background(Color(nsColor: .controlBackgroundColor), in: shape)
        .overlay { shape.strokeBorder(Color.primary.opacity(0.38)).allowsHitTesting(false) }
    } else if #available(macOS 26.0, *) {
      let glass = Glass.regular.tint(tint)
      content.glassEffect(glass.interactive(interactive), in: shape)
    } else {
      content.background(tint ?? .clear, in: shape)
        .background(.regularMaterial, in: shape)
        .overlay { shape.strokeBorder(.separator).allowsHitTesting(false) }
    }
  }
}
