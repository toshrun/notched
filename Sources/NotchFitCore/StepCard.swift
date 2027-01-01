// What each card of a notch fit says: the three steps, Notch, Screen corners and Save, from the session, so the window
// only lays them out. Every word is the drawings' (docs/design/screens), as docs/autobuild/decisions/253.md records.
import Foundation
import NotchedCore

/// The three steps of a whole notch fit.
public enum FitStep: Int, CaseIterable, Sendable {
  /// The width, lower corners, shoulders and corner shape.
  case notch
  /// The top and bottom pairs of screen corners.
  case screenCorners
  /// The values, and the one press that writes the file.
  case save

  public var title: String {
    switch self {
    case .notch: "Notch"
    case .screenCorners: "Screen corners"
    case .save: "Save"
    }
  }
}

/// The colour a part is drawn in, beside its word.
public enum PartColour: CaseIterable, Hashable, Sendable {
  /// Yellow: the notch, its box, the fitted line.
  case notch
  /// Cyan: the lower corners, and their shape.
  case lowerCorners
  /// Pink: the shoulders.
  case shoulders
  /// Violet: the screen corners.
  case screenCorners
}

/// What a step card's preview shows.
public enum StepPreview: Equatable, Sendable {
  /// The notch's outline, each part in its colour.
  case notch
  /// The left corner of a pair of screen corners; the right one is its mirror.
  case screenCorner(ScreenCornerPair)
}

/// The card of a part of the Notch step, or of a pair of screen corners.
public struct StepCard: Equatable, Sendable {
  /// The step row: Notch, Screen corners, Save, or Screen corners and Save for the screen corners run alone.
  public var steps: [StageStep]
  /// What the keys move, such as "Notch width".
  public var label: String
  public var colour: PartColour
  /// Its value with the unit, such as "370px".
  public var value: String
  /// The keys under the value, each with what it does.
  public var hints: [KeyHint]
  /// The keys behind More, closed at first.
  public var more: [KeyHint]
  /// The buttons, the filled one, Return's, last.
  public var actions: [KeyHint]
  public var preview: StepPreview

  /// The words a person reads to act (decision 253.18): the label, the hints and the buttons. The step row, the
  /// value, the keycaps and More are not counted.
  public var words: Int { countWords([label] + hints.map(\.action) + actions.map(\.action)) }
}

/// One value of the Save card.
public struct SaveRow: Equatable, Sendable {
  public var label: String
  public var value: String
  public var colour: PartColour

  public init(label: String, value: String, colour: PartColour) {
    self.label = label
    self.value = value
    self.colour = colour
  }
}

/// The Save card of a whole notch fit: the values, and the press that writes the file.
public struct SaveCard: Equatable, Sendable {
  public var steps: [StageStep]
  public var title: String
  /// What the file is, beside the title.
  public var chip: String
  public var rows: [SaveRow]
  /// What saving replaces, or nil when nothing is saved yet.
  public var note: String?
  /// The lines behind Details, closed at first. The window adds the file's path and Finder.
  public var details: [String]
  /// The buttons, the filled one, Return's, last.
  public var actions: [KeyHint]

  /// The words a person reads to act (decision 253.18): the title, the chip, the row labels, the note and the buttons.
  /// The step row, the values, the keycaps and Details are not counted.
  public var words: Int {
    countWords([title, chip] + rows.map(\.label) + [note ?? ""] + actions.map(\.action))
  }
}

/// The runs of letters in `texts`; a single letter is a word too.
func countWords(_ texts: [String]) -> Int {
  texts.reduce(0) { count, text in
    var n = 0
    var inWord = false
    for c in text {
      if c.isLetter {
        if !inWord { n += 1 }
        inWord = true
      } else {
        inWord = false
      }
    }
    return count + n
  }
}

private func px(_ v: Double) -> String { "\(Int(v))px" }

extension FitSession {
  /// The step the session is in, or nil for a hole fit.
  public var fitStep: FitStep? {
    guard kind == .notch else { return nil }
    switch stage {
    case .screenCorners: return .screenCorners
    case .review: return .save
    default: return .notch
    }
  }

  /// The step row of a notch fit: Notch, Screen corners and Save, or Screen corners and Save for the run alone. Empty
  /// for a hole fit.
  public var steps: [StageStep] {
    guard let current = fitStep else { return [] }
    let all = screenCornersAlone ? [FitStep.screenCorners, .save] : FitStep.allCases
    return all.enumerated().map { index, step in
      StageStep(
        number: index + 1, title: step.title,
        state: step.rawValue < current.rawValue ? .done : (step == current ? .current : .upcoming))
    }
  }

  /// The card of the part or pair the keys move, or nil on Save and for a hole fit.
  public var stepCard: StepCard? {
    guard kind == .notch else { return nil }
    let back = KeyHint(keys: "⌫", action: "Back")
    let next = KeyHint(keys: "⏎", action: "Next")
    let shift = KeyHint(keys: "⇧", action: "larger steps")
    let blink = KeyHint(keys: "B", action: "blink")
    let startOver = KeyHint(keys: "R", action: "start over")
    let f = fit
    func part(_ label: String, _ colour: PartColour, _ value: String, _ hints: [KeyHint], more: [KeyHint]) -> StepCard {
      StepCard(
        steps: steps, label: label, colour: colour, value: value, hints: hints,
        more: more + [shift, adjust, blink, startOver], actions: [back, next], preview: .notch)
    }
    let widthHints = [KeyHint(keys: "→", action: "wider"), KeyHint(keys: "←", action: "narrower")]
    let depthHints = [KeyHint(keys: "↓", action: "deeper"), KeyHint(keys: "↑", action: "shallower")]
    let hole = KeyHint(keys: "H", action: "hole")
    switch stage {
    case .box where target == .depth:
      return part("Notch depth", .notch, px(f.depth), depthHints, more: widthHints + [hole])
    case .box:
      return part("Notch width", .notch, px(f.width), widthHints, more: depthHints + [hole])
    case .corners where f.circular:
      return part(
        "Lower corners", .lowerCorners, px(f.cornerX),
        [KeyHint(keys: "→", action: "larger"), KeyHint(keys: "←", action: "smaller")],
        more: [KeyHint(keys: "E", action: "circular or elliptical")])
    case .corners:
      return part(
        "Lower corners", .lowerCorners, "\(Int(f.cornerX)) × \(Int(f.cornerY))px",
        [
          KeyHint(keys: "→", action: "wider"), KeyHint(keys: "←", action: "narrower"),
          KeyHint(keys: "↓", action: "taller"), KeyHint(keys: "↑", action: "shorter"),
        ],
        more: [KeyHint(keys: "E", action: "circular or elliptical")])
    case .shoulders:
      return part(
        "Shoulders", .shoulders, px(f.shoulder),
        [KeyHint(keys: "→", action: "larger"), KeyHint(keys: "←", action: "smaller")], more: [])
    case .detail:
      return part(
        "Corner shape", .lowerCorners, String(format: "%.1f", f.exponent),
        [KeyHint(keys: "→", action: "squarer"), KeyHint(keys: "←", action: "rounder")], more: [])
    case .screenCorners:
      let pair = activeScreenCornerPair
      // run alone, Back does nothing on the first rounded pair, so its button shows only after it
      let backWorks = !screenCornersAlone || roundedScreenCornerPair(before: pair) != nil
      return StepCard(
        steps: steps, label: pair.name, colour: .screenCorners, value: "R \(screenCornerPair(pair).radius)px",
        hints: [
          KeyHint(keys: "→", action: "until the whole line shows"), KeyHint(keys: "←", action: "if there is a gap"),
        ],
        more: [
          KeyHint(keys: "⇧", action: "smaller steps"), KeyHint(keys: "U", action: "leave out"), startOver,
        ],
        actions: backWorks ? [back, next] : [next], preview: .screenCorner(pair))
    case .review, .place, .size:
      return nil
    }
  }

  /// More's line for A: the part it opens from this one.
  private var adjust: KeyHint {
    let names: [Stage: String] = [
      .box: "notch width", .corners: "lower corners", .shoulders: "shoulders", .detail: "corner shape",
    ]
    let parts = notchParts
    let i = parts.firstIndex(of: stage) ?? 0
    return KeyHint(keys: "A", action: "adjust \(names[parts[(i + 1) % parts.count]] ?? "")")
  }

  /// The Save card of a whole notch fit, or nil anywhere else: a hole fit's and the screen corners run alone's Review
  /// keep their own card.
  public var saveCard: SaveCard? {
    guard kind == .notch, stage == .review, !screenCornersAlone else { return nil }
    let f = fit
    // a value filled in from another profile and never confirmed says so; the corner shape has no row and is the lower
    // corners' squareness, so it marks theirs (decision 253.49)
    func marked(_ value: String, _ parts: Set<Stage>) -> String {
      filledParts.isDisjoint(with: parts) ? value : "\(value) · filled in"
    }
    var rows = [
      SaveRow(label: "Notch", value: marked("\(Int(f.width)) × \(Int(f.depth))px", [.box]), colour: .notch),
      SaveRow(
        label: "Lower corners",
        value: marked(f.circular ? px(f.cornerX) : "\(Int(f.cornerX)) × \(Int(f.cornerY))px", [.corners, .detail]),
        colour: .lowerCorners),
      SaveRow(label: "Shoulders", value: marked(px(f.shoulder), [.shoulders]), colour: .shoulders),
    ]
    rows += ScreenCornerPair.allCases.map { pair in
      let value =
        switch screenCornerState(pair) {
        case .square: "Square"
        case .fitted, .fromMacOS: "R \(screenCornerPair(pair).radius)px"
        default: "Not measured"
        }
      return SaveRow(label: pair.name, value: value, colour: .screenCorners)
    }
    return SaveCard(
      steps: steps, title: "Review", chip: "Hand fit", rows: rows,
      note: replacesSeed ? "Replaces the saved fit." : nil, details: saveDetails,
      actions: [
        KeyHint(keys: "R", action: "Start over"), KeyHint(keys: "⌫", action: "Back"),
        KeyHint(keys: "⏎", action: replacesSeed ? "Replace" : "Save"),
      ])
  }

  /// The lines behind the Save card's Details: where the fit started, what macOS reports, and what the file is.
  private var saveDetails: [String] {
    let start =
      if startedFromSeed {
        "Started from the saved fit."
      } else if let publishedStart {
        "Started from the published profile \(publishedStart)."
      } else if startedFromOutline {
        "Started from the outline macOS reports."
      } else {
        "Started from the box macOS reports."
      }
    var lines = [start]
    if let filled = filledLine { lines.append(filled) }
    if startedApart { lines.append("Left and right differed: both opened at their mean.") }
    // an unread seed that still gave a mirrored fit is this start; one that gave none left the start to what follows it
    if seedUnread {
      lines.append(
        startedFromSeed
          ? "The saved fit has its sides apart and could not be read: this start is mirrored."
          : "The saved fit could not be read.")
    }
    lines += [
      "Corner shape \(String(format: "%.1f", fit.exponent)).",
      "macOS reports \(px(reported.width)) wide, \(Int(reported.minX)) to \(Int(reported.maxX)).",
    ]
    lines += ScreenCornerPair.allCases.compactMap(screenCornerSavedApartLine)
    if replacesSeed { lines.append("The saved fit is kept as the previous file.") }
    lines.append(reviewStatusLine)
    return lines
  }

  /// Save's Details line for the parts filled in from another profile that nobody confirmed (`filledParts`), naming
  /// where they came from; nil when there are none.
  private var filledLine: String? {
    let names: [Stage: String] = [
      .box: "notch width and depth", .corners: "lower corners", .shoulders: "shoulders", .detail: "corner shape",
    ]
    let parts = notchParts.filter(filledParts.contains).compactMap { names[$0] }
    guard let last = parts.last else { return nil }
    let list = parts.count == 1 ? last : "\(parts.dropLast().joined(separator: ", ")) and \(last)"
    let source =
      if let publishedStart {
        "from the published profile \(publishedStart)"
      } else if case .nearestPanel(let id) = filledFrom {
        "from \(id), the published profile of the nearest panel"
      } else {
        "when the saved fit was made"
      }
    return "Filled in \(source), and never adjusted: \(list)."
  }
}
