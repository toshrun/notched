// The two full-screen procedures: the panel probe, which makes a seed, and the observer session.
import AppKit
import NotchedCore
import NotchedMac
import Rigging

/// The probe: an explanation, a practice dot well clear of the notch, then one question per lit pixel, answered
/// visible or hidden. The asked pixel blinks, so a single pixel is easy to find and can't be mistaken for anything
/// else, and a steady violet line beside it, on the side away from the notch, points to it. Its result is a seed,
/// never a measurement. Return saves only once every edge is placed or given up on; `done` gets the probe, or nil
/// when left with Esc. While the display differs from the one the probe started on, a card replaces the question and
/// only Esc works; once the display is back, Return asks the same question again.
@MainActor
final class ProbeRunner: PanelInput, DisplayHolding {
  private enum Stage { case intro, practice, questions }

  private(set) var probe: Probe
  private let start: RowMask
  private let kind: CutoutKind
  // the module's Stage: this class's own Stage is the probe's step
  private var panel: NotchedMeasure.Stage!
  private let done: @MainActor (Probe?) -> Void
  private var stage = Stage.intro
  /// The practice dot was answered not seen, so its screen adds a hint.
  private var practiceMissed = false
  /// Return was pressed before the probe finished.
  private var earlyReturn = false
  private var blink: Timer?
  /// The display change the probe stopped on, and whether the display is back; nil while the probe draws.
  private var held: (change: DisplayChange, back: Bool)?

  /// A probe drawn on the stage `stage` makes for it.
  init(
    start: RowMask, kind: CutoutKind = .notch, stage: (PanelInput) -> NotchedMeasure.Stage,
    done: @escaping @MainActor (Probe?) -> Void
  ) {
    self.start = start
    self.kind = kind
    probe = makeProbe(start: start, kind: kind)
    self.done = done
    panel = stage(self)
  }

  func begin() {
    panel.show()
    draw()
  }

  private func draw() {
    blink?.invalidate()
    blink = nil
    switch stage {
    case .intro:
      panel.showText(Self.introText(questions: probe.progress.about))
    case .practice:
      // well left of the notch, a few pixels down from the top edge, where nothing hides it
      let box = maskBounds(start) ?? PixelRect(x: start.panelWidth / 2, y: 0, width: 1, height: 1)
      let q = ProbeQuestion(row: 12, side: .left, column: max(40, box.x - 160))
      showBlinking(q, progress: nil, text: Self.practiceText(missed: practiceMissed))
    case .questions:
      guard let q = probe.question else {
        panel.showText(finishedText())
        return
      }
      let (asked, about) = probe.progress
      showBlinking(
        q, progress: Double(asked) / Double(max(1, about)),
        text: Self.questionText(q, number: asked + 1, about: about, earlyReturn: earlyReturn))
    }
  }

  /// Shows the pixel blinking, 0.4 s lit and 0.4 s dark, with the pointer steady beside it.
  private func showBlinking(_ q: ProbeQuestion, progress: Double?, text: String) {
    let lit = Stimulus(
      background: 0,
      primitives: [.rect(Rect(x: Double(q.column), y: Double(q.row), width: 1, height: 1), level: 1)])
    let dark = Stimulus(background: 0, primitives: [])
    var on = true
    panel.showStimulus(lit, progress: progress, text: text, hint: nil, loud: false, layout: .assumed)
    panel.showPointer(Self.pointer(for: q), color: Self.pointerColor)
    let timer = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
      MainActor.assumeIsolated {
        on.toggle()
        self?.panel.showStimulus(
          on ? lit : dark, progress: progress, text: text, hint: nil, loud: false, layout: .assumed)
      }
    }
    RunLoop.main.add(timer, forMode: .common)
    blink = timer
  }

  /// A mid-bright violet, easy to tell from the white dot and drawn outside the stimulus, so it adds no light to it.
  static let pointerColor = NSColor(Look.pointer).cgColor

  /// A line 40 px long and 4 px thick, 8 px from the pixel on the side away from the notch: left of a left edge,
  /// right of a right edge, below the bottom edge.
  static func pointer(for q: ProbeQuestion) -> PixelRect {
    switch q.side {
    case .left: PixelRect(x: q.column - 48, y: q.row - 1, width: 40, height: 4)
    case .right: PixelRect(x: q.column + 9, y: q.row - 1, width: 40, height: 4)
    case .bottom: PixelRect(x: q.column - 1, y: q.row + 9, width: 4, height: 40)
    }
  }

  static func introText(questions: Int) -> String {
    """
    FINDING THE EDGE OF THE NOTCH

    Each question shows ONE tiny white dot, blinking, right at the edge of the notch.
    A steady violet line beside it points to it. The violet line is only a pointer: ignore it.
    Some dots sit just outside the notch and show. Others sit just under its edge and don't.

    →   I see the blinking dot, even faintly
    ←   I don't see it, or I'm not sure

    About \(questions) questions, a few minutes. U undoes a wrong answer. Esc stops.
    Press → for a practice dot.
    """
  }

  static func practiceText(missed: Bool) -> String {
    let hint =
      missed
      ? "\n\nHINT: look at the very top edge of the screen, about 1.5 cm to the left of the notch,"
        + "\nat the right-hand end of the violet line. The dot is one pixel; lean in a little."
      : ""
    return """
      PRACTICE: this dot is well away from the notch, so it always shows.
      It blinks at the top edge of the screen, left of the notch, at the end of the violet line.

      →   I see it: start the real questions
      ←   I can't find it: show a hint
      """ + hint
  }

  static func questionText(_ q: ProbeQuestion, number: Int, about: Int, earlyReturn: Bool) -> String {
    let place =
      switch q.side {
      case .left: "LEFT edge of the notch, at the right-hand end of the violet line"
      case .right: "RIGHT edge of the notch, at the left-hand end of the violet line"
      case .bottom: "just UNDER the middle of the notch, at the top end of the violet line"
      }
    return """
      Can you see the blinking white dot?

      →   yes, I see it          ←   no, or not sure

      Look at the \(place).
      Question \(number) of about \(about) · U undo · Esc stop
      """ + (earlyReturn ? "\nReturn saves once the last question is answered." : "")
  }

  private func finishedText() -> String {
    var note =
      probe.unresolved.isEmpty
      ? ""
      : "\nCould not place: " + probe.unresolved.map { "row \($0.row + 1) \($0.side.rawValue)" }.joined(separator: ", ")
    let problems = probe.seedProblems(updated: today(), kind: kind)
    if !problems.isEmpty {
      note +=
        "\n\nThis can't be a seed: " + problems.joined(separator: "; ")
        + ".\nReturn keeps the answers for checking, without a seed. U undoes answers to correct them."
    }
    return
      "DONE: every question is answered.\n\nPress Return to save.\nU undoes the last answer · Esc leaves without saving"
      + note
  }

  func key(_ key: RunnerKey) {
    if let held {
      if case .escape = key {
        close()
        done(nil)
      } else if case .enter = key, held.back {
        self.held = nil
        draw()
      }
      return
    }
    switch (stage, key) {
    case (_, .escape):
      close()
      done(nil)
      return
    case (.intro, .right), (.intro, .enter), (.intro, .space), (.intro, .character("y")):
      stage = .practice
    case (.practice, .right), (.practice, .character("y")):
      stage = .questions
    case (.practice, .left), (.practice, .character("n")):
      practiceMissed = true
    case (.questions, .right), (.questions, .character("y")):
      probe.answer(visible: true)
    case (.questions, .left), (.questions, .character("n")):
      probe.answer(visible: false)
    case (.questions, .character("u")):
      probe.undo()
    case (.questions, .enter):
      guard probe.isFinished else {
        earlyReturn = true
        break
      }
      close()
      done(probe)
      return
    default: return
    }
    draw()
  }

  private func close() {
    blink?.invalidate()
    blink = nil
    panel.close()
  }

  func place(frame: CGRect) { panel.place(frame: frame) }

  func displayChanged(_ change: DisplayChange) {
    blink?.invalidate()
    blink = nil
    held = (change, false)
    showHeld()
  }

  func displayBack(frame: CGRect) {
    panel.place(frame: frame)
    guard let change = held?.change else { return }
    held = (change, true)
    showHeld()
  }

  func leave() {
    blink?.invalidate()
    blink = nil
    panel.close()
  }

  private func showHeld() {
    guard let held else { return }
    panel.showText(
      displayPauseText(
        change: held.change, back: held.back, safe: "The answers so far are kept until the probe ends.",
        stop: "Esc: leave without saving"))
  }
}

/// The observer session. Each screen carries only the step at hand: a short start screen, then before each block
/// "close one eye" and the alignment ring as two screens, and the first time a kind of picture comes up, a card that
/// describes it and its keys. While a picture is up, one line at the bottom asks its question; a key that doesn't
/// answer it brightens that line and names the right keys. Answers are appended to the log as they come; the first
/// that cannot be written stops the trials on a card that names the file and the reason, where Return tries again and
/// Q stops the session. While the display differs from the one the session started on, a card replaces the screen and
/// records nothing; once the display is back, Return asks for alignment again and repeats the interrupted trial.
@MainActor
final class TaskRunner: PanelInput, DisplayHolding {
  enum Phase: Equatable {
    case intro, closeEye, aligning, card, trial, gap, unsaved, paused, idle
    case displayHeld(back: Bool)
  }
  private(set) var log: SessionLog
  private var run: ObserverRun { log.run }
  private var panel: Stage!
  private var phase = Phase.idle
  /// The display change the session stopped on, and the phase it stopped.
  private var held: (change: DisplayChange, from: Phase)?
  private var shownAt = Date()
  private var current: (point: SamplePoint, x: Double, stimulus: Stimulus, block: Int)?
  private var block = 0
  /// The questions already introduced with a card, one per kind of picture.
  private var introduced: Set<String> = []
  let onBlockEnd: @MainActor (Int) -> Void
  /// Called when the session ends: with the failure when it stopped on an answer that could not be saved.
  let onFinished: @MainActor (WriteFailure?) -> Void
  /// Called once "No reflection?" has switched the session to nano-texture glass, so the setting follows (254.3).
  let onNanoTexture: @MainActor () -> Void
  /// Why the last "No reflection?" could not switch the session; nil when it did, or it was not pressed.
  private var switchFailure: String?

  /// A session drawn on the stage `stage` makes for it.
  init(
    log: SessionLog, onBlockEnd: @escaping @MainActor (Int) -> Void,
    onFinished: @escaping @MainActor (WriteFailure?) -> Void, onNanoTexture: @escaping @MainActor () -> Void = {},
    stage: (PanelInput) -> Stage
  ) {
    self.log = log
    self.onBlockEnd = onBlockEnd
    self.onFinished = onFinished
    self.onNanoTexture = onNanoTexture
    panel = stage(self)
  }

  var progress: Double { Double(run.completed) / Double(max(1, run.totalTrials)) }

  /// Opens the panel: the start screen on a session's first block, otherwise straight to "close one eye".
  func beginBlock() {
    block = run.currentBlock
    panel.show()
    if run.completed == 0 {
      phase = .intro
      panel.showText(Self.introText)
    } else {
      closeEye()
    }
  }

  static let introText = """
    Pictures will appear at the top of the screen, next to the notch.

    Each picture asks one simple question.
    Answer it with the arrow keys.

    Press Return.
    """

  private var partLine: String { run.header.blocks > 1 ? "PART \(block) OF \(run.header.blocks)\n\n" : "" }

  private func closeEye() {
    phase = .closeEye
    panel.showText("\(partLine)Close one eye.\nKeep that eye closed until the end.\n\nPress Return.")
  }

  private func align() {
    phase = .aligning
    switch run.header.alignment {
    case .reflection:
      panel.showRing(
        at: run.ring(block: block), radius: 40,
        text: Self.reflectionText(offersSwitch: log.holdsNoAnswer, failure: switchFailure))
    case .fixed, .none:
      panel.showRing(at: nil, radius: 0, text: Self.fixedText)
    }
  }

  /// The reflection alignment screen: one eye open, 50 cm from the screen, the reflection inside the ring. While the
  /// session holds no answer it offers "No reflection?" on N (254.1), with why the last switch failed, if it did.
  static func reflectionText(offersSwitch: Bool, failure: String? = nil) -> String {
    let base = """
      Look at the circle at the top of the screen.

      Keep one eye open, about 50 cm from the screen.
      In the dark glass, find the reflection of your open eye.
      Move your head until that reflection is inside the circle.

      Press Return.
      """
    guard offersSwitch else { return base }
    let failed = failure.map { "\nNot switched: \($0)." } ?? ""
    return base + "\n\nNo reflection?  N: nano-texture" + failed
  }

  /// The fixed-position alignment screen: one eye open, 50 cm from the screen.
  static let fixedText = """
    Put your head at the fixed position, about 50 cm from the screen.
    Keep one eye open.

    Press Return.
    """

  /// N on the reflection alignment screen: the session switches to nano-texture and the fixed-position screen shows,
  /// or, when the log cannot be rewritten, the reflection screen shows again with why. Once an answer is recorded it
  /// does nothing.
  private func switchToNanoTexture() {
    do {
      guard try log.switchToNanoTexture() else { return }
      switchFailure = nil
      onNanoTexture()
    } catch {
      switchFailure = error.reason
    }
    align()
  }

  private func nextTrial() {
    guard let t = log.next() else {
      finish()
      return
    }
    current = t
    let q = question(for: t.point, hole: isHole)
    if !introduced.contains(q) {
      introduced.insert(q)
      phase = .card
      panel.showText(Self.cardText(for: t.point, hole: isHole))
      return
    }
    showTrial(hint: Self.hint(for: t.point, hole: isHole), loud: false)
  }

  private func showTrial(hint: String, loud: Bool) {
    guard let t = current else { return }
    phase = .trial
    shownAt = Date()
    panel.showStimulus(t.stimulus, progress: progress, text: nil, hint: hint, loud: loud, layout: run.header.subpixels)
  }

  /// The card shown before the first picture of each kind: what it looks like and which keys answer it.
  static func cardText(for p: SamplePoint, hole: Bool = false) -> String {
    let body =
      if hole {
        holeCardBody(for: p)
      } else if p.task.isVernier, p.normal.dy == 0 {
        """
        Two white patches, one above the other, next to the notch.

        Is the LOWER patch's edge further LEFT or further RIGHT?

        ←  left          →  right
        """
      } else if p.task.isVernier {
        """
        Two white patches side by side, under the notch.

        Is the edge BESIDE the notch HIGHER or LOWER than the notch's bottom?

        ↑  higher          ↓  lower
        """
      } else {
        """
        Two tiny dots on a grey screen, next to the notch.

        Which dot is BRIGHTER?

        ↑  the outer one          ↓  the inner one, at the notch
        """
      }
    return "NEW KIND OF PICTURE\n\n" + body + "\n\nNot sure? Press Space.\n\nPress Return to see it."
  }

  /// What a picture looks like when the edge is a hole's; the question is the line that the picture is answered by.
  private static func holeCardBody(for p: SamplePoint) -> String {
    let q = question(for: p, hole: true)
    if p.task.isVernier, p.normal.dy == 0 {
      return "Two white patches, one above the other, next to the hole.\n\n\(q)\n\n←  left          →  right"
    } else if p.task.isVernier {
      return "Two white patches side by side, next to the hole.\n\n\(q)\n\n↑  higher          ↓  lower"
    }
    return
      "Two tiny dots on a grey screen, next to the hole.\n\n\(q)\n\n↑  the outer one          ↓  the inner one, at the hole"
  }

  /// Whether the session measures a hole: its plan has a hole's segments.
  private var isHole: Bool { run.header.plan.contains { $0.segment.isHole } }

  /// The line under a picture: its question and keys, then Space and P.
  static func hint(for p: SamplePoint, hole: Bool = false) -> String {
    "\(question(for: p, hole: hole))     Space: not sure     P: pause"
  }

  /// The line after a key that doesn't answer this picture.
  static func wrongKeyHint(for p: SamplePoint, hole: Bool = false) -> String {
    let keys = p.task.isVernier && p.normal.dy == 0 ? "← or →" : "↑ or ↓"
    return "Use \(keys) for this picture, or Space if not sure.     \(question(for: p, hole: hole))"
  }

  func key(_ key: RunnerKey) {
    switch phase {
    case .intro:
      if case .enter = key { closeEye() } else if case .escape = key { pause() }
    case .closeEye:
      if case .enter = key { align() } else if case .escape = key { pause() }
    case .aligning:
      if case .enter = key {
        log.confirmAlignment()
        nextTrial()
      } else if case .escape = key {
        pause()
      } else if case .character("n") = key, run.header.alignment == .reflection {
        switchToNanoTexture()
      }
    case .card:
      if case .enter = key, let t = current { showTrial(hint: Self.hint(for: t.point, hole: isHole), loud: false) }
      if case .escape = key { pause() }
      if case .character("p") = key { pause() }
    case .trial:
      if case .escape = key { return pause() }
      if case .character("p") = key { return pause() }
      guard let t = current else { return }
      guard let k = key.observerKey, let a = answer(for: k, at: t.point) else {
        return panel.setHint(Self.wrongKeyHint(for: t.point, hole: isHole), loud: true)
      }
      let ms = Int(Date().timeIntervalSince(shownAt) * 1000)
      if log.answer(a, milliseconds: ms) != nil { return showUnsaved() }
      advance()
    case .unsaved:
      // Esc does nothing here: the answer waits until it is written or the session is stopped
      if case .enter = key {
        if log.retry() == nil { advance() } else { showUnsaved() }
      }
      if case .character("q") = key { finish() }
    case .paused:
      if case .enter = key { closeEye() }
      if case .character("q") = key { finish() }
    case .displayHeld(let back):
      if case .enter = key, back { resume() }
      if case .character("q") = key { finish() }
    case .gap, .idle:
      return
    }
  }

  /// The gap after an answer that is saved, then the next trial, the block's end, or the session's.
  private func advance() {
    current = nil
    phase = .gap
    panel.blank(progress: progress)
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
      MainActor.assumeIsolated { self?.afterGap() }
    }
  }

  /// The card for an answer that could not be written, with the latest reason.
  private func showUnsaved() {
    phase = .unsaved
    panel.showText(log.unsavedText)
  }

  private func afterGap() {
    guard phase == .gap else { return }
    if !endIfDone() { nextTrial() }
  }

  /// Ends the session, or the block, when the answers so far complete it; false when this block has trials left.
  private func endIfDone() -> Bool {
    if run.completed >= run.totalTrials {
      finish()
      return true
    }
    guard run.currentBlock != block else { return false }
    phase = .idle
    panel.close()
    onBlockEnd(run.currentBlock)
    return true
  }

  func place(frame: CGRect) { panel.place(frame: frame) }

  func displayChanged(_ change: DisplayChange) {
    switch phase {
    case .idle: return
    case .displayHeld: held?.change = change
    default: held = (change, phase)
    }
    phase = .displayHeld(back: false)
    showHeld()
  }

  func displayBack(frame: CGRect) {
    panel.place(frame: frame)
    guard case .displayHeld = phase else { return }
    phase = .displayHeld(back: true)
    showHeld()
  }

  func leave() {
    phase = .idle
    panel.close()
  }

  private func showHeld() {
    guard let held, case .displayHeld(let back) = phase else { return }
    let safe = log.heldSafeLine(pictureUp: !back && held.from == .trial)
    panel.showText(displayPauseText(change: held.change, back: back, safe: safe, stop: "Q: stop here"))
  }

  /// Return once the display is back: the card of an answer still unsaved, the end of a block or session the last
  /// answer completed, or else alignment again, then the trial the change interrupted, unanswered, after its kind's
  /// card again when the change came on that card.
  private func resume() {
    let from = held?.from
    held = nil
    if from == .unsaved { return showUnsaved() }
    // the card of a new kind of picture comes again after alignment, so the picture never shows undescribed
    if from == .card, let t = current { introduced.remove(question(for: t.point, hole: isHole)) }
    if !endIfDone() { closeEye() }
  }

  private func pause() {
    phase = .paused
    panel.showText(log.pauseText)
  }

  private func finish() {
    phase = .idle
    panel.close()
    onFinished(log.failure)
  }
}
