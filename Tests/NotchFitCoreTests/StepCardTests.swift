import Foundation
import NotchedCore
import Testing

@testable import NotchFitCore

// What each card of the three-step fit says (decision 253.29), and that its words do what its keys do.

private let reported = Rect<PanelPixels>(x: 1330, y: 0, width: 370, height: 64)

/// A fit from the reported box with no screen outline, so both pairs of screen corners start from a typical shape.
private func session(replaces: Bool = false, start: HandFit? = nil) -> FitSession {
  let box = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(reported: reported, start: start ?? box, replacesSeed: replaces)
}

/// A fit whose every part has room to grow and to shrink.
private func midway() -> FitSession {
  var f = fit(halfWidth: 184, depth: 64, corner: 20, shoulder: 8)
  f.setExponent(3)
  return session(start: f)
}

private func after(_ keys: [FitKey], from made: FitSession = session()) -> FitSession {
  var s = made
  for k in keys { _ = s.press(k) }
  return s
}

/// The key the keyboard sends for a keycap's mark or letter.
private func key(for keys: String) -> FitKey? {
  let map: [String: FitKey] = [
    "→": .right, "←": .left, "↑": .up, "↓": .down, "⏎": .lock, "⌫": .back, "A": .adjust, "E": .toggleCorners,
    "B": .blink, "H": .mode, "U": .notMeasured, "R": .startOver, "F": .finder,
  ]
  return map[keys]
}

/// Every step card the fit draws, by name: each part of the Notch step, both pairs, and the pairs of the run alone.
private func everyStepCard() -> [(name: String, session: FitSession)] {
  var alone = session()
  alone.start(at: .screenCorners)
  return [
    ("width", session()), ("depth", after([.down])), ("lower corners", after([.adjust])),
    ("elliptical lower corners", after([.adjust, .toggleCorners])), ("shoulders", after([.adjust, .adjust])),
    ("corner shape", after([.adjust, .adjust, .adjust])), ("top corners", after([.lock])),
    ("bottom corners", after([.lock, .notMeasured])), ("alone, top corners", alone),
    ("alone, bottom corners", after([.lock], from: alone)),
  ]
}

/// Every Save card: with nothing saved yet, and replacing a saved fit.
private func everySaveCard() -> [(name: String, card: SaveCard)] {
  [("save", after([.lock, .lock, .lock])), ("replace", after([.lock, .lock, .lock], from: session(replaces: true)))]
    .compactMap { name, s in s.saveCard.map { (name, $0) } }
}

@Suite struct StepCardTests {
  @Test func eachCardSaysTheDrawingsWords() throws {
    let width = try #require(session().stepCard)
    #expect(width.steps.map(\.title) == ["Notch", "Screen corners", "Save"])
    #expect(width.steps.map(\.state) == [.current, .upcoming, .upcoming])
    #expect(width.label == "Notch width" && width.value == "370px" && width.colour == .notch)
    #expect(width.hints == [KeyHint(keys: "→", action: "wider"), KeyHint(keys: "←", action: "narrower")])
    #expect(width.actions == [KeyHint(keys: "⌫", action: "Back"), KeyHint(keys: "⏎", action: "Next")])
    #expect(width.preview == .notch && width.words == 6)
    let corners = try #require(after([.adjust], from: midway()).stepCard)
    #expect(corners.label == "Lower corners" && corners.value == "20px" && corners.colour == .lowerCorners)
    #expect(corners.hints.map(\.action) == ["larger", "smaller"])
    let shoulders = try #require(after([.adjust, .adjust], from: midway()).stepCard)
    #expect(shoulders.label == "Shoulders" && shoulders.value == "8px" && shoulders.colour == .shoulders)
    let shape = try #require(after([.adjust, .adjust, .adjust], from: midway()).stepCard)
    #expect(shape.label == "Corner shape" && shape.value == "3.0" && shape.colour == .lowerCorners)
    #expect(shape.hints.map(\.action) == ["squarer", "rounder"] && shape.preview == .notch)
    #expect(shape.more.contains(KeyHint(keys: "⇧", action: "larger steps")))
    let top = try #require(after([.lock]).stepCard)
    #expect(top.steps.map(\.state) == [.done, .current, .upcoming])
    #expect(top.label == "Top corners" && top.value == "R 70px" && top.colour == .screenCorners)
    #expect(top.preview == .screenCorner(.top) && top.more.contains(KeyHint(keys: "⇧", action: "smaller steps")))
    let bottom = try #require(after([.lock, .notMeasured]).stepCard)
    #expect(bottom.label == "Bottom corners" && bottom.hints == top.hints && bottom.preview == .screenCorner(.bottom))
    let save = try #require(after([.lock, .lock, .lock]).saveCard)
    #expect(save.steps.map(\.state) == [.done, .done, .current])
    #expect(save.title == "Review" && save.chip == "Hand fit" && save.note == nil)
    #expect(save.rows.map(\.label) == ["Notch", "Lower corners", "Shoulders", "Top corners", "Bottom corners"])
    #expect(save.rows.map(\.value) == ["370 × 64px", "0px", "0px", "Not measured", "Not measured"])
    #expect(save.rows.map(\.colour) == [.notch, .lowerCorners, .shoulders, .screenCorners, .screenCorners])
    #expect(save.actions.map(\.action) == ["Start over", "Back", "Save"])
    let replace = try #require(everySaveCard().last?.card)
    #expect(replace.note == "Replaces the saved fit." && replace.actions.last?.action == "Replace")
    #expect(replace.words == 19)
  }

  @Test func theFilledButtonIsReturnsOnEveryStep() {
    #expect(everySaveCard().count == 2 && everyStepCard().allSatisfy { $0.session.stepCard != nil })
    let cards =
      everyStepCard().map { ($0.name, $0.session.stepCard?.actions ?? []) } + everySaveCard().map { ($0, $1.actions) }
    for (name, actions) in cards {
      #expect(actions.last?.keys == "⏎", "\(name)")
      #expect(actions.filter { $0.keys == "⏎" }.count == 1, "\(name)")
    }
    // run alone, the first pair has no Back: Backspace does nothing there
    #expect(everyStepCard().first { $0.name == "alone, top corners" }?.session.stepCard?.actions.map(\.keys) == ["⏎"])
  }

  @Test func noStepHasMoreThanTwentyWords() {
    for (name, s) in everyStepCard() { #expect((s.stepCard?.words ?? 99) <= 20, "\(name)") }
    for (name, card) in everySaveCard() { #expect(card.words <= 20, "\(name)") }
    #expect(countWords(["until the whole line shows", "R 76px", "⏎", "a"]) == 8, "a single letter is a word")
  }

  /// → moves the line off the corner, out into the glass (a larger radius, a larger diagonal offset), until the whole
  /// line shows; ← moves it back, for a gap. On both pairs.
  @Test func theScreenCornerWordsMatchTheKeysBothWays() throws {
    for made in [after([.lock]), after([.lock, .notMeasured])] {
      let card = try #require(made.stepCard)
      let pair = made.activeScreenCornerPair
      let id = pair.corners[0]
      let out = try #require(card.hints.first { $0.keys == "→" })
      let back = try #require(card.hints.first { $0.keys == "←" })
      #expect(out.action == "until the whole line shows" && back.action == "if there is a gap", "\(pair)")
      var s = made
      let radius = s.screenCornerPair(pair).radius
      let offset = try #require(s.screenCornerDiagonalOffset(id))
      _ = s.press(.right)
      let outward = try #require(s.screenCornerDiagonalOffset(id))
      #expect(s.screenCornerPair(pair).radius > radius && outward > offset, "→ on \(pair)")
      _ = s.press(.left)
      _ = s.press(.left)
      let inward = try #require(s.screenCornerDiagonalOffset(id))
      #expect(s.screenCornerPair(pair).radius < radius && inward < offset, "← on \(pair)")
    }
  }

  /// Each hint's key moves the card's value the way its word says, and More's A opens the part it names.
  @Test func everyHintSaysWhatItsKeyDoes() throws {
    let up: Set = ["wider", "deeper", "larger", "taller", "squarer"]
    let down: Set = ["narrower", "shallower", "smaller", "shorter", "rounder"]
    func number(_ value: String) -> Double {
      value.split(whereSeparator: { !$0.isNumber && $0 != "." }).compactMap { Double($0) }.reduce(0, +)
    }
    let parts: [[FitKey]] = [
      [], [.down], [.adjust], [.adjust, .toggleCorners], [.adjust, .adjust], [.adjust, .adjust, .adjust],
    ]
    for keys in parts {
      let made = after(keys, from: midway())
      let card = try #require(made.stepCard)
      for hint in card.hints {
        var s = made
        _ = s.press(try #require(key(for: hint.keys)))
        let moved = try #require(s.stepCard)
        #expect(moved.label == card.label, "\(card.label): \(hint.keys)")
        let change = number(moved.value) - number(card.value)
        #expect(up.contains(hint.action) || down.contains(hint.action), "\(card.label): \(hint.action)")
        #expect(up.contains(hint.action) ? change > 0 : change < 0, "\(card.label): \(hint.keys) \(hint.action)")
      }
      let adjust = try #require(card.more.first { $0.keys == "A" })
      var s = made
      _ = s.press(.adjust)
      #expect(adjust.action == "adjust " + (s.stepCard?.label.lowercased() ?? ""), "\(card.label)")
      for hint in card.more where hint.keys != "⇧" {
        #expect(key(for: hint.keys) != nil, "\(card.label): \(hint.keys) has no key")
      }
    }
    // a fit started from the outline has no corner shape: A from the shoulders goes back to the width
    var outline = after([.adjust, .adjust], from: OutlineStartTests.session(try OutlineStartTests.outline()))
    #expect(outline.stepCard?.more.contains(KeyHint(keys: "A", action: "adjust notch width")) == true)
    _ = outline.press(.adjust)
    #expect(outline.stepCard?.label == "Notch width")
  }

  /// With no screen outline, a pair passed by Return untouched is a guess and is left out of the file, with the
  /// untouched bottom one (decision 253.46); a pair moved by 1 px is the person's and is written.
  @Test func aTypicalPairPassedByReturnIsLeftOutAndAMovedOneIsWritten() throws {
    var s = after([.lock, .lock])
    #expect(s.stage == .review && s.saveCard?.rows.suffix(2).map(\.value) == ["Not measured", "Not measured"])
    _ = s.press(.back)
    #expect(s.activeScreenCornerPair == .bottom)
    _ = s.press(.right, shift: true)
    #expect(s.press(.lock) == .none && s.stage == .review)
    #expect(s.saveCard?.rows.suffix(2).map(\.value) == ["Not measured", "R 71px"])
    let p = try s.profile(key: testKey, fingerprint: testFingerprint, date: "2026-12-31", contributor: "tester")
    let corners = try #require(try validateProfile(bytes: try p.fileBytes()).profile?.panel?.corners)
    #expect(corners.topLeft == nil && corners.topRight == nil)
    #expect(corners.bottomLeft == .superellipse(radius: 71, exponent: 4) && corners.bottomRight == corners.bottomLeft)
  }

  /// A fit started from the outline macOS reports and passed by Return keeps the `macos-bezel-path` measurement that
  /// says where its values came from.
  @Test func anOutlineStartKeepsItsMacOSMark() throws {
    let outline = try OutlineStartTests.outline()
    var s = OutlineStartTests.session(outline)
    lockToReview(&s)
    #expect(s.press(.lock) == .save)
    #expect(s.saveCard?.details.first == "Started from the outline macOS reports.")
    let p = try s.profile(key: testKey, fingerprint: testFingerprint, date: "2026-12-31", contributor: "tester")
    #expect(p.measurements.map(\.method) == [.handFit, .macosBezelPath])
  }

  @Test func onlySaveTakesFinderAndItWritesNothing() {
    var save = after([.lock, .lock, .lock])
    let before = save
    #expect(save.press(.finder) == .reveal && save == before)
    for (name, s) in everyStepCard() {
      var t = s
      #expect(t.press(.finder) == .none && t == s, "\(name)")
    }
  }

  @Test func saveDetailsSayWhatTheCardLeavesOut() throws {
    var apart = fit(halfWidth: 184, depth: 64, corner: 20)
    apart.split()
    apart.setEdge(.left, x: 1320)
    let s = after([.lock, .lock, .lock], from: session(replaces: true, start: apart))
    let details = try #require(s.saveCard?.details)
    #expect(details.contains("Left and right differed: both opened at their mean."))
    #expect(details.contains("The saved fit is kept as the previous file."))
    #expect(details.contains("Corner shape 2.0.") && details.last == FitSession.reviewStatus)
    #expect(session().stepCard != nil && after([.mode]).stepCard == nil && after([.mode]).saveCard == nil)
  }
}

/// Each letter has one meaning on the fit's cards, against the table of docs/design/screens/README.md (decisions
/// 253.19 and 253.33).
@Suite struct KeyTableTests {
  /// The table's rows for single letters: each letter's meanings, and whether the table gives it a place.
  private func table() throws -> [String: (meanings: [String], placed: Bool)] {
    let page = try String(
      contentsOf: packageRoot.appendingPathComponent("docs/design/screens/README.md"), encoding: .utf8)
    let section = try #require(page.components(separatedBy: "A letter has one meaning").last)
    var out: [String: (meanings: [String], placed: Bool)] = [:]
    for line in section.split(separator: "\n") {
      let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
      guard line.hasPrefix("|"), cells.count == 2 else {
        if !out.isEmpty && !line.hasPrefix("|") { break }
        continue
      }
      let letters = cells[0].components(separatedBy: ", ")
      guard letters.allSatisfy({ $0.count == 1 && $0.first!.isUppercase }) else { continue }
      let means = cells[1]
      let placed = ["in an edge check", " on the "].contains { means.lowercased().contains($0) }
      let meanings = means.components(separatedBy: ", or ").map { $0.components(separatedBy: ",")[0] }
      for (i, letter) in letters.enumerated() {
        out[letter] = (letters.count > 1 ? [means.components(separatedBy: ", ")[i]] : meanings, placed)
      }
    }
    return out
  }

  /// Every key with what it does on every card of the notch fit: its step cards with More, its Save cards, and the
  /// card that asks before leaving.
  private func everyHint() -> [(card: String, hint: KeyHint)] {
    var out: [(String, KeyHint)] = []
    for (name, s) in everyStepCard() {
      guard let card = s.stepCard else { continue }
      out += (card.hints + card.more + card.actions).map { (name, $0) }
    }
    for (name, card) in everySaveCard() { out += card.actions.map { (name, $0) } }
    out += FitSession.quitActions.map { ("quit", $0) }
    return out
  }

  @Test func eachLetterHasOneMeaningAgainstThePagesTable() throws {
    let table = try table()
    #expect(table["A"]?.meanings == ["Adjust"] && table["F"]?.meanings == ["Finder"])
    #expect(table["R"]?.meanings == ["Start over", "Fit again"] && table["R"]?.placed == false)
    #expect(table["S"]?.placed == true && table["H"]?.placed == true && table["N"]?.placed == false)
    var firstWords: [String: Set<String>] = [:]
    for (card, hint) in everyHint() where hint.keys.count == 1 && hint.keys.first!.isLetter {
      let action = hint.action.lowercased()
      firstWords[hint.keys, default: []].insert(String(action.split(separator: " ").first ?? ""))
      if let row = table[hint.keys], !row.placed {
        #expect(
          row.meanings.contains { action.hasPrefix($0.lowercased()) }, "\(card): \(hint.keys) means \(hint.action)")
      }
    }
    for (letter, words) in firstWords { #expect(words.count == 1, "\(letter) means \(words.sorted())") }
    #expect(firstWords["A"] == ["adjust"] && firstWords["S"] == nil && firstWords["D"] == nil)
  }
}
