import Foundation
import NotchFitCore
import NotchedCore
import Testing

@Suite struct RasterTests {
  private let window = PixelRect(x: 1100, y: 0, width: 824, height: 200)

  private func pixel(_ rgba: [UInt8], _ column: Int, _ row: Int) -> [UInt8] {
    let i = ((row - window.y) * window.width + (column - window.x)) * 4
    return Array(rgba[i..<i + 4])
  }

  @Test func theGridIsOneFramebufferPixelPerPanelPixel() {
    let f = fit(corner: 20)
    let rgba = f.raster(window: window, apronDistance: 48)
    #expect(rgba.count == 824 * 200 * 4)
    // dots are exactly the dot pixels, in yellow, in columns 1327 and 1696 beside the sides
    #expect(pixel(rgba, 1327, 10) == FitColour.dot && pixel(rgba, 1696, 10) == FitColour.dot)
    let dots = (0..<rgba.count / 4).filter { Array(rgba[$0 * 4..<$0 * 4 + 4]) == FitColour.dot }
    #expect(dots.count == f.dots.count)
  }

  @Test func greyInsideBlackAroundClearBeyond() {
    let f = fit(corner: 20)
    let rgba = f.raster(window: window, apronDistance: 48)
    #expect(pixel(rgba, 1512, 30) == FitColour.slack)
    #expect(pixel(rgba, 1328, 30) == FitColour.slack)
    #expect(pixel(rgba, 1320, 30) == FitColour.apron)
    #expect(pixel(rgba, 1700, 30) == FitColour.apron)
    #expect(pixel(rgba, 1512, 64 + 20) == FitColour.apron)
    #expect(pixel(rgba, 1512, 64 + 60) == [0, 0, 0, 0])
    #expect(pixel(rgba, 1328 - 60, 30) == [0, 0, 0, 0])
  }

  @Test func theApronMeetsTheTopEdgeWithASmallShoulder() {
    let f = fit(corner: 20)
    let apron = f.apron(distance: 48)
    #expect(apron.shoulder == 24)
    #expect(apron.contains(x: 1328 - 48 - 10, y: 1))  // the flare gives more room at the top edge
    #expect(!apron.contains(x: 1328 - 48 - 30, y: 1))
    #expect(!apron.contains(x: 1328 - 49, y: 40))
  }

  @Test func blinkingHidesTheDotsAndNothingElse() {
    let f = fit(corner: 20)
    let on = f.raster(window: window, apronDistance: 48)
    let off = f.raster(window: window, apronDistance: 48, dotsVisible: false)
    #expect(on != off)
    #expect(pixel(off, 1327, 10) == FitColour.apron)
    #expect(pixel(off, 1512, 30) == FitColour.slack)
  }

  @Test func theRasterMirrorsAboutTheCentre() {
    let f = fit(corner: 12, shoulder: 5)
    let rgba = f.raster(window: window, apronDistance: 48)
    for row in 0..<110 {
      for column in 1100..<1512 {
        #expect(pixel(rgba, column, row) == pixel(rgba, 3023 - column, row), "\(column),\(row)")
      }
    }
  }
}

@Suite struct HUDTests {
  private func session() -> FitSession {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    return FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: true)
  }

  /// A session at each stage of both fits: the four parts of the Notch step, Screen corners and Review, then Place,
  /// Size, and Review of a hole.
  private func everyStage() -> [FitSession] {
    var out: [FitSession] = []
    var s = session()
    for _ in 0..<4 {
      out.append(s)
      _ = s.press(.adjust)
    }
    _ = s.press(.lock)
    out.append(s)
    lockToReview(&s)
    out.append(s)
    var hole = session()
    _ = hole.press(.mode)
    for _ in 0..<3 {
      out.append(hole)
      _ = hole.press(.lock)
    }
    return out
  }

  @Test func theTrustCaptionIsOnReviewOnly() {
    for s in everyStage() {
      #expect(s.hud.caption == (s.stage == .review ? "hand fit, saves as a seed, below measured" : ""), "\(s.stage)")
    }
  }

  /// The stages whose HUD still has a goal: a hole's Place, Size and Review, and the screen corners run alone's Review.
  private func stagesWithAGoal() -> [FitSession] {
    var alone = session()
    alone.start(at: .screenCorners)
    lockToReview(&alone)
    return everyStage().filter { $0.kind == .hole } + [alone]
  }

  @Test func everyStageHasAGoalAndAFixPerMisfit() {
    let stages = stagesWithAGoal()
    #expect(stages.map(\.stage) == [.place, .size, .review, .review])
    #expect(stages.last?.screenCornersAlone == true)
    for s in stages {
      let h = s.hud
      #expect(h.goal.hasPrefix("Goal: ") && h.goal.hasSuffix("."), "\(s.stage): \(h.goal)")
      #expect(h.misfits.isEmpty == (s.stage == .review), "\(s.stage)")
      for line in h.misfits { #expect(line.contains("("), "\(s.stage): \(line)") }
    }
  }

  /// Esc is the Home button's key in every stage, so no stage lists it among its key hints as well.
  @Test func everyStageCarriesTheTwoButtonsAndNoEscHint() {
    let stages = everyStage()
    #expect(Set(stages.map(\.stage)) == Set(Stage.allCases))
    #expect(FitSession.actions == [KeyHint(keys: "R", action: "Start over"), KeyHint(keys: "esc", action: "Home")])
    for s in stages {
      #expect(s.hud.actions == FitSession.actions, "\(s.kind) \(s.stage)")
      #expect(!s.hud.keys.contains { $0.keys == "esc" }, "\(s.kind) \(s.stage): \(s.hud.keys)")
    }
  }

  /// The quit card in the words #104 gives it: its question, and its three buttons with their keys in the order they
  /// are drawn, the primary one last.
  @Test func theQuitCardAsksItsQuestionAndNamesItsThreeButtons() {
    #expect(FitSession.quitQuestion == "Leave without saving?")
    #expect(
      FitSession.quitActions == [
        KeyHint(keys: "R", action: "Start over"), KeyHint(keys: "esc", action: "Home"),
        KeyHint(keys: "⏎", action: "Keep fitting"),
      ])
  }

  @Test func depthIsTargetedByTheUpDownKeys() {
    var s = session()
    _ = s.press(.down)
    #expect(s.stepCard?.label == "Notch depth" && s.stepCard?.value == "65px")
    #expect(s.stepCard?.hints.map(\.keys) == ["↓", "↑"])
  }

  @Test func cornersSayCircularOrElliptical() {
    var s = session()
    _ = s.press(.adjust)
    _ = s.press(.right, shift: true)
    #expect(s.fit.circular && s.stepCard?.label == "Lower corners" && s.stepCard?.value == "4px")
    #expect(s.steps.map(\.state) == [.current, .upcoming, .upcoming], "the lower corners are part of the Notch step")
    _ = s.press(.toggleCorners)
    #expect(!s.fit.circular && s.stepCard?.label == "Lower corners" && s.stepCard?.value == "4 × 4px")
    #expect(s.stepCard?.hints.map(\.action) == ["wider", "narrower", "taller", "shorter"])
  }

  @Test func noticesAskTheirQuestions() {
    var s = session()
    #expect(s.hud.notice == nil)
    #expect(s.hud.actions == FitSession.actions)
    lockToReview(&s)
    #expect(s.hud.notice == nil, "a whole fit's Save asks nothing: its button says Replace")
    // the screen corners run alone still ask before replacing the seed
    var alone = session()
    alone.start(at: .screenCorners)
    lockToReview(&alone)
    _ = alone.press(.lock)
    #expect(alone.hud.notice?.contains("replaces it") == true)
  }

  @Test func neitherTheHUDNorTheReviewMentionASide() {
    var s = session()
    var texts: [String] = []
    for _ in 0..<8 {
      // the screen corners are named top left and so on: they are not the notch's sides
      if s.stage != .screenCorners, let card = s.stepCard {
        texts += [card.label, card.value] + card.hints.map(\.action)
      }
      texts += s.reviewRows.filter { $0.group == nil }.flatMap { [$0.label, $0.value, $0.detail] }
      _ = s.press(.lock)
    }
    for t in texts { #expect(!t.lowercased().contains("left") && !t.lowercased().contains("right"), "\(t)") }
  }

  @Test func reviewListsTheFitAndWhatItStartedFrom() {
    var s = session()
    _ = s.press(.left)
    _ = s.press(.adjust)
    _ = s.press(.right, shift: true)
    _ = s.press(.adjust)
    _ = s.press(.right, shift: true)
    let rows = Dictionary(uniqueKeysWithValues: s.reviewRows.map { ($0.label, $0) })
    #expect(rows["Width"]?.value == "368 px")
    #expect(rows["Width"]?.detail == "edges 1328 and 1696 · started at 370 px, 1327 to 1697")
    #expect(rows["Depth"]?.detail == "as reported")
    #expect(rows["Lower corners"]?.value == "4 × 4 px" && rows["Shoulders"]?.value == "4 px")
    #expect(rows["Reported"]?.detail == "1330 to 1700, centre 1515, as macOS gives it")
    #expect(rows["Centre"]?.value == "1512 px")
  }
}

@Suite struct SeedStoreTests {
  private func folder() -> URL {
    FileManager.default.temporaryDirectory.appendingPathComponent("notchfit-\(UUID().uuidString)")
      .appendingPathComponent("Notched/seeds")
  }

  private func profile(_ f: HandFit, date: String = "2026-11-07") throws -> Profile {
    try f.profile(key: testKey, fingerprint: testFingerprint, date: date, contributor: "iamramtin")
  }

  @Test func theFileIsNotchedMeasuresSeedFile() throws {
    let seeds = folder()
    defer { try? FileManager.default.removeItem(at: seeds.deletingLastPathComponent().deletingLastPathComponent()) }
    #expect(seedFileName(testKey) == "Mac17,2-3024x1964.json")
    let support = URL(fileURLWithPath: "/Users/x/Library/Application Support")
    #expect(
      seedsDirectory(applicationSupport: support).path
        == "/Users/x/Library/Application Support/Notched/seeds")
    let url = try saveSeed(try profile(fit(corner: 20)), in: seeds)
    #expect(url == seedURL(testKey, in: seeds))
    #expect(existingSeed(testKey, in: seeds)?.measurements.first?.method == .handFit)
  }

  @Test func theSecondSaveKeepsOnePreviousGeneration() throws {
    let seeds = folder()
    defer { try? FileManager.default.removeItem(at: seeds.deletingLastPathComponent().deletingLastPathComponent()) }
    let a = try profile(fit(corner: 10), date: "2026-11-05")
    let b = try profile(fit(corner: 20), date: "2026-11-06")
    let c = try profile(fit(corner: 30), date: "2026-11-07")
    #expect(!seedFileExists(testKey, in: seeds))
    try saveSeed(a, in: seeds)
    #expect(seedFileExists(testKey, in: seeds))
    let previous = previousURL(of: seedURL(testKey, in: seeds))
    #expect(previous.lastPathComponent == "Mac17,2-3024x1964.previous.json")
    #expect(!FileManager.default.fileExists(atPath: previous.path))
    try saveSeed(b, in: seeds)
    #expect(try loadProfile(atPath: previous.path) == a)
    try saveSeed(c, in: seeds)
    #expect(try loadProfile(atPath: previous.path) == b)
    #expect(existingSeed(testKey, in: seeds) == c)
  }

  @Test func anExistingSeedStartsTheNextFit() throws {
    let seeds = folder()
    defer { try? FileManager.default.removeItem(at: seeds.deletingLastPathComponent().deletingLastPathComponent()) }
    var f = fit(halfWidth: 184, depth: 64, corner: 20)
    f.setShoulder(6)
    try saveSeed(try profile(f), in: seeds)
    let seed = try #require(existingSeed(testKey, in: seeds))
    let start = try #require(HandFit.start(from: seed))
    #expect(start.left == 1328 && start.right == 1696 && start.depth == 64)
    #expect(abs(start.cornerX - 20) <= 1 && abs(start.shoulder - 6) <= 1)
  }
}

@Suite struct GoalDocsTests {
  private func doc(_ name: String) throws -> String {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    return try String(contentsOf: root.appendingPathComponent("docs/\(name)"), encoding: .utf8)
  }

  /// Every card of a whole notch fit, as its keys reach them: the width, the depth, both kinds of lower corners, the
  /// shoulders, the corner shape, both pairs of screen corners, and Save with and without a seed to replace.
  private func everyCard() throws -> (steps: [StepCard], saves: [SaveCard]) {
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    var steps: [StepCard] = []
    var saves: [SaveCard] = []
    for replaces in [true, false] {
      var s = FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: replaces)
      steps.append(try #require(s.stepCard))
      _ = s.press(.down)
      steps.append(try #require(s.stepCard))
      _ = s.press(.right)
      for _ in 0..<3 {
        _ = s.press(.adjust)
        steps.append(try #require(s.stepCard))
      }
      _ = s.press(.adjust)
      _ = s.press(.adjust)
      _ = s.press(.toggleCorners)
      steps.append(try #require(s.stepCard))
      for _ in 0..<8 where s.saveCard == nil {
        // U on each pair, as Return on the untouched top pair would leave both out at once (decision 253.46)
        _ = s.press(s.stage == .screenCorners ? .notMeasured : .lock)
        if let card = s.stepCard, s.stage == .screenCorners { steps.append(card) }
      }
      saves.append(try #require(s.saveCard))
    }
    let labels = Set(steps.map(\.label))
    #expect(
      labels == [
        "Notch width", "Notch depth", "Lower corners", "Shoulders", "Corner shape", "Top corners", "Bottom corners",
      ],
      "\(labels)")
    return (steps, saves)
  }

  /// measuring.md holds every card's words, as the cards say them: each label and hint in quotes, each button with its
  /// key, Save's title, chip, rows and note; checking.md names each step and every card's label.
  @Test func theDocsUseTheCardsWords() throws {
    let measuring = try doc("measuring.md")
    let checking = try doc("checking.md")
    let (steps, saves) = try everyCard()
    for card in steps {
      #expect(measuring.contains("\"\(card.label)\""), "measuring.md lacks the label \"\(card.label)\"")
      #expect(checking.contains("\"\(card.label)\""), "checking.md lacks the label \"\(card.label)\"")
      for hint in card.hints + card.more {
        #expect(measuring.contains("\"\(hint.action)\""), "measuring.md lacks \(card.label)'s \"\(hint.action)\"")
      }
      for button in card.actions {
        #expect(
          measuring.contains("\(button.action) (\(button.keys))"),
          "measuring.md lacks \(button.action) (\(button.keys))")
      }
    }
    for card in saves {
      for word in [card.title, card.chip] + card.rows.map(\.label) {
        #expect(measuring.contains("\"\(word)\""), "measuring.md lacks Save's \"\(word)\"")
      }
      if let note = card.note { #expect(measuring.contains("\"\(note)\""), "measuring.md lacks Save's note") }
      for button in card.actions {
        #expect(
          measuring.contains("\(button.action) (\(button.keys))"),
          "measuring.md lacks \(button.action) (\(button.keys))")
      }
    }
    #expect(saves.contains { $0.note != nil } && saves.contains { $0.note == nil })
    for step in FitStep.allCases {
      #expect(checking.contains("**\(step.title).**"), "checking.md lacks the step \(step.title)")
    }
  }

  /// The hole's HUD goals and fixes are in measuring.md; a notch step's card has no goal (its words are the card's).
  @Test func theDocsUseTheHUDsGoalSentencesAndFixes() throws {
    let measuring = try doc("measuring.md")
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    var hole = FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: true)
    _ = hole.press(.mode)
    var huds: [HUDContent] = []
    for _ in 0..<2 {
      huds.append(hole.hud)
      _ = hole.press(.lock)
    }
    for h in huds {
      for text in [h.goal] + h.misfits { #expect(measuring.contains(text), "measuring.md lacks: \(text)") }
    }
  }
}
