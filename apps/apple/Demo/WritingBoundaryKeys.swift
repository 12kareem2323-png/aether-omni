import AppKit
import SwiftUI

/// NSTextField's field editor handles arrow/delete commands before a SwiftUI key
/// handler sees them. Consume only a plain key at an actual editing boundary.
struct WritingBoundaryKeys: NSViewRepresentable {
  let visibleText: String
  let handle: (UInt16) -> Bool

  final class Coordinator {
    var token: Any?
    var current: WritingBoundaryKeys
    init(_ current: WritingBoundaryKeys) { self.current = current }
  }
  func makeCoordinator() -> Coordinator { Coordinator(self) }
  func makeNSView(context: Context) -> NSView {
    let host = NSView()
    let coordinator = context.coordinator
    coordinator.token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak host, weak coordinator] event in
      guard let host, let window = host.window, window.isKeyWindow, event.window === window,
            let action = coordinator?.current, [48, 51, 123, 124].contains(event.keyCode),
            event.modifierFlags.intersection([.shift, .command, .control, .option]).isEmpty,
            let field = window.firstResponder as? NSTextView, !field.hasMarkedText(),
            field.string == action.visibleText,
            host.convert(host.bounds, to: nil).intersects(field.convert(field.visibleRect, to: nil))
      else { return event }
      let range = field.selectedRange()
      guard range.length == 0, range.location != NSNotFound,
            range.location == ((event.keyCode == 124 || event.keyCode == 48) ? field.string.utf16.count : 0) else { return event }
      return action.handle(event.keyCode) ? nil : event
    }
    return host
  }
  func updateNSView(_ nsView: NSView, context: Context) { context.coordinator.current = self }
  static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
    if let token = coordinator.token { NSEvent.removeMonitor(token); coordinator.token = nil }
  }
}
