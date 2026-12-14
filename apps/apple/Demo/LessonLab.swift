import SwiftUI

/// A small, interactive graph. The same function drives the curve, readout
/// and accessible value so a slider change never shows contradictory answers.
struct LessonLab: View {
  let subject: TutorSubject
  let session: NotesSession
  @State private var calculation: LessonCalculation
  @State private var experiment: LessonCalculation.Experiment?
  @State private var position: Int
  @State private var expanded: Bool
  @State private var workFirst: Bool
  let edited: (LessonCalculation) -> Void
  @State private var savedCalculation: String?
  @State private var saveProblem: String?
  @Environment(\.noteTheme) private var theme
  @Environment(\.accessibilityReduceMotion) private var reduced
  @State private var step: Int
  @State private var round = 0
  @State private var selection: Int?
  @State private var hint = false
  @State private var reveal = false
  private var look: StudioLook { StudioLook(preset: theme) }
  private var lesson: Lesson { subject.lesson }

  init(start: LessonCalculation, session: NotesSession, edited: @escaping (LessonCalculation) -> Void) {
    self.subject = start.subject
    self.session = session
    self.edited = edited
    let samples = LessonCalculation.Experiment(start)
    _experiment = State(initialValue: samples)
    _position = State(initialValue: samples?.origin ?? 0)
    _calculation = State(initialValue: start)
    _expanded = State(initialValue: start.fromQuestion || samples != nil)
    _workFirst = State(initialValue: start.fromQuestion)
    _step = State(initialValue: start.subject.lesson.start)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 15) {
      HStack {
        Label(lesson.title, systemImage: lesson.symbol)
          .font(.system(size: 19, weight: .semibold, design: look.design))
          .accessibilityAddTraits(.isHeader)
        Spacer(minLength: 8)
        Text(lesson.formula).font(.system(size: 20, weight: .semibold, design: .serif))
          .foregroundStyle(look.accent).textSelection(.enabled).fixedSize()
      }
      if !workFirst { explanation }
      workbench
      if let experiment {
        explore(experiment)
      } else if !expanded {
        example
      }
      if workFirst { explanation }
      challenge
      if let textbook = lesson.textbook {
        Link(destination: textbook) {
          Label("OpenStax · College Physics 2e", systemImage: "arrow.up.right.square")
        }.font(.caption).help("Open the relevant textbook section in your web browser")
      }
    }
  }

  private var explanation: some View {
    Text(lesson.explanation).lineSpacing(2.5).fixedSize(horizontal: false, vertical: true)
      .textSelection(.enabled)
  }

  private var example: some View {
    VStack(alignment: .leading, spacing: 9) {
      Label(lesson.example, systemImage: "pencil.and.ruler")
        .font(.callout).foregroundStyle(look.ink.opacity(0.88)).textSelection(.enabled)
      HStack(spacing: 18) {
        VStack(alignment: .leading, spacing: 8) {
          HStack {
            Text(lesson.variable).font(.callout.weight(.medium))
            Spacer()
            Text("\(step)").monospacedDigit().fontWeight(.semibold)
          }
          Slider(value: Binding(get: { Double(step) }, set: { step = Int($0.rounded()) }),
            in: Double(lesson.domain.lowerBound)...Double(lesson.domain.upperBound), step: 1)
            .accessibilityLabel(lesson.variable)
            .accessibilityValue("\(step). \(lesson.output) = \(readout)")
          HStack(alignment: .firstTextBaseline) {
            Text(lesson.output).font(.callout)
            Spacer()
            reading(readout)
          }
        }
        plot(lesson.domain.map { subject.output(for: $0) }, at: step - lesson.domain.lowerBound)
          .frame(width: 144, height: 81).accessibilityHidden(true)
      }.padding(14).modifier(StudioSurface(radius: 16, tint: look.contrasting))
    }
  }

  private func reading(_ text: String) -> some View {
    Text(verbatim: text).font(.system(size: 18, weight: .semibold, design: .rounded))
      .monospacedDigit().foregroundStyle(look.contrasting)
      .contentTransition(reduced ? .identity : .numericText())
  }

  private func setCalculation(_ next: LessonCalculation, varying input: LessonCalculation.Quantity? = nil) {
    let samples = LessonCalculation.Experiment(next, varying: input)
    experiment = samples
    position = samples?.origin ?? 0
    calculation = next
    edited(next)
    saveProblem = nil
  }

  private func select(_ i: Int, in samples: LessonCalculation.Experiment) {
    let index = min(samples.points.count - 1, max(0, i))
    guard index != position else { return }
    position = index
    calculation = samples.points[index].calculation
    edited(calculation)
    saveProblem = nil
  }

  private func explore(_ samples: LessonCalculation.Experiment) -> some View {
    let input = samples.variable
    let value = (calculation.fields[input] ?? "") + " " + input.unit
    let output = calculation.unknown
    let held = calculation.given.filter { $0 != input }.map { term in
      term.symbol + " = " + (calculation.fields[term] ?? "") + " " + term.unit
    }.joined(separator: ", ")
    let selected = max(0, min(position, samples.points.count - 1))
    let point = samples.points[selected]
    return VStack(alignment: .leading, spacing: 10) {
      HStack {
        if calculation.given.count > 1 {
          Picker("Vary", selection: Binding(get: { input }, set: { setCalculation(calculation, varying: $0) })) {
            ForEach(calculation.given, id: \.self) { Text($0.label).tag($0) }
          }.fixedSize()
        } else {
          Text("Vary " + input.label.lowercased()).fontWeight(.medium)
        }
        Spacer()
        Text(verbatim: value).monospacedDigit().fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.8)
        Button("Reset") {
          position = samples.origin
          calculation = samples.original
          edited(calculation)
          saveProblem = nil
        }.buttonStyle(.link).disabled(position == samples.origin)
          .help("Restore your values before moving this slider")
      }
      HStack(spacing: 18) {
        VStack(alignment: .leading, spacing: 7) {
          if !held.isEmpty {
            Text("Holding " + held + " constant").font(.caption).foregroundStyle(.secondary)
          }
          Slider(value: Binding(get: { Double(selected) }, set: { select(Int($0.rounded()), in: samples) }),
                 in: samples.range, step: 1)
            .accessibilityLabel("Vary " + input.label.lowercased())
            .accessibilityValue(value + ". " + output.label + " " + point.result.result)
          HStack {
            Text(output.label).font(.callout)
            Spacer(minLength: 4)
            reading(point.result.result).minimumScaleFactor(0.78)
          }
        }
        VStack(spacing: 2) {
          Text(verbatim: output.symbol + " (" + output.unit + ")")
            .frame(maxWidth: .infinity, alignment: .leading)
          GeometryReader { geo in
            plot(samples.points.map { $0.result.value }, at: selected, reference: samples.origin)
              .contentShape(Rectangle())
              .gesture(DragGesture(minimumDistance: 0).onChanged { gesture in
                let fraction = min(1, max(0, (gesture.location.x - 8) / max(1, geo.size.width - 16)))
                select(Int((CGFloat(samples.points.count - 1) * fraction).rounded()), in: samples)
              })
          }.frame(height: 61)
          HStack {
            Text(verbatim: samples.points.first?.calculation.fields[input] ?? "")
            Spacer(minLength: 2)
            Text(verbatim: input.symbol + " (" + input.unit + ")")
            Spacer(minLength: 2)
            Text(verbatim: samples.points.last?.calculation.fields[input] ?? "")
          }.lineLimit(1).minimumScaleFactor(0.72)
        }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
          .frame(width: 174).accessibilityHidden(true)
          .help("Drag on the curve to change " + input.label.lowercased() + ". The ring marks your starting point.")
      }
    }
    .padding(14).modifier(StudioSurface(radius: 16, tint: look.contrasting))
  }

  private var workbench: some View {
    DisclosureGroup(isExpanded: $expanded) {
      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Picker("Find", selection: Binding(get: { calculation.unknown }, set: { target in
            setCalculation(calculation.solving(for: target))
          })) {
            ForEach(calculation.terms, id: \.self) { term in
              Text("\(term.label) (\(term.unit))").tag(term)
            }
          }.fixedSize()
          Spacer()
          if calculation.fromQuestion {
            Text("Check the inputs and units.").font(.caption).foregroundStyle(.secondary)
          }
          Button("Clear") {
            setCalculation(LessonCalculation(subject))
            savedCalculation = nil
            saveProblem = nil
          }.buttonStyle(.link)
        }
        HStack(alignment: .top, spacing: 14) {
          VStack(alignment: .leading, spacing: 9) {
            ForEach(calculation.given, id: \.self) { value in
              HStack(spacing: 6) {
                Text("\(value.label) · \(value.symbol)").font(.callout.weight(.medium))
                  .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                TextField(value == .gravity ? "9.81" : "Value", text: Binding(
                  get: { calculation.fields[value] ?? "" },
                  set: { text in
                    var draft = calculation
                    draft.update(value, text: text)
                    setCalculation(draft, varying: experiment?.variable)
                  }
                )).textFieldStyle(.roundedBorder).frame(width: 86).monospacedDigit()
                  .multilineTextAlignment(.trailing)
                  .accessibilityLabel("\(value.label), \(value.unit)")
                Text(value.unit).frame(width: 36, alignment: .leading).font(.callout)
              }
              if let conversion = calculation.conversions[value] {
                Text(verbatim: conversion).font(.caption).foregroundStyle(.secondary)
              }
            }
          }.frame(maxWidth: .infinity, alignment: .leading)
          Divider()
          VStack(alignment: .leading, spacing: 6) {
            working
          }.frame(maxWidth: .infinity, alignment: .leading)
        }.fixedSize(horizontal: false, vertical: true)
      }.padding(.vertical, 6)
    } label: {
      Label(calculation.fromQuestion ? "Working with your numbers" : "Use your own numbers", systemImage: "function")
        .font(.body.weight(.semibold)).foregroundStyle(look.accent)
    }
    .padding(13).modifier(StudioSurface(radius: 16, tint: look.accent))
    .animation(reduced ? nil : .smooth(duration: 0.2), value: expanded)
  }

  @ViewBuilder private var working: some View {
    switch calculation.answer {
    case .solved(let working):
      Text(verbatim: working.equation).font(.body.weight(.medium)).textSelection(.enabled)
      Text(verbatim: working.substitution).monospacedDigit().textSelection(.enabled)
      let result = calculation.markdown(for: working)
      reading(working.result).textSelection(.enabled)
      if session.note != nil {
        Button(savedCalculation == result ? "Added" : "Add working to note",
               systemImage: savedCalculation == result ? "checkmark" : "text.append") {
          addWorking(result)
        }.buttonStyle(StudioActionStyle(small: true)).disabled(savedCalculation == result)
      }
      if let saveProblem { Text(saveProblem).foregroundStyle(.secondary).font(.caption) }
    case .missing(let item):
      Text("Enter \(item.label.lowercased()) in \(item.unit).").font(.callout).foregroundStyle(.secondary)
    case .invalid(let item):
      Label("Check \(item.label.lowercased()). Use a decimal point and the unit shown.", systemImage: "exclamationmark.circle").font(.callout)
    case .cannotDivide:
      Label("A zero divisor gives no unique result. Check your values.", systemImage: "exclamationmark.circle").font(.callout)
    case .outOfRange:
      Label("These values do not fit the formula. Check signs and units.", systemImage: "exclamationmark.circle").font(.callout)
    }
  }

  private func addWorking(_ result: String) {
    guard let noteURL = session.note, session.indexedNote(noteURL) != nil, !session.isEditing else {
      saveProblem = "Open the formatted note to insert the calculation."
      return
    }
    let eol = session.text.first(where: \.isNewline).map(String.init) ?? "\n"
    let lines = result.replacingOccurrences(of: "\n", with: eol)
    session.changeStructure(session.text + eol + eol + lines + eol, undo: nil, action: "Add Calculation", caret: false)
    // Preserve a draft on a save conflict. A second click must not duplicate it.
    savedCalculation = result
    saveProblem = session.save() ? nil : session.error
  }

  private var readout: String {
    subject.output(for: step).formatted(.number.precision(.fractionLength(0...2)))
  }

  private func plot(_ values: [Double], at selected: Int, reference: Int? = nil) -> some View {
    let high = max(0, values.max() ?? 0)
    let low = min(0, values.min() ?? 0)
    let spread = high > low ? high - low : 1
    let color = look.contrasting
    let point = look.accent
    return Canvas { context, size in
      let w = size.width - 16, h = size.height - 16
      func location(_ i: Int) -> CGPoint {
        CGPoint(x: 8 + CGFloat(i) * w / CGFloat(max(1, values.count - 1)),
                y: 8 + h * CGFloat(1 - (values[i] - low) / spread))
      }
      var axes = Path()
      for row in 0...3 {
        let y = 8 + h * CGFloat(row) / 3
        axes.move(to: CGPoint(x: 8, y: y))
        axes.addLine(to: CGPoint(x: 8 + w, y: y))
      }
      context.stroke(axes, with: .color(.secondary.opacity(0.22)), lineWidth: 1)
      var curve = Path()
      curve.move(to: location(0))
      for i in values.indices.dropFirst() { curve.addLine(to: location(i)) }
      context.stroke(curve, with: .color(color), style: StrokeStyle(lineWidth: 2.4, lineCap: .round, lineJoin: .round))
      if let reference, reference != selected {
        let original = location(reference)
        let ring = Path(ellipseIn: CGRect(x: original.x - 4, y: original.y - 4, width: 8, height: 8))
        context.stroke(ring, with: .color(look.ink.opacity(0.75)), lineWidth: 1.5)
      }
      let centre = location(selected)
      var ruler = Path()
      ruler.move(to: centre)
      ruler.addLine(to: CGPoint(x: centre.x, y: 8 + h))
      context.stroke(ruler, with: .color(point.opacity(0.76)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
      for r: CGFloat in [8, 4.5] {
        context.fill(Path(ellipseIn: CGRect(x: centre.x-r, y: centre.y-r, width: r*2, height: r*2)),
                     with: .color(point.opacity(r > 5 ? 0.21 : 1)))
      }
    }
  }

  private var challenge: some View {
    let test = lesson.challenges[round]
    let solved = selection == test.answer
    let finished = reveal || solved
    return VStack(alignment: .leading, spacing: 10) {
      HStack {
        Label("Your turn", systemImage: "bubble.left.and.text.bubble.right")
          .font(.headline).foregroundStyle(look.accent)
        Text("\(round + 1) of \(lesson.challenges.count)").font(.caption).monospacedDigit().foregroundStyle(.secondary)
        Spacer()
        if finished {
          Button(round + 1 == lesson.challenges.count ? "Try again" : "Next question", systemImage: "arrow.right") {
            selection = nil
            hint = false
            reveal = false
            round = (round + 1) % lesson.challenges.count
          }.buttonStyle(StudioActionStyle(small: true))
        } else {
          Button("Hint") { hint = true }.buttonStyle(.link).disabled(hint)
          Button("Show steps") { reveal = true }.buttonStyle(.link)
        }
      }
      Text(test.prompt).font(.body.weight(.medium))
      HStack(spacing: 7) {
        ForEach(test.choices.indices, id: \.self) { i in
          let chosen = selection == i
          let correct = finished && i == test.answer
          Button {
            if !finished { selection = i }
          } label: {
            HStack(spacing: 5) {
              Image(systemName: correct ? "checkmark.circle.fill" : chosen ? "arrow.counterclockwise.circle" : "circle")
              Text(test.choices[i]).multilineTextAlignment(.leading).font(.callout.weight(.medium))
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, minHeight: 23).padding(7)
            .background((correct ? look.contrasting : look.accent).opacity(correct || chosen ? 0.22 : 0.085),
                        in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
          }.buttonStyle(.plain)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            .accessibilityLabel(test.choices[i] + (correct ? ", correct" : chosen ? ", try again" : ""))
        }
      }
      if finished {
        Text((solved ? "Correct. " : "Working. ") + test.working).foregroundStyle(look.contrasting)
          .fixedSize(horizontal: false, vertical: true)
      } else if selection != nil || hint {
        Text((selection != nil ? "Try again. " : "") + test.hint)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .id(round).transition(reduced ? .identity : .opacity)
    .animation(reduced ? nil : .snappy(duration: 0.2), value: selection)
  }
}
