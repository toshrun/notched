// FitSession: the stages and the keys, as a value. The window feeds it key presses and pointer positions and draws
// what it holds; nothing here touches AppKit.
import Foundation
import NotchedCore
import NotchedDesign

/// A key NotchFit reacts to.
public enum FitKey: Equatable, Sendable {
  case left, right, up, down
  /// Return: lock the stage; in Review, save, or close for Screen corners run alone.
  case lock
  /// Backspace: back one stage; in Box, reset the box.
  case back
  /// Esc: opens the card that asks before leaving; on the card, leaves with nothing saved.
  case escape
  /// R: discard the fit in memory and begin again at the first stage.
  case startOver
  /// D: Review's optional "Squarer corners" control, which opens Detail.
  case refine
  /// E: circular or elliptical corners.
  case toggleCorners
  /// B: blink the dots.
  case blink
  /// S: set the notch's sides apart, or mirror them again.
  case sides
  /// Tab: while the sides are apart, the other side.
  case nextSide
  /// H: switch between fitting a notch and a hole, in the first stage only.
  case mode
  /// U: in Screen corners, leave the corner unmeasured (asked once, confirmed by a second U or Return).
  case notMeasured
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
}

/// What is being fitted.
public enum FitKind: Equatable, Sendable {
  case notch, hole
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
  /// The side the keys move while the sides are apart.
  public private(set) var side = Side.right
  /// Whether a seed file exists that saving would replace.
  public let replacesSeed: Bool
  /// Whether the saved seed has its sides apart but could not be rebuilt, so the fit started mirrored.
  public let seedUnread: Bool
  /// Whether the start is the fit the saved seed describes, not the reported box recentred.
  public let startedFromSeed: Bool
  /// Where the display outline the start was read from came from, or nil when the start is anything else. A fit that
  /// has it starts on the outline's corners and shoulders, has no Detail stage, and saves with a `macos-bezel-path`
  /// measurement.
  public let outlineSource: ScreenOutline.Source?
  /// Whether the start is the display outline macOS reports.
  public var startedFromOutline: Bool { outlineSource != nil }
  /// The quit card is open: Esc leaves, R starts over, Return keeps fitting, and every other key waits.
  public private(set) var confirmingCancel = false
  /// Return was pressed once in Review with a seed to replace: the next Return saves.
  public private(set) var confirmingReplace = false
  /// Whether the dots blink (0.4 s on, 0.4 s off).
  public private(set) var blinking = false
  /// The outline macOS reports for the panel's screen corners, normalised; nil when it reports none.
  public let screenOutline: [ScreenCornerID: ScreenCornerOrigin]?
  /// The corners the saved seed states, put back by `init` and again by `startOver`; nil when it states none.
  private let savedCorners: PanelCorners?
  /// The four screen corners in tracing order, each with its start, nudge and decision.
  ///
  /// Saved by `profile` when the person confirmed one; a seed that states corners puts them back (`savedCorners`).
  public internal(set) var screenCorners: [ScreenCornerFit]
  /// The screen corner the keys move in the Screen corners stage.
  public internal(set) var activeScreenCorner = ScreenCornerID.topLeft
  /// U, or Return on a typical corner never adjusted, asked whether to leave the screen corner unmeasured: U or Return
  /// leaves it, any other key cancels the question.
  public internal(set) var confirmingNotMeasured = false
  /// The session started at Screen corners, for that step run alone: its Review saves the corners into the seed and
  /// nothing else (`Profile.savingScreenCorners`). Backspace stops at the first rounded corner, and starting over
  /// begins the run again there, so the run never reaches the notch's stages. Never true of a hole fit.
  public var screenCornersAlone: Bool { kind == .notch && startedScreenCornersAlone }
  private var startedScreenCornersAlone = false

  /// - Parameters:
  ///   - reported: the rectangle macOS reports, in panel px.
  ///   - start: the starting fit: the reported box recentred, or an existing seed's parameters.
  ///   - replacesSeed: whether a seed for this display is already saved.
  ///   - seedUnread: whether the saved seed has its sides apart but could not be rebuilt.
  ///   - startedFromSeed: whether `start` is the fit the saved seed describes.
  ///   - outlineSource: where the outline `start` was read from came from, when `start` is that outline's fit.
  ///   - hole: the hole fit to start from; by default a circle sized from the reported depth.
  ///   - replacesHoleFile: whether a hole file for this display is already saved.
  ///   - screenOutline: the screen corners macOS reports, or nil for none: each corner then starts from a typical shape.
  ///   - savedCorners: the `panel.corners` of the saved seed, or nil when it states none: they are put back as saved.
  public init(
    reported: Rect<PanelPixels>, start: HandFit, replacesSeed: Bool, seedUnread: Bool = false,
    startedFromSeed: Bool = false, outlineSource: ScreenOutline.Source? = nil, hole: HoleFit? = nil,
    replacesHoleFile: Bool = false, screenOutline: [ScreenCornerID: ScreenCornerOrigin]? = nil,
    savedCorners: PanelCorners? = nil
  ) {
    self.screenOutline = screenOutline
    self.savedCorners = savedCorners
    screenCorners = Self.screenCornerStarts(
      screenOutline: screenOutline, panelWidth: start.panelWidth, panelHeight: start.panelHeight)
    screenCorners = Self.restoring(
      savedCorners, to: screenCorners, screenOutline: screenOutline, panelWidth: start.panelWidth,
      panelHeight: start.panelHeight)
    self.seedUnread = seedUnread
    self.startedFromSeed = startedFromSeed
    self.outlineSource = outlineSource
    holeOnly = false
    self.reported = reported
    self.start = start
    fit = start
    self.replacesSeed = replacesSeed
    let holeStart =
      hole
      ?? HoleFit.start(panelWidth: start.panelWidth, panelHeight: start.panelHeight, reportedDepth: reported.maxY)
    self.hole = holeStart
    self.holeStart = holeStart
    self.replacesHoleFile = replacesHoleFile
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
    screenCorners = Self.screenCornerStarts(
      screenOutline: nil, panelWidth: hole.panelWidth, panelHeight: hole.panelHeight)
    seedUnread = false
    startedFromSeed = false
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
    if fit.sides == .apart { side = fit.side(at: point) }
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
    if fit.sides == .apart { side = fit.side(at: point) }
    fit = fit.settingTarget(t, at: point)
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
    if confirmingNotMeasured {
      confirmingNotMeasured = false
      if key == .notMeasured || key == .lock { leaveScreenCornerNotMeasured() }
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
    case .sides:
      if kind == .notch, [.box, .corners, .shoulders].contains(stage) {
        if fit.sides == .mirrored { fit.split() } else { fit.mirror(from: side) }
      }
    case .nextSide:
      if kind == .notch, fit.sides == .apart, [.box, .corners, .shoulders].contains(stage) { side = side.other }
    case .refine:
      if kind == .notch, stage == .review, !startedFromOutline, !screenCornersAlone {
        stage = .detail
        target = .squareness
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
        moveScreenCorner(key, shift: shift)
      } else {
        move(key, by: step)
      }
    case .notMeasured:
      if kind == .notch, stage == .screenCorners { confirmingNotMeasured = true }
    case .other:
      break
    }
    return .none
  }

  /// Starts a notch fit at `stage`, for a step run alone: `.screenCorners` puts the keys on the first rounded screen
  /// corner, as Return from Shoulders does, and `.box` is where every session starts. Any other stage, a hole fit, or
  /// Screen corners with no rounded corner (`hasRoundedScreenCorner`) leaves the session where it is. Started at Screen
  /// corners, the session is `screenCornersAlone`: Backspace stops at the first rounded corner, R begins the run again
  /// there, and its Review saves the corners alone.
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
      guard let first = roundedScreenCorner(after: nil) else { return false }
      self.stage = .screenCorners
      activeScreenCorner = first
      confirmingNotMeasured = false
      startedScreenCornersAlone = true
    default:
      return false
    }
    return true
  }

  /// Discards every value set since the start, each screen corner's nudge and decision included, and returns to the
  /// first stage of the run: Box, or the first rounded corner for the screen corners run alone, which stays alone.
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
    side = .right
    confirmingCancel = false
    confirmingReplace = false
    blinking = false
    // each screen corner made again as `init` makes it: from its start, with the saved corners put back
    screenCorners = Self.restoring(
      savedCorners,
      to: Self.screenCornerStarts(
        screenOutline: screenOutline, panelWidth: fit.panelWidth, panelHeight: fit.panelHeight),
      screenOutline: screenOutline, panelWidth: fit.panelWidth, panelHeight: fit.panelHeight)
    activeScreenCorner = .topLeft
    confirmingNotMeasured = false
    startedScreenCornersAlone = false
    if alone { start(at: .screenCorners) }
  }

  private mutating func lock() -> FitEvent {
    if kind == .hole { return lockHole() }
    switch stage {
    case .box:
      stage = .corners
      target = fit.circular ? .cornerRadius : .cornerX
    case .corners:
      stage = .shoulders
      target = .shoulder
    case .shoulders:
      if let first = roundedScreenCorner(after: nil) {
        stage = .screenCorners
        activeScreenCorner = first
      } else {
        stage = .review
      }
    case .screenCorners:
      if returnAsksBeforeFitting { confirmingNotMeasured = true } else { confirmScreenCorner() }
    case .review:
      if replacesSeed && !confirmingReplace {
        confirmingReplace = true
      } else {
        return .save
      }
    case .detail:
      stage = .review
    case .place, .size:
      break
    }
    return .none
  }

  private mutating func goBack() {
    if kind == .hole { return goBackHole() }
    switch stage {
    case .box:
      fit = fit.resettingBox(to: start)
      target = .width
    case .corners:
      stage = .box
      target = .width
    case .shoulders:
      stage = .corners
      target = fit.circular ? .cornerRadius : .cornerX
    case .screenCorners:
      if let previous = roundedScreenCorner(before: activeScreenCorner) {
        activeScreenCorner = previous
      } else if !screenCornersAlone {
        // run alone, the first rounded corner is where the run starts: no notch stage lies behind it
        stage = .shoulders
        target = .shoulder
      }
    case .review:
      if let last = roundedScreenCorner(before: nil) {
        stage = .screenCorners
        activeScreenCorner = last
      } else {
        stage = .shoulders
        target = .shoulder
      }
    case .detail:
      stage = .review
    case .place, .size:
      break
    }
  }

  private mutating func move(_ key: FitKey, by step: Double) {
    let sign: Double = (key == .left || key == .up) ? -1 : 1
    let horizontal = key == .left || key == .right
    if kind == .hole { return moveHole(sign: sign, horizontal: horizontal, by: step) }
    if fit.sides == .apart, moveApart(sign: sign, horizontal: horizontal, by: step) { return }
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

  /// A key press while the sides are apart: moves the focused side's own value. False for the stages that have no
  /// value of a side's own, which then move as they do mirrored.
  private mutating func moveApart(sign: Double, horizontal: Bool, by step: Double) -> Bool {
    let own = fit.values(of: side)
    switch stage {
    case .box:
      guard horizontal else { return false }
      // the arrows move the edge where they point: left is towards smaller x on either side
      target = .width
      let edge = side == .left ? fit.left : fit.right
      fit.setEdge(side, x: edge + sign * step)
    case .corners:
      if fit.circular {
        target = .cornerRadius
        fit.setCircularCorner(own.cornerX + sign * step, side: side)
      } else if horizontal {
        target = .cornerX
        fit.setCornerX(own.cornerX + sign * step, side: side)
      } else {
        target = .cornerY
        fit.setCornerY(own.cornerY + sign * step, side: side)
      }
    case .shoulders:
      guard horizontal else { return true }
      target = .shoulder
      fit.setShoulder(own.shoulder + sign * step, side: side)
    case .screenCorners, .review, .detail, .place, .size:
      return false
    }
    return true
  }

  /// The marks for the value the next key moves: both mirrored places, or the focused side's alone.
  public var marks: [TargetMark] {
    if kind == .hole { return hole.marks(for: holeTarget) }
    return fit.sides == .apart ? fit.marks(for: target, side: side) : fit.marks(for: target)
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
  /// alone save. A corner left unmeasured, or never reached, is left out.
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
      panel: savedPanel)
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
