import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import NotchedMeasure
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
        StepRow(step: .screenCorners, state: "not set yet"),
        StepRow(step: .measure, state: "optional"),
        // the seed saved here is a file Results lists; the published profile came with Notched and is none
        StepRow(step: .results, state: "1 file"),
      ])
  }

  @Test func aSeedAloneIsTheOutlineAtSeed() throws {
    let state = home(.ready(display()), seed: try seed("2026-12-20"))
    #expect(state.source == .seed)
    #expect(state.trust == .seed && lit(state) == [.seed])
    #expect(state.profileID == nil)
    #expect(rows(state)?.first == StepRow(step: .notchOutline, state: "done", date: "2026-12-20"))
  }

  /// A seed with `corners` saved on `day` by the Screen corners step alone, over a notch fitted on 2026-12-01.
  private func seedWith(corners: PanelCorners?, on day: String) throws -> Profile {
    try seed("2026-12-01").savingScreenCorners(corners, date: day, contributor: "tester")
  }

  private let round = PanelCorner(curve: .circular, radius: 60)

  /// With four, two, and no corners saved, the home row says how many are set and gives the day they were saved; the
  /// notch's own day does not move with them.
  @Test func theScreenCornersRowSaysHowManyAreSetAndWhen() throws {
    let four = PanelCorners(topLeft: round, topRight: round, bottomLeft: .square, bottomRight: round)
    let two = PanelCorners(topLeft: round, bottomRight: .square)
    for (corners, state) in [(four, "4 of 4 set"), (two, "2 of 4 set"), (nil, "none set")] as [(PanelCorners?, String)]
    {
      let saved = try seedWith(corners: corners, on: "2026-12-20")
      let shown = try #require(rows(home(.ready(display()), seed: saved)))
      #expect(shown[0] == StepRow(step: .notchOutline, state: "done", date: "2026-12-01"), "\(state)")
      #expect(shown[1] == StepRow(step: .screenCorners, state: state, date: "2026-12-20"), "\(state)")
    }
    // a seed that never stated corners has no day to give for them
    #expect(rows(home(.ready(display()), seed: try seed("2026-12-01")))?[1].date == nil)
  }

  /// A whole fit saves its corners with it, on the fit's own day.
  @Test func cornersSavedWithTheFitAreDatedByTheFit() throws {
    var wholeFit = try seed("2026-12-05")
    wholeFit.panel = PanelConstruction(corners: PanelCorners(topLeft: round, topRight: round))
    let row = try #require(rows(home(.ready(display()), seed: wholeFit))?[1])
    #expect(row == StepRow(step: .screenCorners, state: "2 of 4 set", date: "2026-12-05"))
  }

  /// With no seed the row says so and does not run: the corners are saved into the seed.
  @Test func screenCornersNeedASeedToSaveInto() throws {
    let none = home(.ready(display()))
    #expect(rows(none)?[1].unavailableReason == HomeStep.noSeed)
    #expect(homeKeyAction(keyCode: 19, characters: "2", content: none.content) == nil)
    let seeded = home(.ready(display()), seed: try seed("2026-12-01"))
    #expect(rows(seeded)?[1].unavailableReason == nil)
    #expect(homeKeyAction(keyCode: 19, characters: "2", content: seeded.content) == .run(.screenCorners))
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
        StepRow(step: .notchOutline, state: "not done yet"),
        StepRow(step: .screenCorners, state: "not set yet", unavailableReason: HomeStep.noSeed),
        StepRow(step: .measure, state: "optional"),
        StepRow(step: .results, state: "no files yet"),
      ])
  }

  /// Screen corners starts on the first rounded corner, so on a screen whose every corner macOS reports square its row
  /// is dimmed with the reason, and its key runs nothing; one rounded corner is enough to run it.
  @Test func screenCornersCannotRunWhenEveryCornerIsSquare() throws {
    let square = home(.ready(display()), screenCorners: squareCorners)
    #expect(
      rows(square) == [
        StepRow(step: .notchOutline, state: "not done yet"),
        StepRow(step: .screenCorners, state: "not set yet", unavailableReason: HomeStep.noRoundedCorner),
        StepRow(step: .measure, state: "optional"),
        StepRow(step: .results, state: "no files yet"),
      ])
    #expect(homeKeyAction(keyCode: 19, characters: "2", content: square.content) == nil)
    #expect(homeKeyAction(keyCode: 18, characters: "1", content: square.content) == .run(.notchOutline))
    var oneRound = squareCorners
    oneRound[.bottomLeft] = .typical
    let round = home(.ready(display()), seed: try seed("2026-12-20"), screenCorners: oneRound)
    #expect(rows(round)?[1] == StepRow(step: .screenCorners, state: "not set yet"))
    #expect(homeKeyAction(keyCode: 19, characters: "2", content: round.content) == .run(.screenCorners))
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

  /// Measure is optional: no session yet reads "optional", the day of the newest session reads "done", and a session
  /// that stopped before its last answer reads "in progress", says how far it got, and its button goes on with it.
  @Test func measureIsOptionalDoneOrInProgress() throws {
    let none = rows(home(.ready(display())))?.first { $0.step == .measure }
    #expect(none == StepRow(step: .measure, state: "optional"))
    #expect(none?.buttonTitle("Measure") == "Measure")
    let done = rows(home(.ready(display()), measure: MeasureHistory(lastDate: "2026-12-27")))?.first {
      $0.step == .measure
    }
    #expect(done == StepRow(step: .measure, state: "done", date: "2026-12-27"))
    let saved = SavedSession(date: "2026-12-28", completed: 12, total: 80)
    let history = MeasureHistory(lastDate: "2026-12-28", unfinished: saved)
    let going = rows(home(.ready(display()), measure: history))?.first { $0.step == .measure }
    #expect(going?.state == "in progress" && going?.date == "2026-12-28" && going?.resumes == true)
    #expect(going?.detail == "A session stopped with 12 of 80 answers saved. Go on from there.")
    #expect(going?.buttonTitle("Measure") == "Continue measuring")
    #expect(going?.unavailableReason == nil, "Measure is never dimmed: its own window says what a session lacks")
  }

  @Test func aBlockedHomeHasNoMeasureRow() {
    for verdict in [DisplayVerdict.noBuiltInDisplay, .noNotch(display(notch: false)), .scaled(display())] {
      #expect(rows(home(verdict, measure: MeasureHistory(lastDate: "2026-12-27"))) == nil)
    }
  }
}
