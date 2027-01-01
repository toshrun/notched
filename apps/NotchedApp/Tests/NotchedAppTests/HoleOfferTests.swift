import AppKit
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import SwiftUI
import Testing

@testable import NotchFit
@testable import NotchedApp

/// What the catalogue says of Mac17,10 and not of MacBookAir10,1, as the app's own lookup answers it.
private let statesHole: @Sendable (ProfileKey) -> Bool = { $0.modelIdentifier == "Mac17,10" }

@Suite struct HoleVerdictTests {
  @Test func aStatedHoleWithNoRectangleReachesTheHoleFit() {
    let d = holeFacts(model: "Mac17,10", rectangle: false)
    #expect(DisplayVerdict(displays: [d], statesHole: statesHole) == .holeStated(d))
  }

  @Test func aStatedHoleWithARectangleIsReadyAsBefore() {
    let d = holeFacts(model: "Mac17,10", rectangle: true)
    #expect(DisplayVerdict(displays: [d], statesHole: statesHole) == .ready(d))
  }

  @Test func aMacWithNoStatedHoleReadsAsBefore() {
    let air = holeFacts(model: "MacBookAir10,1", rectangle: false)
    #expect(DisplayVerdict(displays: [air], statesHole: statesHole) == .noNotch(air))
    #expect(DisplayVerdict(displays: [air]) == .noNotch(air))
    let notch = holeFacts(model: "Mac17,2", rectangle: true)
    #expect(DisplayVerdict(displays: [notch], statesHole: statesHole) == .ready(notch))
  }

  @Test func aStatedHoleOnAScaledDisplayIsScaled() {
    let d = holeFacts(model: "Mac17,10", rectangle: false, scaled: true)
    #expect(DisplayVerdict(displays: [d], statesHole: statesHole) == .scaled(d))
  }
}

@Suite(.serialized) struct HoleOfferTests {
  @MainActor private func controller(_ folder: URL) -> AppController {
    _ = NSApplication.shared
    return AppController(
      seeds: folder, handle: { _ in "tester" }, showsWindows: false, notifications: NotificationCenter())
  }

  /// Mac17,10 with no rectangle: the hole fit opens at Place, a circle on the centre line near the top, and H does not
  /// turn it into a notch fit.
  @Test @MainActor func theHoleFitOpensCentredNearTheTop() throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let app = controller(folder)
    app.start(display: holeFacts(model: "Mac17,10", rectangle: false), at: .place)
    let session = try #require(app.fit).model.session
    #expect(session.kind == .hole && session.stage == .place)
    #expect(session.hole.left + session.hole.width / 2 == 3472 / 2)
    #expect(session.hole.top == 8 && session.hole.width == session.hole.height && session.hole.width > 20)
    var moved = session
    _ = moved.press(.mode)
    #expect(moved.kind == .hole && moved.stage == .place, "no notch to switch to")
    moved.startOver()
    #expect(moved.kind == .hole && moved.stage == .place, "starting over stays at the hole")
  }

  /// Mac17,10 with a rectangle: the notch fit opens and H reaches the hole fit, as before.
  @Test @MainActor func aReportedRectangleReachesTheHoleFitByH() throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let app = controller(folder)
    app.start(display: holeFacts(model: "Mac17,10", rectangle: true), at: .box)
    var session = try #require(app.fit).model.session
    #expect(session.kind == .notch)
    _ = session.press(.mode)
    #expect(session.kind == .hole && session.stage == .place)
  }

  /// A hole saved with no rectangle goes to the hole file; a seed saved before stays as it was, byte for byte.
  @Test @MainActor func theHoleGoesToItsOwnFileAndNeverReplacesTheSeed() throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let d = holeFacts(model: "Mac17,10", rectangle: false)
    let seedURL = seedURL(d.key, in: folder)
    let before = Data("a seed saved before".utf8)
    try before.write(to: seedURL)
    let app = controller(folder)
    app.start(display: d, at: .place)
    let fit = try #require(app.fit)
    for _ in 0..<3 { fit.apply(.lock, shift: false) }
    #expect(app.fit == nil, "saved")
    #expect(try files(in: folder).sorted() == [seedFileName(d.key), holeSeedFileName(d.key)].sorted())
    #expect(try Data(contentsOf: seedURL) == before)
    let saved = try #require(existingHoleSeed(d.key, in: folder))
    #expect(saved.resolvedCutout.kind == .hole)
  }

  /// A display that reports a rectangle never starts the hole fit alone: nothing opens, and the app leaves.
  @Test @MainActor func aReportedRectangleStartsNoHoleFitAlone() throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let app = controller(folder)
    var leaves = 0
    app.onLeave = { leaves += 1 }
    app.start(display: holeFacts(model: "Mac17,10", rectangle: true), at: .place)
    #expect(app.fit == nil && leaves == 1)
    #expect(try files(in: folder).isEmpty)
  }

  /// Without a stated hole the person says so on the card: Fit hole runs the hole fit from home, and leaving it comes
  /// back home.
  @Test @MainActor func fitHoleFromTheNoNotchCardRunsTheHoleFit() throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let air = holeFacts(model: "MacBookAir10,1", rectangle: false)
    let app = controller(folder)
    var shown = 0
    let router = assemble(
      controller: app, startMeasure: { _ in },
      readHome: { HomeState.read(verdict: DisplayVerdict(displays: [air]), seeds: folder, macOS: "macOS 26.2") },
      showHome: { _, _ in shown += 1 }, hideHome: {}, bringToFront: {})
    router.launch()
    router.fitHole()
    let fit = try #require(app.fit, "Fit hole starts the hole fit")
    #expect(fit.model.session.kind == .hole)
    fit.apply(.escape, shift: false)
    fit.apply(.escape, shift: false)
    #expect(shown == 2)
    guard case .home = router.screen else {
      Issue.record("the router is at \(router.screen), not home")
      return
    }
    #expect(try files(in: folder).isEmpty)
  }

  /// A steps home offers no hole fit: `fitHole` does nothing there.
  @Test @MainActor func fitHoleDoesNothingFromTheSteps() throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let app = controller(folder)
    let router = assemble(
      controller: app, startMeasure: { _ in },
      readHome: { HomeState.read(verdict: .ready(display()), seeds: folder, macOS: "macOS 26.2", published: []) },
      showHome: { _, _ in }, hideHome: {}, bringToFront: {})
    router.launch()
    router.fitHole()
    #expect(app.fit == nil)
  }
}

/// `HomeState.read` asks the bundled catalogue which Macs state a hole: the real catalogue, not a stand-in.
@Suite struct HomeReadsWhatSourcesStateTests {
  @Test @MainActor func aMacTheCataloguesSourcesStateAHoleGetsItsCard() throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    for model in ["Mac17,10", "Mac17,12"] {
      let d = holeFacts(model: model, rectangle: false)
      let s = HomeState.read(displays: [d], seeds: folder, model: model, macOS: "macOS 26.2", published: [])
      #expect(s.content == .blocked(.holeStated) && s.holeFit == d, "\(model)")
    }
    let air = holeFacts(model: "MacBookAir10,1", rectangle: false)
    let a = HomeState.read(displays: [air], seeds: folder, model: "MacBookAir10,1", macOS: "macOS 26.2", published: [])
    #expect(a.content == .blocked(.noNotch))
    let withRectangle = holeFacts(model: "Mac17,10", rectangle: true)
    let r = HomeState.read(
      displays: [withRectangle], seeds: folder, model: "Mac17,10", macOS: "macOS 26.2", published: [])
    guard case .steps = r.content else {
      Issue.record("a reported rectangle shows the steps, not \(r.content)")
      return
    }
  }
}

@Suite struct HoleCardTests {
  @Test func theCardOffersTheHoleFitOnAnUnscaledDisplay() {
    let stated = holeFacts(model: "Mac17,10", rectangle: false)
    let s = home(.holeStated(stated), model: "Mac17,10")
    #expect(s.content == .blocked(.holeStated) && s.holeFit == stated)
    let air = holeFacts(model: "MacBookAir10,1", rectangle: false)
    let a = home(.noNotch(air), model: "MacBookAir10,1")
    #expect(a.content == .blocked(.noNotch) && a.holeFit == air)
    let scaled = holeFacts(model: "MacBookAir10,1", rectangle: false, scaled: true)
    #expect(home(.noNotch(scaled)).holeFit == nil, "a scaled display fits nothing")
    #expect(home(.ready(display())).holeFit == nil && home(.noBuiltInDisplay).holeFit == nil)
  }

  @Test func theKeysFitTheHoleWhereTheCardOffersIt() {
    let noNotch = HomeState.Content.blocked(.noNotch)
    let stated = HomeState.Content.blocked(.holeStated)
    #expect(homeKeyAction(keyCode: 18, characters: "1", content: noNotch, fitsHole: true) == .fitHole)
    #expect(homeKeyAction(keyCode: 18, characters: "1", content: noNotch) == nil, "no key without the button")
    #expect(homeKeyAction(keyCode: 19, characters: "2", content: noNotch, fitsHole: true) == nil)
    #expect(homeKeyAction(keyCode: 36, characters: "\r", content: stated, fitsHole: true) == .fitHole)
    #expect(homeKeyAction(keyCode: 36, characters: "\r", content: noNotch, fitsHole: true) == .quit)
    #expect(homeKeyAction(keyCode: 53, characters: "\u{1b}", content: stated, fitsHole: true) == .quit)
    #expect(!stated.quitIsTheNextStep)
  }

  @Test @MainActor func fitHoleIsFilledOnlyWhereASourceStatesAHole() {
    #expect(HomeButtons.holeIsPrimary(on: .holeStated))
    #expect(!HomeButtons.holeIsPrimary(on: .noNotch))
  }

  @Test func bothCardsSayMacOSReportsNoCutOut() {
    let words = "No profile or seed yet, and macOS reports no cut-out."
    #expect(
      home(.noNotch(holeFacts(model: "MacBookAir10,1", rectangle: false)), model: "MacBookAir10,1").sourceLine == words)
    #expect(home(.holeStated(holeFacts(model: "Mac17,10", rectangle: false)), model: "Mac17,10").sourceLine == words)
    #expect(home(.ready(display())).sourceLine == "No profile or seed yet: only the rectangle macOS reports.")
  }

  @Test @MainActor func theCardDrawsTheHoleButtonOnlyWhereOffered() throws {
    let a = holeFacts(model: "MacBookAir10,1", rectangle: false)
    let offered = HomeCard(state: home(.noNotch(a)))
    let scaled = HomeCard(state: home(.noNotch(holeFacts(model: "MacBookAir10,1", rectangle: false, scaled: true))))
    let size = { (card: HomeCard) in NSHostingView(rootView: card).fittingSize.height }
    #expect(size(offered) > size(scaled), "the row of buttons is drawn with the button, and not without it")
  }
}
