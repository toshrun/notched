import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import Testing

@testable import NotchFit
@testable import NotchedApp

/// The home screen for a Mac with a profile, with a seed, with neither, and with no built-in display, and for the two
/// displays the fit refuses.
@Suite struct HomeStateTests {
  private func rows(_ state: HomeState) -> [StepRow]? {
    if case .steps(_, let rows) = state.content { return rows }
    return nil
  }

  private func lit(_ state: HomeState) -> [ProfileStatus] { state.ladder.filter(\.lit).map(\.status) }

  @Test func aPublishedProfileNamesTheOutlineAndItsTrust() throws {
    let profile = try measuredProfile()
    let d = display()
    // a seed saved here too: the published profile still names the outline, and the seed dates the fit
    let state = home(.ready(d), published: [profile], seed: try seed("2026-12-20"))
    #expect(state.name == "MacBook Pro 14-inch M5 (mini-LED)")
    #expect(state.detail == "Mac17,2 · Built-in Retina Display · macOS 26.2")
    #expect(state.source == .published("Mac17,2-3024x1964-measured-2026-11-07"))
    #expect(state.sourceLine == "Profile published with Notched")
    #expect(state.profileID == "Mac17,2-3024x1964-measured-2026-11-07")
    #expect(state.trust == .measured)
    #expect(lit(state) == [.measured])
    #expect(state.ladder.map(\.status) == [.reported, .seed, .measured, .corroborated, .validated])
    #expect(state.content == .steps(d, rows(state) ?? []))
    #expect(
      rows(state) == [
        StepRow(step: .notchOutline, state: "done", date: "2026-12-20"),
        StepRow(step: .screenCorners, state: "not saved yet"), StepRow(step: .edgeCheck, state: "not done yet"),
      ])
  }

  @Test func aSeedAloneIsTheOutlineAtSeed() throws {
    let state = home(.ready(display()), seed: try seed("2026-12-20"))
    #expect(state.source == .seed)
    #expect(state.trust == .seed && lit(state) == [.seed])
    #expect(state.profileID == nil)
    #expect(rows(state)?.first == StepRow(step: .notchOutline, state: "done", date: "2026-12-20"))
  }

  @Test func theNewestOfTheSeedAndTheHoleFitDatesTheFit() throws {
    let newerHole = home(.ready(display()), seed: try seed("2026-12-20"), holeSeed: try holeSeed("2026-12-22"))
    #expect(rows(newerHole)?.first?.date == "2026-12-22")
    let newerSeed = home(.ready(display()), seed: try seed("2026-12-23"), holeSeed: try holeSeed("2026-12-22"))
    #expect(rows(newerSeed)?.first?.date == "2026-12-23")
    let holeAlone = home(.ready(display()), holeSeed: try holeSeed("2026-12-22"))
    #expect(rows(holeAlone)?.first == StepRow(step: .notchOutline, state: "done", date: "2026-12-22"))
    // a hole fit dates the step, and never stands for the display's outline
    #expect(holeAlone.source == .neither && holeAlone.trust == .reported)
  }

  @Test func aSeedOutranksAPublishedProfileTrustedLess() throws {
    var reported = try publishedProfile()
    reported.status = .reported
    let state = home(.ready(display()), published: [reported], seed: try seed("2026-12-20"))
    #expect(state.source == .seed && state.trust == .seed)
    // with no seed, the published profile is the outline, at its own rung
    let alone = home(.ready(display()), published: [reported])
    #expect(alone.source == .published(reported.id) && alone.trust == .reported)
  }

  @Test func aSeedAnswersBeforeAPublishedSeedAndAMeasuredProfileBeforeASeed() throws {
    let publishedSeed = try publishedProfile()
    #expect(publishedSeed.status == .seed)
    let state = home(.ready(display()), published: [publishedSeed], seed: try seed("2026-12-20"))
    #expect(state.source == .seed && state.trust == .seed)
    let measured = try measuredProfile()
    let over = home(.ready(display()), published: [measured], seed: try seed("2026-12-20"))
    #expect(over.source == .published(measured.id) && over.trust == .measured)
  }

  @Test func aProfileForAnotherDisplayIsNotThisOne() throws {
    var other = try publishedProfile()
    other.key.displayProduct += 1
    #expect(home(.ready(display()), published: [other]).source == .neither)
  }

  @Test func neitherIsTheRectangleMacOSReports() {
    let state = home(.ready(display()))
    #expect(state.source == .neither)
    #expect(state.sourceLine == "No profile or seed yet: only the rectangle macOS reports.")
    #expect(state.profileID == nil)
    #expect(state.trust == .reported && lit(state) == [.reported])
    #expect(
      rows(state) == [
        StepRow(step: .notchOutline, state: "not done yet"), StepRow(step: .screenCorners, state: "not saved yet"),
        StepRow(step: .edgeCheck, state: "not done yet", unavailableReason: HomeStep.noProfile),
      ])
  }

  /// Screen corners starts on the first rounded corner, so on a screen whose every corner macOS reports square its row
  /// is dimmed with the reason, and its key runs nothing; one rounded corner is enough to run it.
  @Test func screenCornersCannotRunWhenEveryCornerIsSquare() throws {
    let square = home(.ready(display()), screenCorners: squareCorners)
    #expect(
      rows(square) == [
        StepRow(step: .notchOutline, state: "not done yet"),
        StepRow(step: .screenCorners, state: "not saved yet", unavailableReason: HomeStep.noRoundedCorner),
        StepRow(step: .edgeCheck, state: "not done yet", unavailableReason: HomeStep.noProfile),
      ])
    #expect(homeKeyAction(keyCode: 19, characters: "2", content: square.content) == nil)
    #expect(homeKeyAction(keyCode: 18, characters: "1", content: square.content) == .run(.notchOutline))
    var oneRound = squareCorners
    oneRound[.bottomLeft] = .typical
    let round = home(.ready(display()), screenCorners: oneRound)
    #expect(rows(round)?[1] == StepRow(step: .screenCorners, state: "not saved yet"))
    #expect(homeKeyAction(keyCode: 19, characters: "2", content: round.content) == .run(.screenCorners))
  }

  /// The edge check draws the profile this screen shows, so it runs with a published profile or a seed, and with only the
  /// rectangle macOS reports it is dimmed with the reason and its key runs nothing. It carries the day of the newest
  /// record, as the fit carries its seed's.
  @Test func theEdgeCheckRunsWithAProfileAndNamesItsLastRecord() throws {
    let published = home(.ready(display()), published: [try publishedProfile()])
    #expect(rows(published)?.last == StepRow(step: .edgeCheck, state: "not done yet"))
    #expect(homeKeyAction(keyCode: 20, characters: "3", content: published.content) == .run(.edgeCheck))
    let seeded = home(.ready(display()), seed: try seed("2026-12-20"))
    #expect(rows(seeded)?.last?.unavailableReason == nil)
    let none = home(.ready(display()))
    #expect(rows(none)?.last?.unavailableReason == "No profile for this Mac yet: fit the outline first.")
    #expect(homeKeyAction(keyCode: 20, characters: "3", content: none.content) == nil)
    let checked = HomeState(
      verdict: .ready(display()), model: "Mac17,2", catalogue: nil, macOS: "macOS 26.2",
      published: [try publishedProfile()], seed: nil, holeSeed: nil, lastCheck: "2026-12-22")
    #expect(rows(checked)?.last == StepRow(step: .edgeCheck, state: "done", date: "2026-12-22"))
  }

  @Test func noBuiltInDisplayReplacesTheStepsWithItsCard() throws {
    let state = home(.noBuiltInDisplay, published: [try publishedProfile()], seed: try seed("2026-12-20"))
    #expect(state.content == .blocked(.noBuiltInDisplay))
    #expect(state.name == "MacBook Pro 14-inch M5 (mini-LED)")
    #expect(state.detail == "Mac17,2 · macOS 26.2")
    #expect(state.source == nil && state.trust == nil && state.ladder.isEmpty)
    #expect(state.sourceLine == "No built-in display, so no outline to name.")
  }

  @Test func aScaledDisplayAndNoNotchShowTheirCardsAndStillNameTheOutline() throws {
    let scaled = display(mode: (3600, 2338), points: (1800, 1169))
    let s = home(.scaled(scaled), published: [try publishedProfile()])
    #expect(s.content == .blocked(.scaled))
    #expect(s.source == .published("Mac17,2-3024x1964-hand-fit-2026-11-07"))
    let flat = display(notch: false)
    let n = home(.noNotch(flat))
    #expect(n.content == .blocked(.noNotch))
    #expect(n.source == .neither && n.trust == .reported)
  }

  @Test func aModelTheCatalogueLacksIsThisMac() {
    let state = home(.noBuiltInDisplay, model: "Mac99,9")
    #expect(state.name == "This Mac")
    #expect(state.detail == "Mac99,9 · macOS 26.2")
  }

  @Test func readingFindsTheSeedAndHoleFitSavedInTheFolder() throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let read = { HomeState.read(verdict: .ready(display()), seeds: folder, macOS: "macOS 26.2", published: []) }
    #expect(read().source == .neither)
    _ = try saveSeed(try seed("2026-12-20"), in: folder)
    _ = try saveHoleSeed(try holeSeed("2026-12-21"), in: folder)
    let state = read()
    #expect(state.source == .seed)
    #expect(rows(state)?.first?.date == "2026-12-21")
  }

  /// The edge check's date is the newest record in the checks folder made on this display, and none without a folder.
  @Test func readingFindsTheNewestEdgeCheckRecordInTheChecksFolder() throws {
    let seeds = try temporaryFolder()
    let checks = try temporaryFolder()
    defer {
      try? FileManager.default.removeItem(at: seeds)
      try? FileManager.default.removeItem(at: checks)
    }
    let profile = try publishedProfile()
    let read = { (folder: URL?) in
      HomeState.read(
        verdict: .ready(display()), seeds: seeds, checks: folder, macOS: "macOS 26.2", published: [profile])
    }
    #expect(rows(read(checks))?.last == StepRow(step: .edgeCheck, state: "not done yet"))
    for date in ["2026-12-18", "2026-12-21"] {
      var marking = CheckMarking(segments: [.topEdge], judgeable: true)
      _ = marking.press(.confirm)
      _ = marking.press(.fits)
      let record = try marking.record(
        of: profile, mode: VisualCheck.Mode(framebufferWidth: 3024, framebufferHeight: 1964, native: true, scale: 2),
        osBuild: "25B78", handle: "tester", date: date, style: .crisp)
      _ = try saveCheckRecord(record, in: checks)
    }
    #expect(rows(read(checks))?.last == StepRow(step: .edgeCheck, state: "done", date: "2026-12-21"))
    #expect(rows(read(nil))?.last == StepRow(step: .edgeCheck, state: "not done yet"))
  }
}
