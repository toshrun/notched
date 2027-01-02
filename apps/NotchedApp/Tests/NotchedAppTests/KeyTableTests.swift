import AppKit
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import Testing

@testable import NotchFit
@testable import NotchedApp
@testable import NotchedMeasure

// Every card of the app against the page's key table (docs/design/screens/README.md, "Buttons and keys"), read from
// the declarations the views draw and the keyboard reads (decision 253.48).

/// A key a card shows or reads, with what it does there.
private struct Binding {
  var card: String
  /// A letter or digit, or a key's mark such as "⏎" or "⌫".
  var key: String
  var action: String
}

/// A card's keys and its filled button.
private struct CardKeys {
  var name: String
  /// The places of the table's rows this card is, such as "the card that asks".
  var places: Set<String> = []
  var bindings: [Binding]
  /// The keycaps of its filled buttons, and what Return does against what the filled button does; empty with none.
  var filled: [(keycap: String?, matchesReturn: Bool)]
}

/// The table's row for a key: its meanings in order, and the place the row gives, nil for every card.
private struct Row {
  var meanings: [String]
  var place: String?
}

/// The page's table, by key: each single letter, and each digit of "1 to 5", with its row.
private func table() throws -> [String: Row] {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  let page = try String(contentsOf: root.appendingPathComponent("docs/design/screens/README.md"), encoding: .utf8)
  let section = try #require(page.components(separatedBy: "A letter has one meaning").last)
  var out: [String: Row] = [:]
  for line in section.split(separator: "\n", omittingEmptySubsequences: false) {
    guard line.hasPrefix("|") else {
      if !out.isEmpty { break }
      continue
    }
    let cells = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    guard cells.count == 2 else { continue }
    let (keys, means) = (cells[0], cells[1])
    // "S | Remove, on the card that asks. In an edge check, Step": one row per sentence, each with its place
    for sentence in means.components(separatedBy: ". ") {
      let parts = sentence.components(separatedBy: ", ")
      let placeIndex = parts.firstIndex { $0.lowercased().hasPrefix("on the ") || $0.lowercased().hasPrefix("in an ") }
      let place = placeIndex.map { placeName(parts[$0]) }
      var meanings = parts.enumerated().filter { $0.offset != placeIndex }.map(\.element)
      meanings = meanings.map { $0.hasPrefix("or ") ? String($0.dropFirst(3)) : $0 }
      if let colon = keys.range(of: " to "), let first = Int(keys[..<colon.lowerBound]),
        let last = Int(keys[colon.upperBound...])
      {
        // "1 to 5 | on the home screen's Details: Notch, Screen corners, …"
        let named = sentence.components(separatedBy: ": ").last?.components(separatedBy: ", ") ?? []
        let scope = sentence.components(separatedBy: ": ").first.map(placeName)
        for (offset, digit) in (first...last).enumerated() where offset < named.count {
          out[String(digit)] = Row(meanings: [named[offset]], place: scope)
        }
        continue
      }
      let letters = keys.components(separatedBy: ", ")
      guard letters.allSatisfy({ $0.count == 1 && $0.first!.isUppercase }) else { continue }
      for (i, letter) in letters.enumerated() {
        // "G, H, D | Gap, Hidden, Doubled, in an edge check": one meaning each
        let row = Row(meanings: letters.count > 1 ? [meanings[i]] : meanings, place: place)
        if out[letter] == nil || place == nil { out[letter] = row } else { out[letter + "@" + place!] = row }
      }
    }
  }
  return out
}

/// A place as a row of the table names it, such as "On the card that asks", without its "on" or "in": "the card that
/// asks".
private func placeName(_ words: String) -> String {
  let lower = words.lowercased()
  return lower.hasPrefix("on ") || lower.hasPrefix("in ") ? String(lower.dropFirst(3)) : lower
}

/// The table's row for `key` on a card that is `places`: the row for its place there, else the row for every card,
/// else the one for another place.
private func row(_ key: String, on places: Set<String>, in table: [String: Row]) -> Row? {
  let rows = table.filter { $0.key == key || $0.key.hasPrefix(key + "@") }.map(\.value)
  return rows.first { $0.place.map(places.contains) == true } ?? rows.first { $0.place == nil } ?? rows.first
}

private let reported = Rect<PanelPixels>(x: 1330, y: 0, width: 370, height: 64)

private func fitSession(replaces: Bool = false) -> FitSession {
  let box = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(reported: reported, start: box, replacesSeed: replaces)
}

private func after(_ keys: [FitKey], from made: FitSession = fitSession()) -> FitSession {
  var s = made
  for k in keys { _ = s.press(k) }
  return s
}

/// A fit card's keys from its hints and its buttons, the filled one, Return's, last (`ActionRow`).
private func fitCard(_ name: String, _ hints: [KeyHint], actions: [KeyHint], places: Set<String> = []) -> CardKeys {
  CardKeys(
    name: name, places: places,
    bindings: (hints + actions).map { Binding(card: name, key: $0.keys, action: $0.action) },
    filled: actions.last.map { [($0.keys, fitKey(for: $0) == .lock)] } ?? [])
}

/// A card drawn from `CardButton`s: each button's key, Return on the filled one, and what the keyboard does for each.
private func buttonCard<A>(
  _ name: String, _ buttons: [CardButton<A>], places: Set<String> = [], meaning: (CardButton<A>) -> String = \.title,
  returnDoes: A?, keyDoes: (String) -> A?
) -> CardKeys {
  let working = buttons.filter(\.works)
  var bindings: [Binding] = []
  for button in working {
    guard let key = button.key, key != "esc" else { continue }
    bindings.append(Binding(card: name, key: key, action: meaning(button)))
    // the keyboard must do what the button does
    if keyDoes(key) != button.action { bindings.append(Binding(card: name, key: key, action: "something else")) }
  }
  let filled = working.filter(\.primary).map { ($0.keycap, returnDoes == $0.action) }
  return CardKeys(name: name, places: places, bindings: bindings, filled: filled)
}

/// Every card of the app this test reads (decision 253.48), with its keys.
@MainActor private func everyCard() -> [CardKeys] {
  var out: [CardKeys] = []
  // the notch fit: each part with its More, both pairs, and the pairs of the screen corners run alone
  var alone = fitSession()
  alone.start(at: .screenCorners)
  let steps: [(String, FitSession)] = [
    ("width", fitSession()), ("depth", after([.down])), ("lower corners", after([.adjust])),
    ("elliptical lower corners", after([.adjust, .toggleCorners])), ("shoulders", after([.adjust, .adjust])),
    ("corner shape", after([.adjust, .adjust, .adjust])), ("top corners", after([.lock])),
    ("bottom corners", after([.lock, .notMeasured])), ("alone, top corners", alone),
    ("alone, bottom corners", after([.lock], from: alone)),
  ]
  for (name, s) in steps {
    guard let card = s.stepCard else { continue }
    out.append(fitCard(name, card.hints + card.more, actions: card.actions))
  }
  for (name, s) in [
    ("save", after([.lock, .lock, .lock])),
    ("replace", after([.lock, .lock, .lock], from: fitSession(replaces: true))),
  ] {
    guard let card = s.saveCard else { continue }
    out.append(fitCard(name, [SaveCardView.finder], actions: card.actions))
  }
  out.append(fitCard("leave without saving", [], actions: FitSession.quitActions, places: ["the card that asks"]))

  // the edge cards, from the fit and from a step, and the one a failed save shows
  let failed = EdgeCase(title: "", tag: "", body: "", note: "", opensDisplaySettings: false)
  for edge in [EdgeCase.noNotch, .holeStated, .noBuiltInDisplay, .scaled, .scaled.pausingFit(), failed] {
    out.append(buttonCard("edge \(edge.tag)", edge.buttons, returnDoes: edge.returnAction, keyDoes: { _ in nil }))
  }

  // home: its steps, each working and dimmed, and every blocked card with and without the hole fit
  let rows = HomeStep.allCases.map { StepRow(step: $0, state: "") }
  let dimmed = HomeStep.allCases.map {
    StepRow(step: $0, state: "", unavailableReason: $0 == .notchOutline ? nil : "no")
  }
  let resumed = HomeStep.allCases.map { StepRow(step: $0, state: "", resumes: $0 == .measure) }
  var homes: [(String, HomeState.Content, Bool)] = [
    ("home", .steps(display(), rows), false), ("home, dimmed", .steps(display(), dimmed), false),
    ("home, measuring", .steps(display(), resumed), false),
  ]
  for edge in [EdgeCase.noNotch, .holeStated, .noBuiltInDisplay, .scaled] {
    homes += [("home \(edge.tag)", .blocked(edge), false), ("home \(edge.tag), hole", .blocked(edge), true)]
  }
  for (name, content, hole) in homes {
    let places: Set<String> = if case .steps = content { ["the home screen's details"] } else { [] }
    out.append(
      buttonCard(
        name, HomeButtons.buttons(content: content, offersHole: hole), places: places,
        meaning: { button in
          if case .run(let step) = button.action { step.title } else { button.title }
        },
        returnDoes: homeKeyAction(keyCode: 36, characters: "\r", content: content, fitsHole: hole),
        keyDoes: { homeKeyAction(keyCode: 0, characters: $0, content: content, fitsHole: hole) }))
  }

  // Results: no file, files, files Start over cannot remove, and the card that asks
  let file = URL(fileURLWithPath: "/Users/someone/seed.json")
  let one = [ResultRow(kind: .seed, file: file, state: "seed")]
  let results: [(String, ResultsState)] = [
    ("results, none", ResultsState(name: "Mac", key: macKey, rows: [], removal: [])),
    ("results", ResultsState(name: "Mac", key: macKey, rows: one, removal: [file])),
    ("results, nothing to remove", ResultsState(name: "Mac", key: macKey, rows: one, removal: [])),
    ("results, asking", ResultsState(name: "Mac", key: macKey, rows: one, removal: [file], asking: true)),
  ]
  for (name, state) in results {
    out.append(
      buttonCard(
        name, state.buttons, places: state.asking ? ["the card that asks"] : [],
        returnDoes: resultsKeyAction(keyCode: 36, characters: "\r", state: state),
        keyDoes: { resultsKeyAction(keyCode: 0, characters: $0, state: state) }))
  }
  out += measureCards()
  out += reportCards()
  out += inspectorCards()
  return out
}

/// The Inspector's card with no profile and with one open (#146): Open, the violet button, on Return.
@MainActor private func inspectorCards() -> [CardKeys] {
  var out: [CardKeys] = []
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("inspector-keys-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: dir) }
  Storage.$rootOverride.withValue(dir) {
    let model = AppModel(readDisplay: { nil }, notifications: NotificationCenter())
    defer { model.close() }
    @MainActor func add(_ name: String) {
      let card = InspectorCardState(model: model)
      out.append(
        buttonCard(
          "inspector, \(name)", card.buttons, returnDoes: card.action(isReturn: true, characters: nil),
          keyDoes: { card.action(isReturn: false, characters: $0) }))
    }
    add("empty")
    model.inspected = try? Profile(
      id: "s",
      key: ProfileKey(
        modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1, displayProduct: 1),
      fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
      contour: [ContourVertex(x: 0, y: 0, sigma: nil), ContourVertex(x: 10, y: 0, sigma: nil)], status: .seed,
      scope: .device)
    add("a profile")
  }
  return out
}

/// The Report's card in each of its faces (#146), its buttons as the view draws them and its keys as the card reads
/// them (`ReportCardState.action`); a report whose range check failed shows every button a report has.
@MainActor private func reportCards() -> [CardKeys] {
  var out: [CardKeys] = []
  func add(_ name: String, _ buttons: [CardButton<ReportAction>]) {
    out.append(
      buttonCard(
        "report, \(name)", buttons, returnDoes: CardButton.action(of: buttons, isReturn: true, characters: nil),
        keyDoes: { CardButton.action(of: buttons, isReturn: false, characters: $0) }))
  }
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("report-keys-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: dir) }
  Storage.$rootOverride.withValue(dir) {
    let model = AppModel(readDisplay: { nil }, notifications: NotificationCenter())
    defer { model.close() }
    add("empty", ReportCardState(model: model).buttons)
    let log = dir.appendingPathComponent("2026-12-19-1.jsonl")
    model.logs = [log]
    model.selected = [log]
    add("not reduced", ReportCardState(model: model).buttons)
    model.reducingSelection = model.selected
    add("reducing", ReportCardState(model: model).buttons)
    model.reducingSelection = nil
    model.reductions[model.selected] = SelectionReduction(
      stamps: [AppModel.stamp(log)], outcome: .failed("line 1: not a trial line"))
    add("not reducible", ReportCardState(model: model).buttons)
  }
  let range = ReportDigest(
    status: .seed, eligible: .seed, caps: [], checks: [CheckFact(name: "range", passed: false, detail: "")],
    width: nil, centre: nil, centredP: 1, centringTested: false, kind: .notch, bounds: [], vernier: [],
    matching: MatchingCalibration(offset: 0, gain: 1, maxBias: 0), stripeOrder: "", outOfRange: [])
  let export = CardButton(ButtonName.exportLogs.title, key: "L", action: ReportAction.exportLogs)
  add("report", ReportCardState.reportButtons(range, hasProfile: true, exportLogs: export))
  return out
}

/// The Measure card in each of its states (#254), its buttons as the view draws them and its keys as the card reads
/// them (`MeasureCardState.action`).
@MainActor private func measureCards() -> [CardKeys] {
  var out: [CardKeys] = []
  func add(_ name: String, _ card: MeasureCardState) {
    out.append(
      buttonCard(
        "measure, \(name)", card.allButtons, returnDoes: card.action(isReturn: true, characters: nil),
        keyDoes: { card.action(isReturn: false, characters: $0) }))
  }
  let dir = FileManager.default.temporaryDirectory.appendingPathComponent("keys-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: dir) }
  Storage.$rootOverride.withValue(dir) {
    let suite = "NotchedAppTests.keys.\(UUID().uuidString)"
    guard let defaults = UserDefaults(suiteName: suite) else { return }
    defer { defaults.removePersistentDomain(forName: suite) }
    let key = ProfileKey(
      modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1, displayProduct: 1)
    let space = LinearDisplaySpace(screen: CGColorSpace(name: CGColorSpace.displayP3)!, name: "Color LCD")
    func reading(_ framebuffer: (Int, Int)) -> BuiltInReading {
      BuiltInReading(
        facts: DisplayFacts(
          displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in", key: key,
          fingerprint: Fingerprint(reportedNotch: Rect(x: 663.5, y: 0, width: 185, height: 32), scale: 2),
          geometry: DisplayGeometry(
            panelWidth: 3024, panelHeight: 1964, framebufferWidth: framebuffer.0, framebufferHeight: framebuffer.1,
            pointWidth: 1512, pointHeight: 982, globalOrigin: Point(x: 0, y: 0))),
        screen: NSScreen.screens.first, space: space)
    }
    // a made-up display at its default size, so the check passes whatever display this Mac has
    let holding = AppModel(
      defaults: defaults, readDisplay: { reading((3024, 1964)) }, notifications: NotificationCenter(),
      checkMinimum: .zero, checkWait: { _ in })
    defer { holding.close() }
    // the check lands on the main actor once the run loop turns
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    add("no outline", MeasureCardState(model: holding))
    add("no outline, details", MeasureCardState(model: holding, details: .rows))
    add("more", MeasureCardState(model: holding, more: true))
    let log = dir.appendingPathComponent("2026-12-27-1.jsonl")
    holding.seed = try? Profile(
      id: "s", key: key, fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
      contour: [ContourVertex(x: 0, y: 0, sigma: nil), ContourVertex(x: 10, y: 0, sigma: nil)], status: .seed,
      scope: .device,
      measurements: [Measurement(method: .handFit, version: "0.1.0", date: "2026-12-31", contributor: "t")])
    holding.carryOn = .offered(url: log, block: 3, blocks: 8, answers: 10, total: 80)
    add("carry on", MeasureCardState(model: holding))
    holding.carryOn = .none
    add("ready", MeasureCardState(model: holding))
    add("ready, details", MeasureCardState(model: holding, details: .rows))
    add("facts", MeasureCardState(model: holding, details: .facts))
    holding.activity = .betweenBlocks(next: 2)
    add("between blocks", MeasureCardState(model: holding))
    holding.displayChange = .gone
    add("between blocks, display gone", MeasureCardState(model: holding))
    holding.displayChange = nil
    holding.displayBack = true
    add("between blocks, display back", MeasureCardState(model: holding))
    holding.activity = .idle
    let wrong = AppModel(
      defaults: defaults, readDisplay: { reading((3456, 2234)) }, notifications: NotificationCenter(),
      checkMinimum: .zero, checkWait: { _ in })
    defer { wrong.close() }
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
    add("display problem", MeasureCardState(model: wrong, reduceMotion: true))
  }
  return out
}

@Suite struct KeyTableTests {
  /// The Measure card's letters are the table's: C is Check again, R Start over, Backspace Back, and Return the filled
  /// button, in every state that shows them.
  @Test(.enabled(if: !NSScreen.screens.isEmpty, "a ready display needs a screen"))
  @MainActor func theMeasureCardsLettersAreTheTables() throws {
    let cards = measureCards()
    #expect(cards.count == 11)
    let keys = Set(cards.flatMap { $0.bindings.map { "\($0.key) \($0.action)" } })
    #expect(keys == ["C Check again", "R Start over", "⌫ Back"], "\(keys.sorted())")
    #expect(cards.filter { !$0.filled.isEmpty }.count >= 8, "most states have a filled button on Return")
  }

  @Test @MainActor func everyCardOfTheAppFollowsThePagesTable() throws {
    let table = try table()
    // the table as this test reads it
    #expect(table["R"]?.meanings == ["Start over", "Fit again"] && table["R"]?.place == nil)
    #expect(table["F"]?.meanings == ["Finder"] && table["A"]?.meanings == ["Adjust"])
    #expect(table["S"]?.meanings == ["Remove"] && table["S"]?.place == "the card that asks")
    #expect(table["S@an edge check"]?.meanings == ["Step"] && table["H"]?.place == "an edge check")
    #expect(table["5"]?.meanings == ["Results"] && table["3"]?.place == "the home screen's details")

    let cards = everyCard()
    #expect(cards.count > 30)
    #expect(cards.filter { $0.name.hasPrefix("report, ") }.count == 5, "the Report's five faces")
    #expect(cards.filter { $0.name.hasPrefix("inspector, ") }.map(\.filled.count) == [1, 1], "Open on each")
    // the meanings each letter has outside the places the table gives it, across the app
    var elsewhere: [String: Set<String>] = [:]
    for card in cards {
      #expect(card.filled.count <= 1, "\(card.name) has \(card.filled.count) filled buttons")
      for filled in card.filled {
        #expect(filled.keycap == "⏎", "\(card.name): the filled button shows \(filled.keycap ?? "no keycap")")
        #expect(filled.matchesReturn, "\(card.name): Return does not press the filled button")
      }
      for binding in card.bindings {
        let action = binding.action.lowercased()
        if binding.key == "⌫" { #expect(action.hasPrefix("back"), "\(card.name): ⌫ means \(binding.action)") }
        guard binding.key.count == 1, let first = binding.key.first, first.isLetter || first.isNumber else { continue }
        let row = row(binding.key.uppercased(), on: card.places, in: table)
        if let row, row.place == nil || card.places.contains(row.place!) {
          // a key the table gives here: it means that
          #expect(
            row.meanings.contains { action.contains($0.lowercased()) },
            "\(card.name): \(binding.key) means \(binding.action), not \(row.meanings.joined(separator: " or "))")
        } else if first.isLetter {
          elsewhere[binding.key.uppercased(), default: []].insert(String(action.split(separator: " ").first ?? ""))
        }
      }
    }
    for (letter, meanings) in elsewhere { #expect(meanings.count == 1, "\(letter) means \(meanings.sorted())") }
  }
}
