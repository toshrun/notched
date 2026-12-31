// What the HUD says: every string, from the session, so the window only lays it out.
import Foundation
import NotchedCore

/// One step in the stage strip.
public struct StageStep: Equatable, Sendable {
  public enum State: Equatable, Sendable { case done, current, upcoming }
  public var number: Int
  public var title: String
  public var state: State

  public init(number: Int, title: String, state: State) {
    self.number = number
    self.title = title
    self.state = state
  }
}

/// A key and what it does.
public struct KeyHint: Equatable, Sendable {
  public var keys: String
  public var action: String

  public init(keys: String, action: String) {
    self.keys = keys
    self.action = action
  }
}

/// A value shown beside the target: the other one in the stage, or the corner mode.
public struct HUDChip: Equatable, Sendable {
  public var title: String
  public var selected: Bool

  public init(title: String, selected: Bool) {
    self.title = title
    self.selected = selected
  }
}

/// The HUD of a fitting stage.
public struct HUDContent: Equatable, Sendable {
  public var stages: [StageStep]
  /// What the next key moves, such as "Width, both sides".
  public var target: String
  /// The target's value in panel px, such as "370 px".
  public var value: String
  public var detail: String
  public var chips: [HUDChip]
  /// How far one key press moves it.
  public var step: String
  public var pointerHint: String
  public var keys: [KeyHint]
  /// One sentence saying what a correct fit looks like in this stage.
  public var goal: String
  /// One line per misfit, saying which key fixes it. Empty on Review, which fits nothing.
  public var misfits: [String]
  /// What a hand fit is worth: set on the Review stage, where saving happens, and empty elsewhere.
  public var caption: String
  /// A question the user must answer with a key, or nil.
  public var notice: String?
  /// What to do when it goes wrong, or nil.
  public var help: String?
  /// The two pairs of screen corners and how each stands; empty outside the Screen corners stage.
  public var cornerChips: [CornerChip] = []
  /// The magnified left corner of the active pair; nil outside the Screen corners stage.
  public var inset: ScreenCornerInset?
  /// Which pair is fitted and its place among the rounded ones, such as "Top corners, 1 of 2"; empty outside the
  /// Screen corners stage.
  public var cornerTitle = ""
  /// The buttons on their own row, bottom right, the rightmost last.
  public var actions: [KeyHint] = FitSession.actions
}

/// The caption the Review stage carries.
public let trustCaption = "hand fit, saves as a seed, below measured"

private func px(_ v: Double) -> String { "\(Int(v)) px" }

private func squareness(_ e: Double) -> String { String(format: "%.1f", e) }

extension FitSession {
  /// The controls every stage and the check carry: Start over (R) and Home (Esc, which asks first). Home leaves the
  /// step for the home screen; ⌘Q and the app menu quit the app.
  public static let actions = [KeyHint(keys: "R", action: "Start over"), KeyHint(keys: "esc", action: "Home")]

  /// The card Esc opens before leaving: its question, and its buttons with their keys, the primary rightmost.
  public static let quitQuestion = "Leave without saving?"
  public static let quitNote = "Nothing is saved. A seed or hole file already saved stays as it is."
  public static let quitActions = [
    KeyHint(keys: "R", action: "Start over"), KeyHint(keys: "esc", action: "Home"),
    KeyHint(keys: "⏎", action: "Keep fitting"),
  ]

  public var hud: HUDContent {
    // the screen corners run alone are two steps: their own and the Review
    let sequence = screenCornersAlone ? [Stage.screenCorners, .review] : Stage.sequence(for: kind)
    // Detail is not a step: its strip shows the Review as current
    let position = sequence.firstIndex(of: stage) ?? sequence.firstIndex(of: .review) ?? 0
    let stages = sequence.enumerated().map { index, s in
      StageStep(
        number: index + 1, title: s.title,
        state: index < position ? .done : (index == position ? .current : .upcoming))
    }
    var content = HUDContent(
      stages: stages, target: "", value: "", detail: "", chips: [], step: "1 px", pointerHint: "", keys: [],
      goal: "", misfits: [], caption: stage == .review && !screenCornersAlone ? trustCaption : "", notice: nil)
    if kind == .hole { return holeHUD(content) }
    let f = fit
    let apart = f.sides == .apart
    let own = f.values(of: side)
    let sideName = side == .left ? "left side" : "right side"
    switch stage {
    case .box:
      content.keys = [
        KeyHint(keys: "← →", action: apart ? "edge left / right" : "narrow / widen"),
        KeyHint(keys: "↑ ↓", action: "shallower / deeper"),
        KeyHint(keys: "⇧", action: "4 px"), KeyHint(keys: "⏎", action: "lock"), KeyHint(keys: "⌫", action: "reset"),
        KeyHint(keys: "B", action: "blink"),
      ]
      content.goal = "Goal: every yellow mark visible and touching the black notch."
      let out = side == .left ? "←" : "→"
      let `in` = side == .left ? "→" : "←"
      content.misfits =
        (apart
          ? [
            "A mark disappears at the \(sideName)'s edge: move it out (\(out)).",
            "A gap between mark and black at the \(sideName)'s edge: move it in (\(`in`)).",
          ]
          : [
            "A mark disappears: widen (→).",
            "A gap between mark and black: narrow (←).",
          ])
        + [
          "A mark under the notch disappears: deeper (↓).",
          "A gap under the black: shallower (↑).",
        ]
      if target == .depth {
        content.target = "Depth"
        content.value = px(f.depth)
        content.detail = "reported \(px(reported.maxY)) · width \(px(f.width))"
        content.pointerHint = "Pointer near the bottom · drag sets the depth, keys refine"
        content.chips = [
          HUDChip(title: "Width \(px(f.width))", selected: false), HUDChip(title: "Depth", selected: true),
        ]
      } else if apart {
        content.target = "Width, \(sideName)"
        content.value = px(f.width)
        content.detail =
          "edges \(Int(f.left)) and \(Int(f.right)) · the \(sideName)'s edge moves · started at \(px(start.width)), \(Int(start.left)) to \(Int(start.right))"
        content.pointerHint = "Pointer near a side · drag sets that side's edge, keys refine"
        content.chips = [
          HUDChip(title: "Width", selected: true), HUDChip(title: "Depth \(px(f.depth))", selected: false),
        ]
      } else {
        content.target = "Width, both sides"
        content.value = px(f.width)
        content.detail =
          f.width == start.width && f.left == start.left && !seedUnread
          ? "start: \(startedFromSeed ? "the saved seed" : (startedFromOutline ? "the display outline macOS reports" : "reported width, recentred")) · edges \(Int(f.left)) and \(Int(f.right))"
          : "edges \(Int(f.left)) and \(Int(f.right)) · started at \(px(start.width)), \(Int(start.left)) to \(Int(start.right))"
        content.step = "1 px a side"
        content.pointerHint = "Pointer near a side · drag sets the width, keys refine"
        content.chips = [
          HUDChip(title: "Width", selected: true), HUDChip(title: "Depth \(px(f.depth))", selected: false),
        ]
      }
    case .corners:
      content.keys = [
        KeyHint(keys: "← →", action: f.circular ? "smaller / larger" : "narrower / wider"),
        KeyHint(keys: "↑ ↓", action: f.circular ? "smaller / larger" : "shorter / taller"),
        KeyHint(keys: "E", action: f.circular ? "elliptical" : "circular"), KeyHint(keys: "⇧", action: "4 px"),
        KeyHint(keys: "⏎", action: "lock"), KeyHint(keys: "⌫", action: "back"), KeyHint(keys: "B", action: "blink"),
      ]
      content.goal = "Goal: every yellow mark visible and touching the black round each lower corner."
      content.misfits =
        f.circular
        ? [
          "A mark disappears in the corner: smaller radius (← or ↑).",
          "A gap between mark and black in the corner: larger radius (→ or ↓).",
        ]
        : [
          "A mark disappears in the corner: narrower (←) or shorter (↑).",
          "A gap between mark and black in the corner: wider (→) or taller (↓).",
        ]
      content.target = apart ? "Lower corner, \(sideName)" : "Lower corners, both"
      content.value = "\(Int(own.cornerX)) × \(Int(own.cornerY)) px"
      content.detail = f.circular ? "circular · radius x and y linked" : "elliptical · radius x and y apart"
      content.pointerHint = "Pointer inside a lower corner · drag sets the radius, keys refine"
      content.chips = [
        HUDChip(title: "Circular", selected: f.circular), HUDChip(title: "Elliptical", selected: !f.circular),
      ]
    case .shoulders:
      content.keys = [
        KeyHint(keys: "← →", action: "smaller / larger"), KeyHint(keys: "⇧", action: "4 px"),
        KeyHint(keys: "⏎", action: "lock"), KeyHint(keys: "⌫", action: "back"), KeyHint(keys: "B", action: "blink"),
      ]
      content.goal = "Goal: every yellow mark visible and touching the black where the notch meets the top edge."
      content.misfits = [
        "A mark disappears near the top: larger radius (→).",
        "A gap between mark and black near the top: smaller radius (←).",
      ]
      content.target = apart ? "Shoulder, \(sideName)" : "Shoulders, both"
      content.value = px(own.shoulder)
      content.detail =
        own.shoulder == 0
        ? "minimum, 0 px · the side runs straight to the top edge"
        : "\(shoulderKind) · minimum 0 px, maximum \(px(f.maximumShoulder(of: side)))"
      content.pointerHint = "Pointer beside the top of a side · drag sets the radius, keys refine"
      content.chips = [HUDChip(title: shoulderKind.prefix(1).uppercased() + shoulderKind.dropFirst(), selected: true)]
    case .screenCorners:
      screenCornersHUD(&content)
    case .review where screenCornersAlone:
      content.target = "Review"
      content.goal = Self.screenCornersAloneGoal
      content.keys = [KeyHint(keys: "⏎", action: "save"), KeyHint(keys: "⌫", action: "back")]
    case .review:
      content.target = "Review"
      content.goal = "Goal: the values match the fit you saw; then save."
      content.keys =
        [KeyHint(keys: "⏎", action: "save")]
        + (startedFromOutline ? [] : [KeyHint(keys: "D", action: Self.squarerCornersControl.lowercased())])
        + [KeyHint(keys: "⌫", action: "back")]
    case .place, .size:
      break
    case .detail:
      content.target = "Corner squareness, both"
      content.value = squareness(f.exponent)
      content.detail =
        f.exponent == HandFit.roundExponent ? "round, as a circle or ellipse" : "squarer corners, the same radii"
      content.goal = "Goal: every yellow mark visible and touching the black round each corner, between the radii."
      content.misfits = [
        "A mark disappears at the corner's diagonal: squarer (→).",
        "A gap between mark and black at the corner's diagonal: rounder (←).",
      ]
      content.step = "0.1"
      content.pointerHint = "Keys only · makes the corners meet the sides and the bottom more squarely"
      content.chips = [HUDChip(title: "Squareness", selected: true)]
      content.keys = [
        KeyHint(keys: "← →", action: "rounder / squarer"), KeyHint(keys: "⇧", action: "0.5"),
        KeyHint(keys: "⏎", action: "review"),
        KeyHint(keys: "⌫", action: "review"), KeyHint(keys: "B", action: "blink"),
      ]
    }
    if stage == .box {
      content.keys.append(KeyHint(keys: "H", action: "hole"))
      if seedUnread {
        content.detail += " · the saved seed has its sides apart and could not be rebuilt: this start is mirrored"
      }
    }
    if [.box, .corners, .shoulders].contains(stage) {
      if apart {
        content.keys += [KeyHint(keys: "S", action: "mirror"), KeyHint(keys: "⇥", action: "other side")]
        content.chips += [
          HUDChip(title: "Left side", selected: side == .left), HUDChip(title: "Right side", selected: side == .right),
        ]
      } else {
        content.keys.append(KeyHint(keys: "S", action: "sides apart"))
      }
    }
    if confirmingNotMeasured {
      content.notice = Self.notMeasuredQuestion + " U or ⏎ leaves them · any other key keeps fitting"
    } else if confirmingReplace {
      content.notice =
        "A seed for this display is saved. ⏎ again replaces it; the old one is kept as the previous seed."
    }
    return content
  }
}

extension FitSession {
  /// The question asked on a pair of screen corners: after U, and after Return on a pair never moved from a typical
  /// shape.
  public static let notMeasuredQuestion = "Leave these corners unmeasured?"

  /// The label of Review's optional control that opens Detail, keyed D.
  public static let squarerCornersControl = "Squarer corners (optional)"

  /// What to do in the Screen corners stage.
  public static let screenCornersGoal =
    "Goal: round each pair of screen corners to the bezel. → until both yellow lines follow the bezel all the way round; a line vanishes: ← back. Return: next pair."

  /// What to do when a line looks wrong.
  public static let screenCornersHelp =
    "A cut-off line: → once more. A line looks off the glass at either end: ← one step."

  /// The stage's detail for a pair the saved seed stated apart, not yet moved.
  public static let savedApartDetail = "saved apart, opened at their mean"

  /// The HUD of the Screen corners stage.
  fileprivate func screenCornersHUD(_ content: inout HUDContent) {
    let pair = activeScreenCornerPair
    let p = screenCornerPair(pair)
    content.target = "Screen corners"
    content.step = "\(Self.screenCornerStep(shift: false)) px"
    content.goal = Self.screenCornersGoal
    content.help = Self.screenCornersHelp
    // run alone, Backspace does nothing on the first rounded pair, so its keycap shows only after it
    let backWorks = !screenCornersAlone || roundedScreenCornerPair(before: pair) != nil
    var keys: [KeyHint] = [
      KeyHint(keys: "← →", action: "outward / inward"),
      KeyHint(keys: "⇧", action: "\(Self.screenCornerStep(shift: true)) px"),
      KeyHint(keys: "⏎", action: "next pair"),
    ]
    if backWorks { keys.append(KeyHint(keys: "⌫", action: "back")) }
    keys.append(KeyHint(keys: "U", action: "unmeasured"))
    content.keys = keys
    content.pointerHint = "Keys only · the lines follow the corners' own shape"
    content.value = hasScreenOutline ? screenCornerValue(pair) : "R \(p.radius) px"
    content.detail = screenCornerDetail(p)
    content.cornerChips = cornerChips
    content.inset = screenCornerInset
    content.cornerTitle = screenCornerTitle
  }

  /// The detail under the active pair's value: where it started, and how far it moved from what macOS reports.
  private func screenCornerDetail(_ p: ScreenCornerPairFit) -> String {
    guard case .reported(let start) = p.start else { return "" }
    let moved = p.radius != Int(start.radius)
    if !moved, screenCornerSavedApartLine(p.pair) != nil { return Self.savedApartDetail }
    let n = String(format: "%g", start.exponent)
    if case .reported(let from)? = outlineStart(p.pair), from.curve == start.curve {
      let offset = p.radius - Int(from.radius)
      return offset == 0
        ? "on the outline macOS reports" : "\(String(format: "%+d", offset)) px from the outline macOS reports"
    }
    return p.saved.isEmpty ? "from a typical shape, n \(n)" : "from the saved seed, n \(n)"
  }

  /// The HUD while a hole is fitted: Place, Size, and Review.
  fileprivate func holeHUD(_ base: HUDContent) -> HUDContent {
    var content = base
    let h = hole
    let r = min(h.width, h.height) / 2
    let shape =
      h.width == h.height
      ? "circle, radius \(px(r))" : "stadium, radius \(px(r)), straight \(px(abs(h.width - h.height)))"
    switch stage {
    case .place:
      content.target = "Position"
      content.value = "x \(Int(h.left)) · y \(Int(h.top))"
      content.detail = "box x \(Int(h.left)) to \(Int(h.right)) · y \(Int(h.top)) to \(Int(h.bottom)) · \(shape)"
      content.pointerHint = "Pointer on or near the hole · drag moves it, keys refine"
      content.chips = [
        HUDChip(title: "Place", selected: true),
        HUDChip(title: "Size \(Int(h.width)) × \(Int(h.height))", selected: false),
      ]
      content.goal = "Goal: every yellow mark visible and touching the black hole."
      content.misfits = [
        "Marks disappear on one side and a gap opens on the other: move towards the side that disappears (← → ↑ ↓).",
        "Marks disappear all round or a gap all round: go to Size (⏎).",
      ]
      content.keys = [
        KeyHint(keys: "← → ↑ ↓", action: "move left / right / up / down"), KeyHint(keys: "⇧", action: "4 px"),
        KeyHint(keys: "⏎", action: "lock"),
        KeyHint(keys: "⌫", action: "reset"),
      ]
      // H switches to the notch fit, which a hole-only session has none of
      if !holeOnly { content.keys.append(KeyHint(keys: "H", action: "notch")) }
      content.keys.append(KeyHint(keys: "B", action: "blink"))
    case .size:
      let height = holeTarget == .edge(.bottom)
      content.target = height ? "Height" : "Width"
      content.value = "\(Int(h.width)) × \(Int(h.height)) px"
      content.detail = shape
      content.pointerHint = "Pointer near an edge · drag sets that edge, keys refine"
      content.goal = "Goal: every yellow mark visible and touching the black hole, all round."
      content.misfits = [
        "A mark disappears: widen (→) or heighten (↓).",
        "A gap between mark and black: narrow (←) or shorten (↑).",
      ]
      content.chips = [
        HUDChip(title: "Circle", selected: h.circle), HUDChip(title: "Stadium", selected: !h.circle),
      ]
      content.keys = [
        KeyHint(keys: "← →", action: "narrow / widen"), KeyHint(keys: "↑ ↓", action: "shorten / heighten"),
        KeyHint(keys: "E", action: h.circle ? "stadium" : "circle"), KeyHint(keys: "⇧", action: "4 px"),
        KeyHint(keys: "⏎", action: "lock"), KeyHint(keys: "⌫", action: "back"), KeyHint(keys: "B", action: "blink"),
      ]
    default:
      content.target = "Review"
      content.goal = "Goal: the values match the fit you saw; then save."
      content.keys = [
        KeyHint(keys: "⏎", action: "save"), KeyHint(keys: "⌫", action: "back"),
      ]
    }
    if confirmingReplace {
      content.notice =
        "A hole fit for this display is saved. ⏎ again replaces it; the old one is kept as the previous file. It is not the display's seed."
    }
    return content
  }

  /// The rows of the Review screen for a hole.
  fileprivate var holeReviewRows: [ReviewRow] {
    let h = hole
    let r = min(h.width, h.height) / 2
    return [
      ReviewRow(
        label: "Centre", value: "x \(String(format: "%g", h.centre.x)) · y \(String(format: "%g", h.centre.y))",
        detail: "of the box, panel px"),
      ReviewRow(
        label: "Box", value: "\(Int(h.width)) × \(Int(h.height)) px",
        detail: "x \(Int(h.left)) to \(Int(h.right)) · y \(Int(h.top)) to \(Int(h.bottom))"),
      ReviewRow(
        label: "Shape", value: h.width == h.height ? "circle" : "stadium",
        detail: h.width == h.height
          ? "radius \(px(r))"
          : "radius \(px(r)), straight \(px(abs(h.width - h.height))), "
            + (h.width > h.height ? "horizontal" : "vertical")),
      ReviewRow(
        label: "Reported", value: px(reported.width),
        detail: "the notch macOS reports, for scale; it sizes only the default start"),
    ]
  }
}

/// What the Review screen lists. The window supplies the facts only it knows.
public struct ReviewContext: Equatable, Sendable {
  /// Such as "Built-in Retina Display · Mac17,2 · 1512 × 982 pt (default size)".
  public var display: String
  /// The seed file, as shown: `~/Library/Application Support/Notched/seeds/Mac17,2-3024x1964.json`.
  public var seedPath: String
  public var previousName: String
  /// The hole file, as shown, beside the seed: `.../Mac17,2-3024x1964.hole.json`.
  public var holePath: String
  public var holePreviousName: String

  public init(
    display: String, seedPath: String, previousName: String, holePath: String = "", holePreviousName: String = ""
  ) {
    self.display = display
    self.seedPath = seedPath
    self.previousName = previousName
    self.holePath = holePath
    self.holePreviousName = holePreviousName
  }
}

/// One row of the Review screen.
public struct ReviewRow: Equatable, Sendable {
  public var label: String
  public var value: String
  public var detail: String
  /// The heading the row sits under, such as "Screen corners", or nil for the main list.
  public var group: String?
  /// The pair of screen corners the row is about, and how it stands; nil for every other row.
  public var pair: ScreenCornerPair?
  public var cornerState: ScreenCornerState?

  public init(
    label: String, value: String, detail: String, group: String? = nil, pair: ScreenCornerPair? = nil,
    cornerState: ScreenCornerState? = nil
  ) {
    self.label = label
    self.value = value
    self.detail = detail
    self.group = group
    self.pair = pair
    self.cornerState = cornerState
  }
}

extension FitSession {
  /// The rows of the Review screen: the fit's values, and what it started from and what macOS reports.
  public var reviewRows: [ReviewRow] {
    if kind == .hole { return holeReviewRows }
    let f = fit
    let apart = f.sides == .apart
    var rows = [
      ReviewRow(
        label: "Centre", value: px(f.centre),
        detail: apart
          ? "the panel's centre, fixed; the two sides are set apart"
          : "the panel's centre, fixed; every value applies to both sides"),
      ReviewRow(
        label: "Width", value: px(f.width),
        detail:
          "edges \(Int(f.left)) and \(Int(f.right)) · started at \(px(start.width)), \(Int(start.left)) to \(Int(start.right))"
      ),
      ReviewRow(
        label: "Depth", value: px(f.depth),
        detail: f.depth == reported.maxY ? "as reported" : "reported \(px(reported.maxY))"),
    ]
    func corner(_ label: String, _ v: NotchShape.Side) -> ReviewRow {
      ReviewRow(
        label: label, value: "\(Int(v.cornerX)) × \(Int(v.cornerY)) px", detail: f.circular ? "circular" : "elliptical")
    }
    if apart {
      rows += [
        corner("Left corner", f.values(of: .left)), corner("Right corner", f.values(of: .right)),
        ReviewRow(label: "Left shoulder", value: px(f.values(of: .left).shoulder), detail: shoulderKind),
        ReviewRow(label: "Right shoulder", value: px(f.values(of: .right).shoulder), detail: shoulderKind),
      ]
    } else {
      rows += [
        corner("Lower corners", f.values(of: .right)),
        ReviewRow(label: "Shoulders", value: px(f.shoulder), detail: shoulderKind),
      ]
    }
    rows += [
      ReviewRow(
        label: "Corner shape", value: squareness(f.exponent),
        detail: f.exponent == HandFit.roundExponent ? "round" : "squarer than round"),
      ReviewRow(
        label: "Reported", value: px(reported.width),
        detail:
          "\(Int(reported.minX)) to \(Int(reported.maxX)), centre \(Int(reported.minX + reported.width / 2)), as macOS gives it"
      ),
    ]
    rows += screenCornerReviewRows
    return rows
  }

  /// The Review rows of the screen corners, under their own heading: one per pair, then a line for each pair that
  /// opened at a value the saved seed does not state, then the back line.
  fileprivate var screenCornerReviewRows: [ReviewRow] {
    let group = "Screen corners"
    var rows = ScreenCornerPair.allCases.map { pair -> ReviewRow in
      let state = screenCornerState(pair)
      let (value, detail) =
        switch state {
        case .square: ("square", "square, as macOS reports")
        case .notMeasured: ("—", "not measured")
        default: (screenCornerValue(pair), state.text)
        }
      return ReviewRow(label: pair.name, value: value, detail: detail, group: group, pair: pair, cornerState: state)
    }
    rows += ScreenCornerPair.allCases.compactMap { pair in
      screenCornerSavedApartLine(pair).map { ReviewRow(label: "Saved apart", value: "", detail: $0, group: group) }
    }
    if roundedScreenCornerPair(after: nil) != nil {
      let hint =
        rows.contains { $0.cornerState == .notMeasured }
        ? "Not measured: ⌫ goes back to set these corners." : "⌫ goes back to any rounded corner"
      rows.append(ReviewRow(label: group, value: "", detail: hint, group: group))
    }
    return rows
  }

  /// The line under a hole's rows: what the file is, where it goes, and what it is not.
  public static let holeReviewStatus =
    "seed · method hand-fit, schema 0.4, cut-out hole · no measured error · saved apart from the display's seed, which it never replaces · not checked on a real display with a hole."

  /// The Review's goal for the screen corners run alone.
  public static let screenCornersAloneGoal = "Goal: the screen corners follow the bezel you saw; then save."

  /// The line under the rows of the screen corners run alone: where they go, and what stays.
  public static let screenCornersAloneStatus =
    "Saved in the seed, beside the notch, which stays exactly as it was. A corner left unmeasured is left out."

  /// The heading of where a whole fit saves: the screen corners go into the file with it.
  public static let savesWithScreenCorners = "Saves to, with the screen corners"

  /// The heading of where the screen corners run alone save: into the seed, beside the notch.
  public static let savesScreenCornersAlone = "Saves the screen corners to"

  /// The line under the rows of what is being fitted.
  public var reviewStatusLine: String {
    if kind == .hole { return Self.holeReviewStatus }
    if screenCornersAlone { return Self.screenCornersAloneStatus }
    return startedFromOutline ? Self.outlineReviewStatus : Self.reviewStatus
  }

  /// How the shoulders are curved: the quarter circle every shoulder was, or the display outline's superellipse.
  var shoulderKind: String {
    fit.shoulderExponent == HandFit.roundExponent
      ? "quarter-round" : "superellipse, n \(squareness(fit.shoulderExponent))"
  }

  /// The line under the rows of a fit that started from the display outline macOS reports.
  public static let outlineReviewStatus =
    "seed · methods hand-fit and macos-bezel-path, schema 0.6 · the start is what macOS reports, not what the glass shows · no measured error · not shown as the outline. Only a Notched Measure session or a camera reduction can make it measured."

  /// The line under the rows: what the file is, and what it is not.
  public static let reviewStatus =
    "seed · method hand-fit, schema 0.3 · no measured error · not shown as the outline. Only a Notched Measure session or a camera reduction can make it measured."
}
