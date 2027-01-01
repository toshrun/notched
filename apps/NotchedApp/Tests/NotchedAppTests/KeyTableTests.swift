import Foundation
import NotchFitCore
import NotchedCore
import Testing

@testable import NotchFit
@testable import NotchedApp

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
  return out
}

@Suite struct KeyTableTests {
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
