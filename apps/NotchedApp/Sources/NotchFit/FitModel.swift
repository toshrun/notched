// What the window shows: the session, and the few things only the window knows.
import Combine
import CoreGraphics
import Foundation
import NotchFitCore

@MainActor
final class FitModel: ObservableObject {
  @Published var session: FitSession {
    // a new card opens with its More or Details closed (decision 253.20)
    didSet { if session.cardShown != oldValue.cardShown { disclosureOpen = false } }
  }
  /// The card's More, or Save's Details, is open: Tab or a click opens and closes it.
  @Published var disclosureOpen = false
  /// An arrow key is down: the HUD gives way to the edge.
  @Published var arrowHeld = false
  /// The blink's phase; always true while the dots do not blink.
  @Published var dotsVisible = true
  let review: ReviewContext
  /// Does what the key does: the buttons call it.
  var perform: (FitKey) -> Void = { _ in }
  /// Where the buttons are drawn, in the window's content space from its top left.
  var buttonFrames: [CGRect] = []

  init(session: FitSession, review: ReviewContext) {
    self.session = session
    self.review = review
  }
}

/// Which card a session shows, as far as its More or Details goes: a part, its target, a pair, or the quit card.
struct CardShown: Equatable {
  var stage: Stage
  var target: Target
  var pair: ScreenCornerPair
  var asking: Bool
}

extension FitSession {
  var cardShown: CardShown {
    CardShown(stage: stage, target: target, pair: activeScreenCornerPair, asking: confirmingCancel)
  }
}
