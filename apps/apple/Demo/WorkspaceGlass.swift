import SwiftUI

/// The colour behind the glass comes from the workspace, independent of note contents.
struct WorkspaceBackdrop: View {
  var frosted = false
  @Environment(\.colorScheme) private var scheme
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorSchemeContrast) private var contrast

  var body: some View {
    ZStack {
      Color(nsColor: .windowBackgroundColor)
      if !reduceTransparency && contrast == .standard {
        LinearGradient(
          colors: [
            Color.indigo.opacity(scheme == .dark ? 0.30 : 0.22),
            Color.blue.opacity(0.09),
            Color.teal.opacity(scheme == .dark ? 0.20 : 0.14),
          ],
          startPoint: .topLeading, endPoint: .bottomTrailing)
        RadialGradient(
          colors: [.purple.opacity(scheme == .dark ? 0.20 : 0.12), .clear],
          center: .topTrailing, startRadius: 0, endRadius: 430)
      }
      if frosted { Color.clear.workspaceGlass(radius: 0) }
    }
    .accessibilityHidden(true)
    .allowsHitTesting(false)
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
