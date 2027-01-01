import Foundation
import NotchFitCore
import NotchedCore
import Testing

private func session(outline: [ScreenCornerID: ScreenCornerOrigin]? = nil, replacesSeed: Bool = false) -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: replacesSeed,
    screenOutline: outline)
}

private let round = ScreenCornerOrigin.reported(PanelCorner.superellipse(radius: 70, exponent: 4))

/// A step run alone from the home screen: the fit starts at Screen corners, or at Box, and goes on as it would.
@Suite struct StartAtTests {
  @Test func screenCornersStartsOnTheFirstRoundedPair() {
    var s = session()
    let started = s.start(at: .screenCorners)
    #expect(started)
    #expect(s.stage == .screenCorners && s.activeScreenCornerPair == .top)
    // the top left reported square beside a round top right: the top pair is fitted round, from its round side
    var oneSided = session(outline: [.topLeft: .square, .topRight: round, .bottomRight: round, .bottomLeft: round])
    #expect(oneSided.start(at: .screenCorners) && oneSided.activeScreenCornerPair == .top)
    // both top corners square: the keys start on the bottom pair, as Return from Shoulders would put them
    var squareTop = session(outline: [.topLeft: .square, .topRight: .square, .bottomRight: round, .bottomLeft: round])
    let startedAtTheBottom = squareTop.start(at: .screenCorners)
    #expect(startedAtTheBottom)
    #expect(squareTop.activeScreenCornerPair == .bottom)
  }

  /// Run alone, the first rounded pair is where the run starts: Backspace goes back between pairs and stops there, never
  /// into the notch's stages, and its keycap shows only where it works. R begins the run again there, still alone.
  @Test func backspaceInTheCornersRunAloneStopsAtTheFirstPair() {
    var s = session()
    s.start(at: .screenCorners)
    #expect(s.stepCard?.actions.contains { $0.keys == "⌫" } == false, "Backspace does nothing on the first pair")
    for _ in 0..<3 { _ = s.press(.back) }
    #expect(s.stage == .screenCorners && s.activeScreenCornerPair == .top)
    #expect(s.screenCornersAlone)
    _ = s.press(.right)
    _ = s.press(.lock)
    #expect(s.activeScreenCornerPair == .bottom)
    #expect(s.stepCard?.actions.contains(KeyHint(keys: "⌫", action: "Back")) == true)
    _ = s.press(.back)
    #expect(s.stage == .screenCorners && s.activeScreenCornerPair == .top)
    _ = s.press(.startOver)
    #expect(s.stage == .screenCorners && s.screenCornersAlone)
  }

  /// A whole fit still goes back from its first pair of screen corners to the Notch step, on the width.
  @Test func backspaceOnTheFirstPairOfAWholeFitGoesToTheWidth() {
    var s = session()
    _ = s.press(.lock)
    #expect(s.stage == .screenCorners && s.activeScreenCornerPair == .top)
    #expect(s.stepCard?.actions.contains(KeyHint(keys: "⌫", action: "Back")) == true)
    _ = s.press(.back)
    #expect(s.stage == .box && s.target == .width)
  }

  /// The keys of a hole fit cannot reach the corners run alone: after Backspace, H and Return, the run is still the
  /// notch's screen corners, and the Review saves the corners alone, never a hole file.
  @Test func theHoleKeysCannotTurnTheCornersRunAloneIntoAHoleFile() {
    var s = session()
    s.start(at: .screenCorners)
    for key in [FitKey.back, .back, .back, .mode, .lock] { _ = s.press(key) }
    #expect(s.kind == .notch && s.stage == .screenCorners)
    for _ in 0..<8 where s.stage == .screenCorners {
      _ = s.press(.right)
      _ = s.press(.lock)
    }
    #expect(s.stage == .review && s.kind == .notch)
    #expect(s.screenCornersAlone)
    #expect(s.press(.lock) == .save)
  }

  /// Started at Box after Screen corners, the session is the whole notch fit: its Review saves.
  @Test func startingAtBoxEndsTheCornersRunAlone() {
    var s = session()
    s.start(at: .screenCorners)
    let started = s.start(at: .box)
    #expect(started)
    #expect(s.stage == .box && !s.screenCornersAlone)
    #expect(s.hud.stages.count == 3)
  }

  /// Run alone, the stage strip is the run's own two steps: Screen corners, then Review.
  @Test func theStripOfTheCornersRunAloneIsScreenCornersAndReview() {
    var s = session()
    s.start(at: .screenCorners)
    #expect(s.hud.stages.map(\.title) == ["Screen corners", "Review"])
    #expect(s.hud.stages.map(\.number) == [1, 2])
    #expect(s.hud.stages.map(\.state) == [.current, .upcoming])
    for _ in 0..<8 where s.stage == .screenCorners {
      _ = s.press(.right)
      _ = s.press(.lock)
    }
    #expect(s.hud.stages.map(\.state) == [.done, .current])
    _ = s.press(.startOver)
    #expect(s.hud.stages.map(\.title) == ["Screen corners", "Review"])
    #expect(s.hud.stages.map(\.state) == [.current, .upcoming])
  }

  /// Screen corners can start only on an outline with a rounded corner; with none from macOS every corner is typical,
  /// so rounded.
  @Test func screenCornersCanStartUnlessEveryCornerIsSquare() {
    let square: [ScreenCornerID: ScreenCornerOrigin] = [
      .topLeft: .square, .topRight: .square, .bottomRight: .square, .bottomLeft: .square,
    ]
    #expect(!FitSession.hasRoundedScreenCorner(screenOutline: square, panelWidth: 3024, panelHeight: 1964))
    #expect(FitSession.hasRoundedScreenCorner(screenOutline: nil, panelWidth: 3024, panelHeight: 1964))
    var oneRound = square
    oneRound[.bottomLeft] = round
    #expect(FitSession.hasRoundedScreenCorner(screenOutline: oneRound, panelWidth: 3024, panelHeight: 1964))
    // a radius of 0 is a square corner
    oneRound[.bottomLeft] = .reported(.superellipse(radius: 0, exponent: 4))
    #expect(!FitSession.hasRoundedScreenCorner(screenOutline: oneRound, panelWidth: 3024, panelHeight: 1964))
  }

  /// The step run alone saves the corners into the seed: Return in its Review saves, and the Review says where.
  @Test func returnThroughTheCornersRunAloneSaves() {
    var s = session()
    s.start(at: .screenCorners)
    #expect(s.screenCornersAlone)
    for _ in 0..<8 where s.stage == .screenCorners {
      _ = s.press(.right)
      _ = s.press(.lock)
    }
    #expect(s.stage == .review)
    #expect(s.reviewStatusLine == FitSession.screenCornersAloneStatus)
    #expect(!s.reviewStatusLine.lowercased().contains("not saved"))
    #expect(s.hud.keys == [KeyHint(keys: "⏎", action: "save"), KeyHint(keys: "⌫", action: "back")])
    #expect(s.hud.actions == FitSession.actions, "Home asks first, as it does when something would be lost")
    #expect(s.hud.caption.isEmpty, "the trust caption is a saved seed's")
    _ = s.press(.adjust)
    #expect(s.stage == .review, "A adjusts a notch this step does not fit")
    #expect(s.press(.finder) == .none, "Finder is the Save card's, which the run alone has not")
    #expect(s.saveCard == nil && s.stepCard == nil)
    #expect(s.press(.lock) == .save)
  }

  /// Esc in the Review of the corners run alone asks first, as the Review of a whole fit does: leaving loses them.
  @Test func escInTheReviewOfTheCornersRunAloneAsks() {
    var s = session()
    s.start(at: .screenCorners)
    for _ in 0..<8 where s.stage == .screenCorners {
      _ = s.press(.right)
      _ = s.press(.lock)
    }
    #expect(s.stage == .review)
    #expect(s.press(.escape) == .none)
    #expect(s.confirmingCancel)
  }

  /// A seed already saved for the display asks for a second Return before the corners replace it, as a whole fit does.
  @Test func theCornersRunAloneAskToReplaceASavedSeed() {
    var s = session(replacesSeed: true)
    s.start(at: .screenCorners)
    for _ in 0..<8 where s.stage == .screenCorners {
      _ = s.press(.right)
      _ = s.press(.lock)
    }
    #expect(s.stage == .review)
    #expect(s.press(.lock) == .none)
    #expect(s.confirmingReplace)
    #expect(s.press(.lock) == .save)
  }

  /// Starting over, by R or from the quit card, begins the corners run alone again at its first rounded pair, every pair
  /// back at its start; the run stays alone, so its Review still saves the corners alone.
  @Test func startingOverFromTheCornersRunAloneBeginsItAgain() {
    for viaQuitCard in [false, true] {
      var s = session(outline: [.topLeft: .square, .topRight: .square, .bottomRight: round, .bottomLeft: round])
      s.start(at: .screenCorners)
      let fresh = s.screenCornerPairs
      for _ in 0..<8 where s.stage == .screenCorners {
        _ = s.press(.right)
        _ = s.press(.lock)
      }
      #expect(s.stage == .review && s.screenCornerPairs != fresh)
      if viaQuitCard {
        _ = s.press(.back)
        _ = s.press(.escape)
        #expect(s.confirmingCancel)
      }
      _ = s.press(.startOver)
      #expect(s.stage == .screenCorners && s.activeScreenCornerPair == .bottom, "via the quit card: \(viaQuitCard)")
      #expect(s.screenCornersAlone && s.screenCornerPairs == fresh && !s.confirmingCancel)
      for _ in 0..<8 where s.stage == .screenCorners {
        _ = s.press(.right)
        _ = s.press(.lock)
      }
      #expect(s.stage == .review)
      #expect(s.press(.lock) == .save)
    }
  }

  @Test func boxIsWhereASessionStarts() {
    var s = session()
    let started = s.start(at: .box)
    #expect(started)
    #expect(s.stage == .box && s.target == .width)
    #expect(!s.screenCornersAlone)
  }

  @Test func aStageAStepCannotStartAtLeavesTheSessionWhereItIs() {
    // every screen corner square: there is no Screen corners stage to start at
    var square = session(outline: [.topLeft: .square, .topRight: .square, .bottomRight: .square, .bottomLeft: .square])
    let started = square.start(at: .screenCorners)
    #expect(!started)
    #expect(square.stage == .box)
    for stage in [Stage.corners, .shoulders, .review, .detail, .place, .size] {
      var s = session()
      let started = s.start(at: stage)
      #expect(!started, "\(stage)")
      #expect(s.stage == .box, "\(stage)")
    }
    var hole = session()
    _ = hole.press(.mode)
    let holeStarted = hole.start(at: .screenCorners)
    #expect(!holeStarted)
    #expect(hole.stage == .place)
  }
}
