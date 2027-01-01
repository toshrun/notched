// FitSession: the stages and the keys, as a value. The window feeds it key presses and pointer positions and draws
// what it holds; nothing here touches AppKit.
import Foundation
import NotchedCore
import NotchedDesign

/// A key NotchFit reacts to.
public enum FitKey: Equatable, Sendable {
  case left, right, up, down
  /// Return: the filled button. From any part of the Notch step, on to the first rounded pair of screen corners, else
  /// Save; on a pair, the next pair, else Save, and in a whole fit Save at once from a top pair that, like every pair
  /// after it, is a typical shape nobody moved; on Save, save.
  case lock
  /// Backspace: Back. On the width, opens the card that asks before leaving; on another part, the part before; from
  /// Screen corners, the width; from Save, the last rounded pair, else the width.
  case back
  /// Esc: opens the card that asks before leaving; on the card, leaves with nothing saved.
  case escape
  /// R: discard the fit in memory and begin again at the first stage.
  case startOver
  /// A: Adjust, the next part of the Notch step: width, lower corners, shoulders, corner shape, then width again.
  case adjust
  /// E: circular or elliptical corners.
  case toggleCorners
  /// B: blink the dots.
  case blink
  /// H: switch between fitting a notch and a hole, in the first stage only.
  case mode
  /// U: in Screen corners, leave the pair out at once, not measured.
  case notMeasured
  /// F: on Save, show the saved file, else the seeds folder, in Finder.
  case finder
  /// Any other key.
  case other
}

/// What a key press asks the window to do beyond redrawing.
public enum FitEvent: Equatable, Sendable {
  case none
  /// Save the fit.
  case save
  /// Close without saving.
  case close
  /// Show the saved file, else the seeds folder, in Finder. Nothing is written.
  case reveal
}

/// What is being fitted.
public enum FitKind: Equatable, Sendable {
  case notch, hole
}

/// Where a start's lower corners, shoulders and corner shape were filled in from, when no person set them and the
/// start is not a published profile for the display (`FitSession.publishedStart`).
public enum FilledSource: Equatable, Sendable {
  /// The published profile of the nearest panel, by id: the box macOS reports took its lower corners, shoulders and
  /// corner shape.
  case nearestPanel(String)
  /// The saved fit, which was saved with parts filled in and never adjusted (`filledFitVersion`).
  case savedFit
}

public struct FitSession: Equatable, Sendable {
  /// What macOS reports, in panel px, off the centre line as it comes: kept apart from `start` and `fit`.
  public let reported: Rect<PanelPixels>
  /// Where the fit began: the reported box recentred, or an existing seed's parameters.
  public let start: HandFit
  public private(set) var fit: HandFit
  public internal(set) var stage = Stage.box
  public private(set) var target = Target.width
  /// Whether a notch or a hole is being fitted. Switching keeps both fits.
  public private(set) var kind = FitKind.notch
  /// Whether only a hole is fitted: macOS reports no rectangle, so there is no notch to fit, and H switches to none.
  public let holeOnly: Bool
  /// The hole fit, kept while a notch is fitted.
  public private(set) var hole: HoleFit
  /// Where the hole fit began.
  public let holeStart: HoleFit
  public private(set) var holeTarget = HoleTarget.move
  /// Whether a hole file exists that saving a hole fit would replace. A hole fit is saved apart from the display's
  /// seed, so this never concerns the seed.
  public let replacesHoleFile: Bool
  /// Whether a seed file exists that saving would replace.
  public let replacesSeed: Bool
  /// Whether the saved seed has its sides apart but could not be rebuilt, so the fit started mirrored.
  public let seedUnread: Bool
  /// Whether the start is the fit the saved seed describes, not the reported box recentred.
  public let startedFromSeed: Bool
  /// The name of the published profile the start was read from, or nil when it came from anything else.
  public let publishedStart: String?
  /// Where the start's lower corners, shoulders and corner shape were filled in from beyond `publishedStart`, or nil.
  public let filledFrom: FilledSource?
  /// The parts of the Notch step whose values came from another profile (`publishedStart`, `filledFrom`) and nobody
  /// confirmed: a part is confirmed once A reaches it or a key or drag moves it, and the width (with the depth) by
  /// Return on the Notch step. Any left at Save saves the fit as filled in (`filledFitVersion`), not as fitted.
  public private(set) var filledParts: Set<Stage> = []
  /// Whether the start had its sides apart, so the fit opened mirrored at their mean (`HandFit.mirroredAtMean()`).
  public let startedApart: Bool
  /// Where the display outline the start was read from came from, or nil when the start is anything else. A fit that
  /// has it starts on the outline's corners and shoulders, has no Detail stage, and saves with a `macos-bezel-path`
  /// measurement.
  public let outlineSource: ScreenOutline.Source?
  /// Whether the start is the display outline macOS reports.
  public var startedFromOutline: Bool { outlineSource != nil }
  /// The quit card is open: Esc leaves, R starts over, Return keeps fitting, and every other key waits.
  public private(set) var confirmingCancel = false
  /// Return was pressed once in the Review of a hole fit, or of the screen corners run alone, with a file to replace:
  /// the next Return saves. A whole notch fit's Save replaces on its first Return, and never sets it.
  public private(set) var confirmingReplace = false
  /// Whether the dots blink (0.4 s on, 0.4 s off).
  public private(set) var blinking = false
  /// The outline macOS reports for the panel's screen corners, as given; nil when it reports none.
  public let screenOutline: [ScreenCornerID: ScreenCornerOrigin]?
  /// The corners the saved seed states, put back by `init` and again by `startOver`; nil when it states none.
  private let savedCorners: PanelCorners?
  /// The two pairs of screen corners, top then bottom, each with its start, radius and decision.
  ///
  /// Saved by `profile` when the person confirmed one; a seed that states corners puts them back (`savedCorners`).
  public internal(set) var screenCornerPairs: [ScreenCornerPairFit]
  /// The pair the keys move in the Screen corners stage.
  public internal(set) var activeScreenCornerPair = ScreenCornerPair.top
  /// The session started at Screen corners, for that step run alone: its Review saves the corners into the seed and
  /// nothing else (`Profile.savingScreenCorners`). Backspace stops at the first rounded pair, and starting over
  /// begins the run again there, so the run never reaches the notch's stages. Never true of a hole fit.
  public var screenCornersAlone: Bool { kind == .notch && startedScreenCornersAlone }
  private var startedScreenCornersAlone = false

  /// - Parameters:
  ///   - reported: the rectangle macOS reports, in panel px.
  ///   - start: the starting fit: the reported box recentred, or an existing seed's parameters. A start whose sides
  ///     differ opens mirrored at their mean (`startedApart`).
  ///   - replacesSeed: whether a seed for this display is already saved.
  ///   - seedUnread: whether the saved seed has its sides apart but could not be rebuilt.
  ///   - startedFromSeed: whether `start` is the fit the saved seed describes.
  ///   - publishedStart: the name of the published profile `start` was read from, or nil. Every part of the Notch step
  ///     starts filled in (`filledParts`).
  ///   - filledFrom: where `start`'s lower corners, shoulders and corner shape were filled in from otherwise, or nil.
  ///   - outlineSource: where the outline `start` was read from came from, when `start` is that outline's fit.
  ///   - hole: the hole fit to start from; by default a circle sized from the reported depth.
  ///   - replacesHoleFile: whether a hole file for this display is already saved.
  ///   - screenOutline: the screen corners macOS reports, or nil for none: each pair then starts from a typical shape.
  ///   - savedCorners: the `panel.corners` of the saved seed, or nil when it states none: each pair opens at the start
  ///     rule applied to them (`restoring`).
  public init(
    reported: Rect<PanelPixels>, start: HandFit, replacesSeed: Bool, seedUnread: Bool = false,
    startedFromSeed: Bool = false, publishedStart: String? = nil, filledFrom: FilledSource? = nil,
    outlineSource: ScreenOutline.Source? = nil, hole: HoleFit? = nil,
    replacesHoleFile: Bool = false, screenOutline: [ScreenCornerID: ScreenCornerOrigin]? = nil,
    savedCorners: PanelCorners? = nil
  ) {
    self.screenOutline = screenOutline
    self.savedCorners = savedCorners
    screenCornerPairs = Self.restoring(
      savedCorners,
      to: Self.screenCornerStarts(
        screenOutline: screenOutline, panelWidth: start.panelWidth, panelHeight: start.panelHeight),
      panelWidth: start.panelWidth, panelHeight: start.panelHeight)
    self.seedUnread = seedUnread
    self.startedFromSeed = startedFromSeed
    self.publishedStart = publishedStart
    self.filledFrom = filledFrom
    self.outlineSource = outlineSource
    holeOnly = false
    self.reported = reported
    // left and right are one number: a start whose sides differ opens at their mean
    startedApart = start.sides == .apart
    let opened = start.mirroredAtMean()
    self.start = opened
    fit = opened
    self.replacesSeed = replacesSeed
    let holeStart =
      hole
      ?? HoleFit.start(panelWidth: start.panelWidth, panelHeight: start.panelHeight, reportedDepth: reported.maxY)
    self.hole = holeStart
    self.holeStart = holeStart
    self.replacesHoleFile = replacesHoleFile
    filledParts = filledAtStart
  }

  /// A session that fits only a hole, for a display on which macOS reports no rectangle: it begins at the hole's Place,
  /// H switches to no notch fit, and starting over comes back to Place. Nothing of a notch is saved from it.
  /// - Parameters:
  ///   - hole: the hole fit to start from (`HoleFit.startWithoutRectangle`, or the saved hole file's fit).
  ///   - replacesHoleFile: whether a hole file for this display is already saved.
  public init(holeOnly hole: HoleFit, replacesHoleFile: Bool = false) {
    let centre = Double(hole.panelWidth) / 2
    // nothing reported: an empty rectangle at the top of the centre line, which nothing reads
    reported = Rect(x: centre, y: 0, width: 0, height: 0)
    start = HandFit(panelWidth: hole.panelWidth, panelHeight: hole.panelHeight, halfWidth: 0, depth: 0)
    fit = start
    screenOutline = nil
    savedCorners = nil
    screenCornerPairs = Self.screenCornerStarts(
      screenOutline: nil, panelWidth: hole.panelWidth, panelHeight: hole.panelHeight)
    seedUnread = false
    startedFromSeed = false
    publishedStart = nil
    filledFrom = nil
    startedApart = false
    outlineSource = nil
    replacesSeed = false
    holeOnly = true
    self.hole = hole
    holeStart = hole
    self.replacesHoleFile = replacesHoleFile
    kind = .hole
    stage = .place
  }

  /// The step a key moves a value by: 1 px, or 4 px with shift.
  public static func step(shift: Bool) -> Double { shift ? 4 : 1 }

  /// Follows the pointer: the target changes to the zone under it, nothing else.
  public mutating func hover(at point: Point<PanelPixels>) {
    if kind == .hole {
      if let t = hole.target(at: point, stage: stage) { holeTarget = t }
      return
    }
    guard let t = fit.target(at: point, stage: stage) else { return }
    target = t
  }

  /// A drag with the button held: sets the value the zone under the pointer owns.
  public mutating func drag(to point: Point<PanelPixels>) {
    if kind == .hole {
      guard let t = hole.target(at: point, stage: stage) else { return }
      holeTarget = t
      hole = hole.settingTarget(t, at: point)
      return
    }
    guard let t = fit.target(at: point, stage: stage) else { return }
    target = t
    fit = fit.settingTarget(t, at: point)
    filledParts.remove(stage)
  }

  /// Applies a key press. Returns what the window must do besides redrawing.
  public mutating func press(_ key: FitKey, shift: Bool = false) -> FitEvent {
    if confirmingCancel {
      switch key {
      case .escape: return .close
      case .startOver: startOver()
      case .lock: confirmingCancel = false
      default: break
      }
      return .none
    }
    if key != .lock { confirmingReplace = false }
    let step = Self.step(shift: shift)
    switch key {
    case .escape:
      confirmingCancel = true
    case .startOver:
      startOver()
    case .blink:
      blinking.toggle()
    case .mode:
      if !holeOnly, stage == (kind == .notch ? .box : .place) { switchKind() }
    case .adjust:
      if kind == .notch, let next = nextNotchPart {
        open(next)
        filledParts.remove(next)
      }
    case .lock:
      return lock()
    case .back:
      goBack()
    case .toggleCorners:
      if kind == .hole {
        if stage == .size { hole.toggleCircle() }
      } else if stage == .corners {
        fit.toggleCircular()
        target = fit.circular ? .cornerRadius : .cornerX
      }
    case .left, .right, .up, .down:
      if kind == .notch, stage == .screenCorners {
        moveScreenCornerPair(key, shift: shift)
      } else {
        move(key, by: step)
      }
    case .notMeasured:
      if kind == .notch, stage == .screenCorners { leaveScreenCornerPairNotMeasured() }
    case .finder:
      if kind == .notch, stage == .review, !screenCornersAlone { return .reveal }
    case .other:
      break
    }
    return .none
  }

  /// Starts a notch fit at `stage`, for a step run alone: `.screenCorners` puts the keys on the first rounded pair of
  /// screen corners, as Return from the Notch step does, and `.box` is where every session starts. Any other stage, a
  /// hole fit, or Screen corners with no rounded corner (`hasRoundedScreenCorner`) leaves the session where it is.
  /// Started at Screen corners, the session is `screenCornersAlone`: Backspace stops at the first rounded pair, R begins
  /// the run again there, and its Review saves the corners alone.
  /// - Returns: whether the session is now at `stage`.
  @discardableResult
  public mutating func start(at stage: Stage) -> Bool {
    guard kind == .notch else { return false }
    switch stage {
    case .box:
      self.stage = .box
      target = .width
      // the whole notch fit, never the screen corners run alone
      startedScreenCornersAlone = false
    case .screenCorners:
      guard let first = roundedScreenCornerPair(after: nil) else { return false }
      self.stage = .screenCorners
      activeScreenCornerPair = first
      startedScreenCornersAlone = true
    default:
      return false
    }
    return true
  }

  /// Discards every value set since the start, each pair's radius and decision included, and returns to the first stage
  /// of the run: Box, or the first rounded pair for the screen corners run alone, which stays alone.
  /// What the session was made from (the reported box, the starts, the screen outline, and the seed facts) is kept, so
  /// nothing is asked again.
  public mutating func startOver() {
    let alone = screenCornersAlone
    fit = start
    stage = holeOnly ? .place : .box
    target = .width
    kind = holeOnly ? .hole : .notch
    hole = holeStart
    holeTarget = .move
    confirmingCancel = false
    confirmingReplace = false
    blinking = false
    // each pair made again as `init` makes it: from its start, with the saved corners put back
    screenCornerPairs = Self.restoring(
      savedCorners,
      to: Self.screenCornerStarts(
        screenOutline: screenOutline, panelWidth: fit.panelWidth, panelHeight: fit.panelHeight),
      panelWidth: fit.panelWidth, panelHeight: fit.panelHeight)
    activeScreenCornerPair = .top
    startedScreenCornersAlone = false
    filledParts = filledAtStart
    if alone { start(at: .screenCorners) }
  }

  /// The parts of the Notch step a session starts with filled in: every part from a published profile for the
  /// display, the lower corners, shoulders and corner shape from `filledFrom`, else none.
  private var filledAtStart: Set<Stage> {
    if publishedStart != nil { return Set(notchParts) }
    return filledFrom == nil ? [] : Set(notchParts).subtracting([.box])
  }

  private mutating func lock() -> FitEvent {
    if kind == .hole { return lockHole() }
    switch stage {
    case .box, .corners, .shoulders, .detail:
      // the parts skipped keep their values; the width was on the first card and is passed, so it is confirmed
      filledParts.remove(.box)
      if let first = roundedScreenCornerPair(after: nil) {
        stage = .screenCorners
        activeScreenCornerPair = first
      } else {
        stage = .review
      }
    case .screenCorners:
      // a typical shape nobody moved is a guess: left out, never saved as fitted; with every pair after it one too,
      // all of them are, and Save is next
      if returnLeavesTheRestOut {
        leaveTheRestNotMeasured()
      } else if returnLeavesPairOut {
        leaveScreenCornerPairNotMeasured()
      } else {
        confirmScreenCornerPair()
      }
    case .review:
      // a whole notch fit's Save says Replace before the press; the run alone asks again, as the hole fit does
      if screenCornersAlone && replacesSeed && !confirmingReplace {
        confirmingReplace = true
      } else {
        return .save
      }
    case .place, .size:
      break
    }
    return .none
  }

  /// The parts of the Notch step, in the order A walks them: a fit started from the display outline has no corner shape.
  public var notchParts: [Stage] {
    startedFromOutline ? [.box, .corners, .shoulders] : [.box, .corners, .shoulders, .detail]
  }

  /// The part A opens from the current one, or nil outside the Notch step.
  private var nextNotchPart: Stage? {
    let parts = notchParts
    guard let i = parts.firstIndex(of: stage) else { return nil }
    return parts[(i + 1) % parts.count]
  }

  /// Puts the keys on a part of the Notch step.
  private mutating func open(_ part: Stage) {
    stage = part
    switch part {
    case .corners: target = fit.circular ? .cornerRadius : .cornerX
    case .shoulders: target = .shoulder
    case .detail: target = .squareness
    default: target = .width
    }
  }

  private mutating func goBack() {
    if kind == .hole { return goBackHole() }
    switch stage {
    case .box:
      // no step lies before the width: Back asks before leaving
      confirmingCancel = true
    case .corners, .shoulders, .detail:
      let parts = notchParts
      if let i = parts.firstIndex(of: stage), i > 0 { open(parts[i - 1]) }
    case .screenCorners:
      if let previous = roundedScreenCornerPair(before: activeScreenCornerPair) {
        activeScreenCornerPair = previous
      } else if !screenCornersAlone {
        // run alone, the first rounded pair is where the run starts: no notch stage lies behind it
        open(.box)
      }
    case .review:
      if let last = roundedScreenCornerPair(before: nil) {
        stage = .screenCorners
        activeScreenCornerPair = last
      } else {
        open(.box)
      }
    case .place, .size:
      break
    }
  }

  private mutating func move(_ key: FitKey, by step: Double) {
    let sign: Double = (key == .left || key == .up) ? -1 : 1
    let horizontal = key == .left || key == .right
    if kind == .hole { return moveHole(sign: sign, horizontal: horizontal, by: step) }
    filledParts.remove(stage)
    switch stage {
    case .box:
      if horizontal {
        target = .width
        fit.setHalfWidth(fit.halfWidth + sign * step)
      } else {
        target = .depth
        fit.setDepth(fit.depth + sign * step)
      }
    case .corners:
      if fit.circular {
        target = .cornerRadius
        fit.setCircularCorner(fit.cornerX + sign * step)
      } else if horizontal {
        target = .cornerX
        fit.setCornerX(fit.cornerX + sign * step)
      } else {
        target = .cornerY
        fit.setCornerY(fit.cornerY + sign * step)
      }
    case .shoulders:
      if horizontal {
        target = .shoulder
        fit.setShoulder(fit.shoulder + sign * step)
      }
    case .screenCorners, .review:
      break
    case .detail:
      target = .squareness
      fit.setExponent(fit.exponent + sign * (step == 1 ? 0.1 : 0.5))
    case .place, .size:
      break
    }
  }

  /// The marks for the value the next key moves, at both mirrored places.
  public var marks: [TargetMark] {
    if kind == .hole { return hole.marks(for: holeTarget) }
    return fit.marks(for: target)
  }

  // MARK: hole

  /// H: fit the other kind, from its first stage. Both fits are kept.
  private mutating func switchKind() {
    // a hole fit is never the screen corners run alone, nor the notch fit H comes back to
    startedScreenCornersAlone = false
    kind = kind == .notch ? .hole : .notch
    stage = kind == .notch ? .box : .place
    confirmingReplace = false
  }

  private mutating func lockHole() -> FitEvent {
    switch stage {
    case .place:
      stage = .size
      holeTarget = .edge(.right)
    case .size:
      stage = .review
    case .review:
      if replacesHoleFile && !confirmingReplace {
        confirmingReplace = true
      } else {
        return .save
      }
    default:
      stage = .place
    }
    return .none
  }

  private mutating func goBackHole() {
    switch stage {
    case .place:
      hole = holeStart
      holeTarget = .move
    case .size:
      stage = .place
      holeTarget = .move
    default:
      stage = .size
      holeTarget = .edge(.right)
    }
  }

  private mutating func moveHole(sign: Double, horizontal: Bool, by step: Double) {
    switch stage {
    case .place:
      holeTarget = .move
      if horizontal { hole.setLeft(hole.left + sign * step) } else { hole.setTop(hole.top + sign * step) }
    case .size:
      if horizontal {
        holeTarget = .edge(.right)
        hole.setWidth(hole.width + sign * step)
      } else {
        holeTarget = .edge(.bottom)
        hole.setHeight(hole.height + sign * step)
      }
    default:
      break
    }
  }

  /// `seed` with the screen corners of this session saved into it and the notch as it was: what the screen corners run
  /// alone save. A pair left unmeasured, or never reached, is left out.
  public func profile(replacingCornersOf seed: Profile, date: String, contributor: String) throws -> Profile {
    try seed.savingScreenCorners(savedPanel?.corners, date: date, contributor: contributor)
  }

  /// The profile of what is being fitted: a notch seed, or a hole file's.
  public func profile(key: ProfileKey, fingerprint: Fingerprint, date: String, contributor: String) throws -> Profile {
    if kind == .hole {
      return try hole.profile(
        key: key, fingerprint: fingerprint, date: date, contributor: contributor, panel: savedPanel)
    }
    return try fit.profile(
      key: key, fingerprint: fingerprint, date: date, contributor: contributor, outline: outlineSource,
      panel: savedPanel, filledIn: !filledParts.isEmpty)
  }

  /// The picture over the panel for what is being fitted.
  public func raster(window: PixelRect, apronDistance: Double, dotsVisible: Bool = true) -> [UInt8] {
    if kind == .hole { return hole.raster(window: window, apronDistance: apronDistance, dotsVisible: dotsVisible) }
    var out = fit.raster(
      window: window, apronDistance: apronDistance, dotsVisible: dotsVisible && stage != .screenCorners)
    if stage == .screenCorners { drawScreenCorners(into: &out, window: window) }
    return out
  }

  /// The panel row of the fitted shape's lower edge: the notch's depth or the hole's bottom.
  public var shapeBottom: Double { kind == .hole ? hole.bottom : fit.depth }
}
