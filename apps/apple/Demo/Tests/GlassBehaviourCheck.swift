import AppKit
import SwiftUI

@main struct GlassBehaviourCheck {
  @MainActor static func main() throws {
    _ = NSApplication.shared
    for lighter in [false, true] {
      for keep in [false, true] {
        for reduced in [false, true] {
          for contrast in [false, true] {
            let mode = NotebookGlass.resolve(lighter: lighter, keepTop: keep,
                                              reducedTransparency: reduced, increasedContrast: contrast)
            precondition(mode.limitingArea(false) == mode)
            precondition(mode.limitingArea(true) == (mode == .full ? .topOnly : mode))
            if reduced || contrast {
              precondition(mode == .accessible && !mode.hasTopGlass)
            } else {
              precondition(mode == (lighter ? (keep ? .topOnly : .solid) : .full))
              precondition(mode.hasTopGlass == (!lighter || keep))
            }
          }
        }
      }
    }

    for heat: ProcessInfo.ThermalState in [.nominal, .fair, .serious, .critical] {
      precondition(AdaptiveWindowGlass.shouldLimit(lowPower: true, thermal: heat))
      precondition(AdaptiveWindowGlass.shouldLimit(lowPower: false, thermal: heat) ==
                    (heat == .serious || heat == .critical))
    }

    // Use a real hosting view to catch a material accidentally expanding to
    // the whole window, even if the preference resolution is correct.
    func materials(_ view: NSView) -> [NSVisualEffectView] {
      if let effect = view as? NSVisualEffectView, effect.blendingMode == .behindWindow { return [effect] }
      return view.subviews.flatMap { materials($0) }
    }
    for size in [CGSize(width: 680, height: 500), CGSize(width: 1440, height: 960)] {
      for (mode, limited) in [(NotebookGlass.full, false), (.topOnly, false), (.solid, false),
                              (.full, true), (.topOnly, true), (.solid, true)] {
        let content = WindowGlass(limitArea: limited)
          .environment(\.simpleNotebookSurfaces, mode != .full)
          .environment(\.keepTopGlass, mode != .solid)
          .environment(\.calmNotebook, true)
          .frame(width: size.width, height: size.height)
        let host = NSHostingView(rootView: content)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        let views = materials(host)
        let workspace = NSWorkspace.shared
        if workspace.accessibilityDisplayShouldReduceTransparency || workspace.accessibilityDisplayShouldIncreaseContrast {
          precondition(views.isEmpty)
        } else if mode == .solid {
          precondition(views.isEmpty)
        } else {
          precondition(views.count == 1, "The window should have just one desktop blur")
          let height = mode == .full && !limited ? size.height : WindowGlass.strip
          precondition(views[0].bounds.size == CGSize(width: size.width, height: height))
        }
      }
    }
    print("Glass passed for 16 preference combinations, 8 power and thermal states and 12 real layouts.")
  }
}
