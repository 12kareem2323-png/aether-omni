// Diagnostic executable, compiled separately from the shipping app.
// Measures main-run-loop display opportunities, not compositor presentation.
@testable import AetherBenchSubject
import SwiftUI
import AppKit
import QuartzCore
import ImageIO
import UniformTypeIdentifiers

@main @MainActor
struct FrameProbe {
  static func main() {
    let activity = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep],
                                                         reason: "Measure the temporary Aether notebook")
    defer { ProcessInfo.processInfo.endActivity(activity) }
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let driver = Driver()
    Task { @MainActor in
      try? await Task.sleep(for: .seconds(90))
      driver.finish("notebook setup or display clock timed out")
    }
    Task { @MainActor in
      do { try await driver.start() }
      catch { driver.finish(error.localizedDescription) }
    }
    withExtendedLifetime(driver) { app.run() }
  }
}

@MainActor private final class Driver: NSObject {
  let root = NoteFiles.canonical(FileManager.default.temporaryDirectory).appendingPathComponent("AetherPerf-" + UUID().uuidString)
  let session = NotesSession(modelResources: nil)
  let env = ProcessInfo.processInfo.environment
  let window = NSWindow(contentRect: NSRect(x: 48, y: 72, width: 1180, height: 736),
                        styleMask: [.titled, .resizable], backing: .buffered, defer: false)
  var scroll: NSScrollView?
  var editor: BlockTextView?
  var display: CADisplayLink?
  var timer: Timer?
  var phase = 0
  var interval = 1.0 / 60
  var began = 0.0, last = 0.0
  var processStart: UInt64?
  var timeSamples = [Double]()
  var workSamples = [Double]()
  var clockSamples = [Double]()
  var edits = 0
  var furthest: CGFloat = 0
  let phases = [("idle", 1.8), ("scroll", 5.0), ("resize", 3.5), ("type", 5.5)]
  let letters = Array("For a trolley with balanced forces the velocity stays constant and acceleration is zero.")

  func record(_ data: [String: Any]) {
    var bytes = try! JSONSerialization.data(withJSONObject: data, options: [.sortedKeys])
    bytes.append(10)
    FileHandle.standardOutput.write(bytes)
  }

  func finish(_ error: String? = nil) -> Never {
    display?.invalidate()
    timer?.invalidate()
    try? FileManager.default.removeItem(at: root)
    if let error { record(["error": error]) }
    exit(error == nil ? 0 : 1)
  }

  func start() async throws {
    let vault = root.appendingPathComponent("Physics")
    try FileManager.default.createDirectory(at: vault, withIntermediateDirectories: true)
    guard useDeviceSearchCache(directory: root.appendingPathComponent("Search").path) else { finish("cache") }
    let count = min(20000, max(60, Int(env["AETHER_PROBE_BLOCKS"] ?? "") ?? 360))
    let notes = min(10000, max(1, Int(env["AETHER_PROBE_NOTES"] ?? "") ?? 120))
    var lines = ["# Newton’s laws", "## Key ideas", ""]
    let media = env["AETHER_PROBE_MEDIA"] == "1"
    if media {
      let beside = vault.appendingPathComponent("Lesson.md")
      for number in 1...3 {
        let name = "Diagram-\(number).png"
        try diagram(at: vault.appendingPathComponent(name))
        lines += ["", try VelinBoardLink.create(in: vault, beside: beside), "",
                  "![Diagram \(number)](\(name))", "", "Write down the direction of each force.", ""]
      }
    }
    for i in 1...count {
      let value: String
      switch i % 8 {
      case 0: value = "## Experiment \(i)"
      case 1: value = "- [ ] Label the force diagram for cart \(i)."
      case 2: value = "Calculate **acceleration** using the change in velocity and the time taken."
      case 3: value = "A force of 12 N acts on the cart. Compare it with [[Example 1]] and identify the mass."
      case 4: value = "- [x] Measure distance in metres and repeat each run."
      case 5: value = "Explain the difference between an object at rest and one moving at a constant speed."
      case 6: value = "Use the graph to determine the slope. Record your observations in the table below."
      default: value = "Run \(i) · initial speed 0 m/s · final speed 4 m/s · time 2 s."
      }
      lines.append(value)
      lines.append("")
    }
    let page = try NoteFiles.create(vault, in: vault, name: "Lesson", text: lines.joined(separator: "\n"))
    for n in 1...notes {
      _ = try NoteFiles.create(vault, in: vault, name: "Example \(n)", text: "# Example \(n)\n\nCheck the units of force.")
    }
    session.openVault(vault, remember: false)
    if env["AETHER_PROBE_TRACE"] == "1" { record(["stage": "index"]) }
    while session.isIndexing { try await Task.sleep(for: .milliseconds(25)) }
    if env["AETHER_PROBE_TABS"] == "1" {
      for note in session.catalog.notes.filter({ $0.url != page }).prefix(10) {
        session.openNote(note.url)
      }
    }
    session.openNote(page)
    guard session.note == page, session.indexedNote(page) != nil else { finish("open indexed note") }
    if env["AETHER_PROBE_SAVE"] == "1" {
      try await testSaves(in: page)
      finish()
    }
    session.firstClassNote = session.note
    session.inspectorOpen = env["AETHER_PROBE_INSPECTOR"] == "1"
    if env["AETHER_PROBE_FOCUS"] == "1" { session.toggleWritingFocus() }
    let view = NotesWorkspace(session: session)
      .environment(\.calmNotebook, env["AETHER_PROBE_CALM"] == "1")
      .environment(\.noteTheme, session.vaultStyle.theme)
      .tint(session.vaultStyle.effectiveAccent)
      .frame(minWidth: 620, minHeight: 460)
    #if LEGACY_PROBE
    let finishMode = "legacy"
    let rootView = view
    #else
    let finishMode = env["AETHER_PROBE_GLASS"] ?? "full"
    guard ["full", "top", "solid"].contains(finishMode) else { finish("Choose full, top or solid glass") }
    let rootView = view
      .environment(\.simpleNotebookSurfaces, finishMode != "full")
      .environment(\.keepTopGlass, finishMode != "solid")
    #endif
    window.title = "Aether • temporary performance test"
    window.isReleasedWhenClosed = false
    window.animationBehavior = .none
    if env["AETHER_PROBE_TITLEBAR"] == "1" {
      window.styleMask.formUnion([.fullSizeContentView, .closable, .miniaturizable])
      window.titlebarAppearsTransparent = true
      window.isOpaque = false
      window.backgroundColor = .clear
    }
    if let dark = env["AETHER_PROBE_DARK"] {
      window.appearance = NSAppearance(named: dark == "1" ? .darkAqua : .aqua)
    }
    window.contentView = NSHostingView(rootView: rootView)
    // An optional visible run can come forward without taking key focus.
    // Reports include visibility so a covered window cannot pass unnoticed.
    if env["AETHER_PROBE_FRONT"] == "1" { window.orderFrontRegardless() }
    else { window.orderFront(nil) }
    if env["AETHER_PROBE_TRACE"] == "1" { record(["stage": "open"]) }
    let hz = min(window.screen?.maximumFramesPerSecond ?? 60,
                 max(30, Int(env["AETHER_PROBE_HZ"] ?? "") ?? 60))
    interval = 1 / Double(hz)
    try await Task.sleep(for: .milliseconds(1450))
    guard let content = window.contentView else { finish("no content") }
    if env["AETHER_PROBE_EDIT"] == "1" {
      try await testEdits(in: content)
      finish()
    }
    if let folder = env["AETHER_PROBE_IMAGES"] {
      try await savePreviews(to: URL(fileURLWithPath: folder, isDirectory: true), content: content)
      finish()
    }
    let views = allViews(content)
    let scrolls = views.compactMap { $0 as? NSScrollView }
    scroll = scrolls.max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) }
    editor = views.compactMap { $0 as? BlockTextView }.first
    guard let scroll, (scroll.documentView?.frame.height ?? 0) > 2500, editor != nil else {
      record(["scrolls": scrolls.map { $0.documentView?.frame.height ?? -1 }, "editor": editor != nil])
      finish("editor layout did not initialise")
    }
    let timed = env["AETHER_PROBE_CLOCK"] == "timer"
    record(["blocks": count, "notes": notes, "rows": session.pageSnapshot.rows.count,
            "clock": timed ? "timer" : "displayLink", "effects": finishMode,
            "motionReduced": env["AETHER_PROBE_CALM"] == "1", "media": media,
            "inspector": session.inspectorOpen, "focus": session.writingFocus,
            "requestedHz": hz, "maxHz": window.screen?.maximumFramesPerSecond ?? 0,
            "visible": window.occlusionState.contains(.visible),
            "documentHeight": scroll.documentView!.frame.height, "viewCount": views.count])
    if timed {
      // Repeatable application workload when a display link is suspended.
      // Keep timer and display-link series separate in reports.
      let timer = Timer(timeInterval: interval, target: self, selector: #selector(timerTick), userInfo: nil, repeats: true)
      self.timer = timer
      RunLoop.main.add(timer, forMode: .common)
    } else {
      let link = window.displayLink(target: self, selector: #selector(tick(_:)))
      link.preferredFrameRateRange = CAFrameRateRange(minimum: Float(hz), maximum: Float(hz), preferred: Float(hz))
      display = link
      link.add(to: .main, forMode: .common)
    }
  }

  func allViews(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(allViews) }

  func diagram(at url: URL) throws {
    let ctx = CGContext(data: nil, width: 3200, height: 1800, bitsPerComponent: 8,
                        bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.setFillColor(red: 0.9, green: 0.94, blue: 1, alpha: 1)
    ctx.fill(CGRect(x: 0, y: 0, width: 3200, height: 1800))
    ctx.setFillColor(red: 0.27, green: 0.38, blue: 0.74, alpha: 1)
    ctx.fill(CGRect(x: 900, y: 640, width: 1400, height: 520))
    ctx.fill(CGRect(x: 330, y: 870, width: 2540, height: 60))
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
    guard CGImageDestinationFinalize(dest) else { finish("diagram") }
  }

  func testSaves(in page: URL) async throws {
    let body = session.text
    var durations: [Double] = []
    for i in 1...12 {
      let updated = "# Revision \(i)\n\n" + body + "\n- [ ] Review \(i)\n"
      session.changeText(updated)
      let start = CACurrentMediaTime()
      guard session.save() else { finish("save") }
      durations.append(CACurrentMediaTime() - start)
      guard try Data(contentsOf: page) == Data(updated.utf8) else { finish("stale save") }
      try await Task.sleep(for: .milliseconds(70))
    }
    for _ in 0..<100 where session.title != "Revision 12" {
      try await Task.sleep(for: .milliseconds(25))
    }
    guard session.title == "Revision 12", session.note == page else {
      record(["current": session.title, "sameURL": session.note == page,
              "isIndexed": session.indexedNote(page) != nil,
              "aliasIndexed": session.indexedNote(NoteFiles.canonical(page)) != nil,
              "p95ms": percentile(durations, 0.95)])
      finish("index did not settle")
    }
    record(["bytes": body.utf8.count, "saves": durations.count, "p50ms": percentile(durations, 0.50),
            "p95ms": percentile(durations, 0.95), "worstMs": percentile(durations, 1)])
  }

  func testEdits(in content: NSView) async throws {
    let pause = Duration.milliseconds(240)
    if env["AETHER_PROBE_TRACE"] == "1" { record(["stage": "edit"]) }
    guard let page = session.note, let first = allViews(content).compactMap({ $0 as? BlockTextView }).first,
          first.string.isEmpty else { finish("missing initial empty paragraph") }
    let suffix = session.text.components(separatedBy: "## Key ideas\n\n").last!
    func insert(_ text: String, into field: BlockTextView) {
      field.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }
    func key(_ code: UInt16, _ characters: String, _ modifier: NSEvent.ModifierFlags = []) {
      guard let field = window.firstResponder as? BlockTextView,
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifier,
              timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
              characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
      else { finish("lost editor focus") }
      if !field.performKeyEquivalent(with: event) { field.keyDown(with: event) }
    }
    let words = "Δv 🛒 is 10 plus 5"
    insert(words, into: first)
    try await Task.sleep(for: pause)
    guard first === window.firstResponder, !session.text.contains("= 15"), session.text.contains(words),
          first.suffix == " = 15" else { finish("preview changed text or focus") }
    let priorHeight = first.frame.height
    let manager = session.pageEdits.manager
    record(["beforeTab": manager.undoActionName, "event": manager.groupsByEvent,
            "group": manager.groupingLevel, "windowManager": window.undoManager === manager])
    key(48, "\t")
    try await Task.sleep(for: pause)
    guard first.string == words + " = 15", first.frame.height == priorHeight,
          first.selectedRange().location == first.string.utf16.count else { finish("Tab or caret") }
    record(["beforeUndo": manager.undoActionName, "event": manager.groupsByEvent, "group": manager.groupingLevel])
    key(6, "z", .command)
    try await Task.sleep(for: pause)
    guard session.text.contains(words + "\n") else {
      record(["afterUndo": String(session.text.prefix(94)), "native": first.string,
              "canUndo": session.pageEdits.manager.canUndo, "canRedo": session.pageEdits.manager.canRedo,
              "action": session.pageEdits.manager.redoActionName, "groupLevel": session.pageEdits.manager.groupingLevel])
      finish("undo")
    }
    key(6, "z", [.command, .shift])
    try await Task.sleep(for: pause)
    guard session.text.contains(words + " = 15\n") else { finish("redo") }
    let returns = min(100, max(1, Int(env["AETHER_PROBE_RETURNS"] ?? "") ?? 1))
    var delays = [Double]()
    // Press Return again as soon as the next native paragraph can receive
    // input. Checking for any NSTextView also accepts the old paragraph.
    var steps = [String]()
    for i in 1...returns {
      guard let previous = window.firstResponder as? BlockTextView else { finish("Return before \(i)") }
      let start = ProcessInfo.processInfo.systemUptime
      key(36, "\r")
      while window.firstResponder === previous || !(window.firstResponder is BlockTextView) {
        guard ProcessInfo.processInfo.systemUptime - start < 1 else { finish("Return focus \(i)") }
        try await Task.sleep(for: .milliseconds(4))
      }
      guard let next = window.firstResponder as? BlockTextView, next.string.isEmpty,
            next.selectedRange() == NSRange(location: 0, length: 0) else { finish("Return selection \(i)") }
      delays.append(ProcessInfo.processInfo.systemUptime - start)
      let step = "Next step \(i)"
      steps.append(step)
      insert(step, into: next)
      guard session.text.contains("\n\(step)\n") else { finish("Lost input after Return \(i)") }
    }
    record(["returns": returns, "focusP50ms": percentile(delays, 0.50), "focusP95ms": percentile(delays, 0.95)])
    try await Task.sleep(for: pause)
    key(36, "\r", .command)
    try await Task.sleep(for: pause)
    let updated = session.text
    guard !session.hasActiveParagraph, !session.isDirty, updated.contains(words + " = 15"),
          updated.contains(steps.joined(separator: "\n\n")), updated.hasSuffix(suffix),
          try Data(contentsOf: page) == Data(updated.utf8),
          let other = session.catalog.notes.first(where: { $0.url != page }) else { finish("save or suffix") }
    session.openNote(other.url)
    try await Task.sleep(for: pause)
    session.openNote(page)
    try await Task.sleep(for: pause)
    guard session.text.utf8.elementsEqual(updated.utf8) else { finish("switch and reopen") }
    record(["nativeEdits": "ok", "caret": "UTF-16", "savedBytes": updated.utf8.count])
  }

  // Render just the synthetic notebook. Never capture the desktop or another app.
  func savePreviews(to folder: URL, content: NSView) async throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (width, tools, dark) in [(1180, false, false), (1320, true, true), (860, true, true), (680, false, false)] {
      session.inspectorOpen = tools
      window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
      window.setContentSize(NSSize(width: width, height: 736))
      try await Task.sleep(for: .milliseconds(650))
      content.layoutSubtreeIfNeeded()
      guard let image = content.bitmapImageRepForCachingDisplay(in: content.bounds) else { finish("render") }
      content.cacheDisplay(in: content.bounds, to: image)
      let path = folder.appendingPathComponent("desk-\(width).png")
      guard let data = image.representation(using: .png, properties: [:]) else { finish("encode") }
      try data.write(to: path, options: .atomic)
      record(["width": width, "image": path.lastPathComponent])
    }
  }

  func percentile(_ samples: [Double], _ p: Double) -> Double {
    let sorted = samples.sorted()
    guard !sorted.isEmpty else { return 0 }
    return (sorted[Int(Double(sorted.count - 1) * p)] * 100000).rounded() / 100
  }

  func report() {
    let elapsed = timeSamples.reduce(0,+)
    let slow = timeSamples.filter { $0 > interval * 1.5 }.count
    // Includes the driver and all threads of this process. The WindowServer
    // and GPU are separate. Like Activity Monitor, one busy core is 100%.
    let cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
    let cpuSeconds = Double(cpu - (processStart ?? cpu)) / 1_000_000_000
    record(["phase":phases[phase].0, "callbacks":timeSamples.count,
            "processCPUPercent": (cpuSeconds * 1000 / max(elapsed, 0.001)).rounded() / 10,
            "callbacksPerSecond": (Double(timeSamples.count) / max(0.001,elapsed) * 10).rounded() / 10,
            "p50ms":percentile(timeSamples,0.50), "p95ms":percentile(timeSamples,0.95),
            "p99ms":percentile(timeSamples,0.99), "worstMs":percentile(timeSamples,1),
            "slow":slow, "gapsOver50ms":timeSamples.filter { $0 > 0.050 }.count,
            "workP95ms":percentile(workSamples,0.95), "displayP95ms":percentile(clockSamples,0.95),
            "edits":edits, "furthestY":Int(furthest), "visible":window.occlusionState.contains(.visible)])
  }

  @objc func tick(_ sender: CADisplayLink) {
    step(displayPeriod: sender.targetTimestamp - sender.timestamp)
  }

  @objc func timerTick() { step(displayPeriod: 0) }

  func step(displayPeriod: Double) {
    let now = CACurrentMediaTime()
    if began == 0 { began = now; last = now }
    if now < began { return }
    if processStart == nil { processStart = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) }
    guard let scroll else { finish("scroll view was detached") }
    let (name, duration) = phases[phase]
    let t = now - began
    if last > 0 && now > last {
      if env["AETHER_PROBE_TRACE"] == "1", now - last > 0.05 {
        record(["delayMs": (now - last) * 1000, "stage": name, "editCount": edits,
                "previousWorkMs": (workSamples.last ?? 0) * 1000])
      }
      timeSamples.append(now - last)
    }
    last = now
    if displayPeriod > 0 { clockSamples.append(displayPeriod) }
    if t >= duration {
      report()
      if name == "scroll" {
        guard furthest > 1000 else { finish("did not scroll") }
        scroll.contentView.scroll(to: .zero)
        scroll.reflectScrolledClipView(scroll.contentView)
      } else if name == "resize" {
        window.setContentSize(NSSize(width: 1180, height: 736))
      } else if name == "type" {
        guard session.text.contains(String(letters.prefix(edits))), edits > 32, session.save() else {
          finish("keystrokes missing")
        }
        timer?.invalidate()
        display?.invalidate()
        Task { @MainActor in await checkNavigation() }
        return
      }
      phase += 1
      processStart = nil
      began = now + 0.85
      last = 0
      timeSamples = []; clockSamples = []; workSamples = []
      return
    }
    if name == "scroll" {
      let y = min(3200, 1450 * min(t,duration-t))
      scroll.contentView.scroll(to: NSPoint(x: 0, y: y))
      scroll.reflectScrolledClipView(scroll.contentView)
      furthest = max(furthest, scroll.contentView.bounds.minY)
    } else if name == "resize" {
      let wave = (1 - cos(2 * Double.pi * t / 1.75)) * 0.5
      window.setContentSize(NSSize(width: 1180 - (wave * 320).rounded(),height: 736 - (wave * 104).rounded()))
    } else if name == "type", edits < letters.count, t >= Double(edits) * 0.075 {
      guard let editor = window.contentView.flatMap({ allViews($0).compactMap { $0 as? BlockTextView }.first }) else {
        finish("live paragraph missing after scroll")
      }
      editor.insertText(String(letters[edits]), replacementRange: NSRange(location: NSNotFound, length: 0))
      edits += 1
    }
    workSamples.append(CACurrentMediaTime() - now)
  }

  // Look up a distant paragraph after all its UTF-16 offsets have changed.
  // A successful edit is not sufficient if search can no longer reveal it.
  func checkNavigation() async {
    try? await Task.sleep(for: .milliseconds(360))
    let page = session.pageSnapshot
    guard let note = session.note, let scroll, page.rows.count > 30 else { finish("navigation setup") }
    let target = page.rows[page.rows.count * 3 / 4]
    let expected = String(letters.prefix(edits))
    guard let saved = try? String(contentsOf: note, encoding: .utf8), saved.contains(expected) else {
      finish("edited paragraph not saved to disk")
    }
    session.searchReveal = .init(note: note, offset: target.id)
    for _ in 0..<60 {
      try? await Task.sleep(for: .milliseconds(50))
      if let range = session.activeViewport?.visible, range.contains(target.id) {
        record(["navigation": "ok", "saved": true, "offset": target.id, "y": scroll.contentView.bounds.minY])
        finish()
      }
    }
    record(["target": target.id, "range": String(describing: session.activeViewport?.visible),
            "y": scroll.contentView.bounds.minY])
    finish("search did not reveal the target")
  }
}
