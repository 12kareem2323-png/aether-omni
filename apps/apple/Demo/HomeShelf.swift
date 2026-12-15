import SwiftUI

/// Class notes have ordinary Markdown sections. Creating one never opens the microphone.
struct QuickClassPage {
  let filename: String
  let markdown: String

  init(subject: String, date: Date = .now) {
    let label = subject.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    let short = date.formatted(.dateTime.day().month(.abbreviated))
    let title = label.isEmpty ? "Class · \(short)" : String(label.prefix(96))
    let clean = title.components(separatedBy: .init(charactersIn: "/\\:*?\"<>|").union(.controlCharacters))
      .joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines.union(.init(charactersIn: ".")))
    let stem = clean.isEmpty ? "Class" : clean
    var bounded = ""
    for character in stem {
      guard bounded.utf8.count + character.utf8.count <= 140 else { break }
      bounded.append(character)
    }
    let day = date.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
    filename = "\(day) \(bounded.isEmpty ? "Class" : bounded)"
    markdown = """
      # \(title)

      \(date.formatted(date: .long, time: .shortened))

      ## Key ideas


      ## Questions


      ## Next actions

      - [ ] Review these notes

      """
  }
}

struct ChecklistProgress: Sendable {
  var done = 0
  var total = 0
  /// A bounded excerpt for checklist-only cards. Never hold a Substring
  /// into the original file or open the file on a scrolling frame.
  var nextTask: String?
  var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }

  init(in blocks: [MarkdownBlock] = []) {
    for row in blocks where !row.isCode && row.source.contains("[") {
      if let task = row.source.firstMatch(of: /^\s*[-+*]\s+\[([xX ])\]\s+(.+)$/) {
        total += 1
        if task.output.1 != " " {
          done += 1
        } else if nextTask == nil {
          let text = String(task.output.2.prefix(140)).trimmingCharacters(in: .whitespaces)
          if !text.isEmpty { nextTask = text }
        }
      }
    }
  }
  mutating func add(_ other: Self) { total += other.total; done += other.done }
}

/// Three points follow short, staggered parabolic arcs and settle on their
/// baselines. Nothing keeps a display link running when the shelf is idle.
struct ClassOrbit: View {
  let trigger: Int
  @Environment(\.notebookReduceMotion) private var reduced
  @Environment(\.noteTheme) private var theme

  nonisolated static func offset(_ index: Int, _ time: Double) -> CGSize {
    let elapsed = max(0, min(1, (time - Double(index) * 0.13) / 0.74))
    guard elapsed > 0, elapsed < 1 else { return .zero }
    let falling = elapsed < 0.78
    let t = falling ? elapsed / 0.78 : (elapsed - 0.78) / 0.22
    let height = (falling ? 12.0 + Double(index) * 2 : 2.0) * 4 * t * (1 - t)
    return CGSize(width: sin(t * 2 * .pi) * (falling ? 4 : 0), height: -height)
  }

  var body: some View {
    let noMotion = reduced
    HStack(spacing: 4) {
      ForEach(0..<3) { n in
        Circle().fill([theme?.accent ?? .indigo, Color.teal, .orange][n].gradient)
          .frame(width: 8, height: 8)
          .keyframeAnimator(initialValue: 0.0, trigger: reduced ? 0 : trigger) { dot, t in
            dot.offset(noMotion ? .zero : Self.offset(n, t))
          } keyframes: { _ in
            MoveKeyframe(0.0)
            LinearKeyframe(1.0, duration: 0.8)
          }
      }
    }.padding(.top, 10).frame(width: 42, height: 26).accessibilityHidden(true)
  }
}

struct HomeShelf: View {
  @ObservedObject var session: NotesSession
  var layout = LibrarySize()
  @Environment(\.notebookReduceMotion) private var reduced
  @State private var subject = ""
  @State private var pulse = 0
  @State private var hovered = false
  private var look: StudioLook { session.vaultStyle.look }
  @FocusState private var typing: Bool
  private var accent: Color { session.vaultStyle.effectiveAccent }

  var body: some View {
    let progress = session.taskCounts
    HStack(spacing: layout.compact ? 9 : 14) {
      entry
      review(progress).frame(width: layout.narrow ? 59 : layout.compact ? 122 : 204)
    }
    .onChange(of: typing) { _, focused in if focused { pulse &+= 1 } }
    .onAppear { pulse &+= 1 }
  }

  private var entry: some View {
    VStack(alignment: .leading, spacing: layout.compact ? 6 : 13) {
      if !layout.compact {
        HStack(spacing: 9) {
          Image(systemName: "graduationcap.fill").font(.system(size: 18)).foregroundStyle(accent)
          Text("Quick Class").font(.system(size: 20, weight: .semibold, design: look.design))
          ClassOrbit(trigger: pulse)
          Spacer(minLength: 0)
          Button {
            session.showingWalkthrough = true
          } label: {
            Label("1 min", systemImage: "play.circle.fill")
              .font(.callout.weight(.medium)).padding(.vertical, 5).padding(.horizontal, 10)
              .background(look.paper.opacity(0.82), in: Capsule())
          }.buttonStyle(.plain).fixedSize()
            .accessibilityLabel("Aether in 60 seconds")
            .help("Watch the offline tutorial or try a force diagram")
        }.frame(maxWidth: 310)
      }
      HStack(spacing: 8) {
        if layout.compact {
          Image(systemName: "graduationcap.fill").font(.system(size: 16)).foregroundStyle(accent)
            .accessibilityHidden(true)
        }
        TextField(layout.compact ? "Quick Class" : "Class or topic", text: $subject)
          .textFieldStyle(.plain).focused($typing)
          .font(.system(size: 14)).accessibilityLabel("Class or topic").onSubmit(start)
          .padding(.vertical, 9).padding(.horizontal, 13)
          .background(look.paper.opacity(0.76), in: Capsule())
          .overlay { Capsule().strokeBorder(typing ? accent : look.ink.opacity(0.12)) }
        Button(action: start) {
          Image(systemName: "arrow.right").font(.headline)
        }.buttonStyle(StudioActionStyle(prominent: true, small: layout.compact))
          .accessibilityLabel("Start note")
          .help("Start with key ideas, questions and next actions. Recording stays off. ⇧⌘N")
      }.frame(minWidth: layout.compact ? 146 : 190, maxWidth: 310)
    }.padding(.horizontal, layout.compact ? 12 : 19).padding(.vertical, layout.compact ? 9 : 17)
      .frame(maxWidth: .infinity, minHeight: layout.compact ? 57 : 123, alignment: .leading)
      .background(alignment: .trailing) {
        GeometryReader { size in
          ThemeIllustration(look: look, tilt: !reduced && (hovered || typing) ? 1 : 0)
            .frame(width: min(layout.compact ? 125 : 228, size.size.width * 0.44))
            .opacity(size.size.width > 425 ? 1 : layout.compact ? 0.12 : 0.36)
            .frame(maxWidth: .infinity, alignment: .trailing).id(look.name)
        }
      }
      .clipShape(RoundedRectangle(cornerRadius: look.radius, style: .continuous))
      .modifier(StudioSurface(radius: look.radius, tint: accent))
      .onHover { hovered = $0; if $0 { pulse &+= 1 } }
      .animation(reduced ? nil : .spring(duration: 0.43, bounce: 0.24), value: hovered)
      .animation(reduced ? nil : .easeOut(duration: 0.15), value: typing)
  }

  private func start() { session.quickClass(subject) }

  private func review(_ count: ChecklistProgress) -> some View {
    Button { session.showingTasks = true } label: {
      HStack(spacing: layout.compact ? 8 : 11) {
        ZStack {
          Circle().stroke(accent.opacity(0.16), lineWidth: 4)
          Circle().trim(from: 0, to: count.fraction)
            .stroke(AngularGradient(colors: [look.contrasting, accent, look.contrasting], center: .center), style: StrokeStyle(lineWidth: 4, lineCap: .round))
            .rotationEffect(.degrees(-90))
            .animation(reduced ? nil : .spring(duration: 0.36, bounce: 0.15), value: count.fraction)
          Image(systemName: count.total == count.done && count.total > 0 ? "checkmark" : "checklist")
            .font((layout.compact ? Font.callout : .title3).weight(.semibold)).foregroundStyle(accent)
        }.frame(width: layout.compact ? 32 : 43, height: layout.compact ? 32 : 43)
        if !layout.narrow {
          VStack(alignment: .leading, spacing: 3) {
            Text("Tasks").font(.system(size: layout.compact ? 13 : 16, weight: .semibold, design: look.design))
            Text(layout.compact ? "\(count.done)/\(count.total)" : count.total == 0 ? "Open checklist" : "\(count.done) of \(count.total) done")
              .font(.callout).foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
              .contentTransition(reduced ? .identity : .numericText())
          }
          Spacer(minLength: 0)
          if !layout.compact { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary) }
        }
      }.padding(.horizontal, layout.compact ? 10 : 16).frame(maxWidth: .infinity, minHeight: layout.compact ? 57 : 123)
        .contentShape(RoundedRectangle(cornerRadius: 18))
    }.buttonStyle(.plain)
      .modifier(StudioSurface(radius: look.radius, tint: look.contrasting))
      .accessibilityLabel("Tasks, \(count.done) of \(count.total) done")
      .help("Open tasks across this vault")
  }
}
