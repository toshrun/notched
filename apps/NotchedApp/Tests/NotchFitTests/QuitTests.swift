import AppKit
import CoreGraphics
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import SwiftUI
import Testing

@testable import NotchFit

private func keyEvent(code: UInt16, characters: String, flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
  try #require(
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
}

private let geometry = DisplayGeometry(
  panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
  pointHeight: 982)

private func session() -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: true)
}

/// A session at every stage of a notch fit and of a hole fit, with the stage it must be in.
private func sessions() -> [(name: String, stage: Stage, session: FitSession)] {
  var out: [(name: String, stage: Stage, session: FitSession)] = []
  var s = session()
  for (name, stage) in [
    ("box", Stage.box), ("corners", .corners), ("shoulders", .shoulders), ("screen corners", .screenCorners),
  ] {
    out.append((name, stage, s))
    // a screen corner is nudged once, so Return fits it and does not ask to leave it unmeasured
    if stage == .screenCorners { _ = s.press(.right) }
    _ = s.press(.lock)
  }
  for _ in 0..<3 where s.stage == .screenCorners {
    _ = s.press(.right)
    _ = s.press(.lock)
  }
  out.append(("review", .review, s))
  _ = s.press(.refine)
  out.append(("detail", .detail, s))
  s = session()
  _ = s.press(.mode)
  out.append(("place", .place, s))
  _ = s.press(.lock)
  out.append(("size", .size, s))
  _ = s.press(.lock)
  out.append(("hole review", .review, s))
  return out
}

@Suite struct QuitKeyMapTests {
  @Test @MainActor func rIsStartOverInAnyLayout() throws {
    #expect(FitWindowController.key(for: try keyEvent(code: 15, characters: "r")) == .startOver)
    #expect(FitWindowController.key(for: try keyEvent(code: 15, characters: "R")) == .startOver)
    #expect(FitWindowController.key(for: try keyEvent(code: 53, characters: "")) == .escape)
    #expect(FitWindowController.key(for: try keyEvent(code: 36, characters: "\r")) == .lock)
  }

  @Test func theButtonsStandForTheirKeys() {
    #expect(FitSession.actions.map(fitKey(for:)) == [.startOver, .escape])
    #expect(FitSession.quitActions.map(fitKey(for:)) == [.startOver, .escape, .lock])
    #expect(FitSession.quitActions.map(\.keys) == ["R", "esc", "⏎"])
  }

  @Test @MainActor func commandQIsTheMenusQuit() throws {
    let item = try #require(makeMainMenu().items.first?.submenu?.items.first)
    #expect(item.keyEquivalent == "q" && item.action == #selector(NSApplication.terminate(_:)))
    #expect(item.keyEquivalentModifierMask.contains(.command))
    // the window leaves a command key to the menu, whatever stage the fit is in
    let window = FitWindowController(
      display: DisplayFacts(
        displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in Retina Display",
        key: ProfileKey(
          modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41052),
        fingerprint: Fingerprint(reportedNotch: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2),
        geometry: geometry),
      model: FitModel(session: session(), review: ReviewContext(display: "", seedPath: "", previousName: "")))
    let staged = sessions()
    // every stage of both fits is here, Detail after the Review it is opened from: a stage added later fails this
    #expect(staged.filter { $0.session.kind == .notch }.map(\.stage) == Stage.sequence(for: .notch) + [.detail])
    #expect(staged.filter { $0.session.kind == .hole }.map(\.stage) == Stage.sequence(for: .hole))
    for (name, stage, s) in staged {
      #expect(s.stage == stage, "\(name) is in \(s.stage)")
      window.model.session = s
      let event = try keyEvent(code: 12, characters: "q", flags: .command)
      #expect(!window.handle(event), "\(name): ⌘Q is not taken by the window")
    }
  }
}
