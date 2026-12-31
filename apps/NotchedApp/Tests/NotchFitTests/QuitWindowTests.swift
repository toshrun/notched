import AppKit
import CoreGraphics
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import Testing

@testable import NotchFit

/// The Mac17,2 display's geometry at its default size.
private let geometry = DisplayGeometry(
  panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
  pointHeight: 982)

/// A session on that display's reported rectangle, in Box.
private func session() -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: true)
}

/// The same session in Corners with its width changed: a fit that Start over has something to discard in.
private func edited() -> FitSession {
  var s = session()
  _ = s.press(.left)
  _ = s.press(.lock)
  return s
}

/// The fit window on that display, made and never shown: its view is hosted and lays itself out, and no window is
/// ordered in.
@MainActor private func controller(_ session: FitSession) -> FitWindowController {
  FitWindowController(
    display: DisplayFacts(
      displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in Retina Display",
      key: ProfileKey(
        modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41052),
      fingerprint: Fingerprint(reportedNotch: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2),
      geometry: geometry),
    model: FitModel(session: session, review: ReviewContext(display: "", seedPath: "", previousName: "")))
}

/// Lays the window's content out and turns the main run loop 10 ms at a time until `done` holds, for 500 turns at most.
/// The hosted view reports its buttons to the model on a turn of its own: sooner on a fast machine, later on a slow one.
/// Turns are counted, not seconds: other tests' main-actor work runs inside a turn, which a deadline would count.
@MainActor private func settle(_ controller: FitWindowController, until done: () -> Bool) {
  for _ in 0..<500 {
    controller.window.contentView?.layoutSubtreeIfNeeded()
    if done() { return }
    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
  }
  controller.window.contentView?.layoutSubtreeIfNeeded()
}

/// A mouse event at `location`, in AppKit's points from the bottom left of `window`. It is handed to the controller;
/// none is posted.
@MainActor private func mouseEvent(_ type: NSEvent.EventType, at location: CGPoint, in window: NSWindow) throws
  -> NSEvent
{
  try #require(
    NSEvent.mouseEvent(
      with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
      windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
}

/// Where an event lies for a point of the window's content given from its top left, as the view reports its buttons:
/// AppKit counts up from the bottom left.
private func eventLocation(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x, y: FitLayout.height - point.y) }

/// The middle of a button, as an event's location.
private func middle(of button: CGRect) -> CGPoint { eventLocation(CGPoint(x: button.midX, y: button.midY)) }

/// What the buttons, a click and the pointer do in the fit window, with its view hosted and the window never shown. The
/// controller is handed its events and the buttons' keys go through the model: no event is posted.
@Suite(.serialized) struct QuitWindowTests {
  /// A click on a button is the button's: the window takes neither the press nor the release, and sets nothing.
  @Test @MainActor func aClickOnAButtonIsLeftToTheButton() throws {
    let s = edited()
    let c = controller(s)
    settle(c) { c.model.buttonFrames.count == 2 }
    let buttons = c.model.buttonFrames
    try #require(buttons.count == 2, "the HUD card reports its two buttons: \(buttons)")
    #expect(buttons[0].maxX < buttons[1].minX, "Start over lies left of Home: \(buttons)")
    let top = c.layout.hudTop(bottom: s.shapeBottom)
    let room = CGRect(x: 0, y: top, width: FitLayout.width, height: FitLayout.height - top)
    #expect(buttons.allSatisfy { room.contains($0) }, "the buttons lie in the window, under the card's top: \(buttons)")
    for (name, button) in zip(["Start over", "Home"], buttons) {
      let press = try mouseEvent(.leftMouseDown, at: middle(of: button), in: c.window)
      let release = try mouseEvent(.leftMouseUp, at: middle(of: button), in: c.window)
      #expect(!c.handle(press), "\(name): the window took the press")
      #expect(!c.handle(release), "\(name): the window took the release")
    }
    #expect(c.model.session == s, "a click left to a button sets nothing")
    #expect(!c.window.isVisible)
  }

  /// A button calls the model's `perform` with its key, and the window does what the key does: Start over in Corners,
  /// with the width changed, is Box again on the fit the display starts with.
  @Test @MainActor func theButtonsPressTheirKeysInTheWindow() throws {
    let s = edited()
    try #require(s.stage == .corners && s.fit != s.start)
    let c = controller(s)
    c.model.perform(.startOver)
    let after = c.model.session
    #expect(after.stage == .box && after.fit == after.start, "Start over did nothing: the fit is in \(after.stage)")
    #expect(!c.window.isVisible)
  }

  /// While the quit card is open the pointer sets nothing: a press, a drag and a move on the notch's side, which set
  /// the width without the card, are taken and leave the session as it is.
  @Test @MainActor func thePointerSetsNothingBehindTheQuitCard() throws {
    let box = session()
    let c = controller(box)
    // 6 px right of the notch's right side: without the card a press there sets the width
    let side = eventLocation(c.layout.windowPoint(fromPanel: Point(x: 1706, y: 32)))
    let press = try mouseEvent(.leftMouseDown, at: side, in: c.window)
    #expect(c.handle(press))
    #expect(c.model.session != box, "the point is live without the card")
    c.model.session = box
    _ = c.model.session.press(.escape)
    let asking = c.model.session
    try #require(asking.confirmingCancel)
    #expect(c.handle(press), "the press is taken")
    #expect(c.handle(try mouseEvent(.leftMouseDragged, at: side, in: c.window)), "the drag is taken")
    #expect(c.handle(try mouseEvent(.mouseMoved, at: side, in: c.window)), "the move is taken")
    #expect(c.model.session == asking, "the pointer set a value behind the card")
    #expect(!c.window.isVisible)
  }

  /// Esc swaps the HUD card for the quit card with its three buttons, side by side; a click on any of them is still the
  /// button's; Return closes the card and the HUD card is back.
  @Test @MainActor func theWindowShowsTheQuitCardWithItsThreeButtonsUntilReturnClosesIt() throws {
    let c = controller(edited())
    settle(c) { c.model.buttonFrames.count == 2 }
    try #require(c.model.buttonFrames.count == 2, "the HUD card reports its two buttons: \(c.model.buttonFrames)")
    c.model.perform(.escape)
    try #require(c.model.session.confirmingCancel, "Esc did not open the question")
    settle(c) { c.model.buttonFrames.count == 3 }
    let buttons = c.model.buttonFrames
    try #require(buttons.count == 3, "the quit card draws Start over, Home and Keep fitting: \(buttons)")
    #expect(
      buttons[0].maxX < buttons[1].minX && buttons[1].maxX < buttons[2].minX, "side by side, in order: \(buttons)")
    for (name, button) in zip(["Start over", "Home", "Keep fitting"], buttons) {
      let press = try mouseEvent(.leftMouseDown, at: middle(of: button), in: c.window)
      #expect(!c.handle(press), "\(name): the window took the press on the card's button")
    }
    c.model.perform(.lock)
    #expect(!c.model.session.confirmingCancel, "Return did not close the card")
    settle(c) { c.model.buttonFrames.count == 2 }
    #expect(c.model.buttonFrames.count == 2, "the HUD card's two buttons are back: \(c.model.buttonFrames)")
    #expect(!c.window.isVisible)
  }
}
