import AppKit
import CoreGraphics
import Foundation
import ImageIO
import NotchFitCore
import NotchedCore
import NotchedMac
import NotchedMeasure
import NotchedProfiles
import Rigging
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import NotchFit
@testable import NotchedApp
@testable import NotchedMeasure

/// The Application Support folder of a test: `Notched/seeds`, `Notched/measured` and `Notched/checks` in a folder of its
/// own, removed with it.
private final class Support {
  let root: URL
  var seeds: URL { SeedsFolder.url(applicationSupport: root) }
  var measured: URL { ResultsState.measuredFolder(beside: seeds) }
  var checks: URL { VisualCheckFolder.url(applicationSupport: root) }

  init() throws { root = try temporaryFolder() }
  deinit { try? FileManager.default.removeItem(at: root) }

  func write(_ text: String, to name: String, in folder: URL) throws {
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try Data(text.utf8).write(to: folder.appendingPathComponent(name))
  }

  /// A seed saved as NotchFit saves one, twice so a `.previous` copy stays beside it.
  func saveSeeds() throws {
    _ = try saveSeed(try seed("2026-12-19"), in: seeds)
    _ = try saveSeed(try seed("2026-12-20"), in: seeds)
  }

  func saveHole() throws { _ = try saveHoleSeed(try holeSeed("2026-12-21"), in: seeds) }

  /// A measured profile in the measured folder, as a person leaves Measure's export there, under the name Measure
  /// proposes: the profile's id.
  @discardableResult
  func saveMeasured(product: Int = 41052) throws -> URL {
    let profile = try measuredFile(product: product)
    let url = measured.appendingPathComponent("\(profile.id).json")
    try FileManager.default.createDirectory(at: measured, withIntermediateDirectories: true)
    try Data(try profile.fileBytes()).write(to: url)
    return url
  }

  func saveProbe() throws { try write("{}", to: "Mac17,2-3024x1964.probe.json", in: seeds) }

  @discardableResult
  func saveCheck(date: String = "2026-12-22") throws -> URL {
    let profile = try seed("2026-12-20")
    let record = try VisualCheck(
      of: profile, mode: .init(framebufferWidth: 3024, framebufferHeight: 1964, native: true, scale: 2),
      osBuild: "25A1", handle: "tester", date: date, style: .crisp,
      segments: [
        VisualCheckEntry(segment: .topEdge, result: .fits),
        VisualCheckEntry(segment: .cutoutBottom, result: .doesNotFit, misfit: .gap),
        VisualCheckEntry(segment: .cornerTopLeft, result: .notChecked),
      ])
    try FileManager.default.createDirectory(at: checks, withIntermediateDirectories: true)
    return try VisualCheckFolder.save(Data(try record.fileBytes()), for: record, in: checks)
  }

  func read() -> ResultsState { ResultsState.read(name: "MacBook Pro", key: macKey, seeds: seeds) }
}

/// A valid profile above a seed for Mac17,2: a measured one, which no bundled file is for this display.
private func measuredFile(product: Int = 41052) throws -> Profile {
  var profile = try seed("2026-12-24")
  profile.key.displayProduct = product
  profile.id = "Mac17,2-3024x1964-measured-2026-12-24" + (product == 41052 ? "" : "-\(product)")
  profile.status = .measured
  profile.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
  profile.measurements = [
    Measurement(method: .edgeIntegration, version: "0.0.0", date: "2026-12-24", contributor: "tester")
  ]
  profile.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
  profile.contour = profile.contour.map { ContourVertex(x: $0.x, y: $0.y, sigma: 0.25) }
  return try profile.sealed()
}

private let unreadableText = "{ this is not a profile"

/// What the Results screen reads: one row for each saved file, each with one line on what it is good for, and a file
/// that cannot be read as a row of its own.
@Suite struct ResultsReadTests {
  @Test func withNoFileThereAreNoRowsAndNothingToStartOver() throws {
    let support = try Support()
    let state = support.read()
    #expect(state.rows.isEmpty && state.removal.isEmpty)
    #expect(!state.canStartOver)
  }

  @Test func oneFileIsOneRowWithItsLine() throws {
    let support = try Support()
    _ = try saveSeed(try seed("2026-12-20"), in: support.seeds)
    let state = support.read()
    #expect(
      state.rows == [
        ResultRow(kind: .seed, file: seedURL(macKey, in: support.seeds), state: "seed", date: "2026-12-20")
      ])
    #expect(state.rows.first?.goodFor == ResultRow.Kind.seed.goodFor)
    #expect(state.removal == [seedURL(macKey, in: support.seeds)])
  }

  /// A seed, a hole fit, a measured profile and a check record: one row each, in that order, each with its own line.
  @Test func everyKindIsARowWithItsOwnLine() throws {
    let support = try Support()
    try support.saveSeeds()
    try support.saveHole()
    let measured = try support.saveMeasured()
    try support.saveCheck()
    let state = support.read()
    #expect(state.rows.map(\.kind) == [.seed, .holeFit, .measured, .check])
    #expect(state.rows.map(\.state) == ["seed", "hole fit", "measured", "1 of 2 fit"])
    #expect(state.rows.map(\.date) == ["2026-12-20", "2026-12-21", "2026-12-24", "2026-12-22"])
    let lines = state.rows.map(\.goodFor)
    #expect(Set(lines).count == 4, "each kind says its own line: \(lines)")
    #expect(lines == ResultRow.Kind.allCases.map(\.goodFor))
    #expect(state.rows.map(\.file.lastPathComponent).contains(measured.lastPathComponent))
    #expect(state.files == state.rows.map(\.file))
  }

  @Test func aFileThatCannotBeReadIsARowWithItsReason() throws {
    let support = try Support()
    _ = try saveSeed(try seed("2026-12-20"), in: support.seeds)
    try support.write(unreadableText, to: "Mac17,2-3024x1964.hole.json", in: support.seeds)
    try support.write(unreadableText, to: "Mac17,2-3024x1964-measured-2026-12-24.json", in: support.measured)
    try support.write(
      unreadableText, to: "Mac17,2-3024x1964-hand-fit-2026-12-20.2026-12-22.tester.check.json", in: support.checks)
    let state = support.read()
    #expect(state.rows.map(\.kind) == [.seed, .holeFit, .measured, .check])
    #expect(state.rows.map(\.state) == ["seed", "unreadable", "unreadable", "unreadable"])
    for row in state.rows.dropFirst() {
      let reason = try #require(row.unreadable, "\(row.kind): no reason")
      #expect(!reason.isEmpty)
      #expect(row.goodFor == ResultRow.unreadableGoodFor(row.kind))
    }
    // Start over removes the seed, the hole file and the record, which are this display's own; an unreadable file in
    // the measured folder may be a person's export, so it stays
    #expect(state.removal.map(\.lastPathComponent).sorted().count == 3)
    #expect(!state.removal.map(\.lastPathComponent).contains("Mac17,2-3024x1964-measured-2026-12-24.json"))
  }

  /// The unreadable row says what Start over does with the file, and that is what it does.
  @Test func anUnreadableRowSaysWhatStartOverDoesWithItAndThatIsWhatItDoes() throws {
    #expect(ResultRow.unreadableGoodFor(.measured).hasSuffix("Start over keeps it."))
    for kind in [ResultRow.Kind.seed, .holeFit, .check] {
      #expect(ResultRow.unreadableGoodFor(kind).hasSuffix("Start over removes it."), "\(kind)")
    }
    let support = try Support()
    try support.write(unreadableText, to: seedFileName(macKey), in: support.seeds)
    try support.write(unreadableText, to: "Mac17,2-3024x1964-measured-2026-12-24.json", in: support.measured)
    let state = support.read()
    let removed = Set(state.removal.map(\.lastPathComponent))
    for row in state.rows {
      #expect(
        removed.contains(row.file.lastPathComponent) == (row.kind != .measured), "\(row.kind): \(row.goodFor)")
    }
  }

  @Test func aSeedThatIsNotAProfileIsUnreadableNotMissing() throws {
    let support = try Support()
    try support.write(unreadableText, to: seedFileName(macKey), in: support.seeds)
    let row = try #require(support.read().rows.first)
    #expect(row.kind == .seed && row.state == "unreadable" && row.unreadable != nil)
  }

  /// Only this display's files, and no companion or other record, make a row.
  @Test func otherDisplaysAndCompanionsAreNoRows() throws {
    let support = try Support()
    try support.saveSeeds()
    try support.saveProbe()
    // a valid profile of this display that is no more than a seed is a copy, not a result of its own
    let copy = Data(try seed("2026-12-18").fileBytes())
    try FileManager.default.createDirectory(at: support.measured, withIntermediateDirectories: true)
    try copy.write(to: support.measured.appendingPathComponent("Mac17,2-3024x1964.backup.json"))
    try support.write(unreadableText, to: "Mac99,9-100x100.json", in: support.seeds)
    try support.write(unreadableText, to: "Mac99,9-100x100-hand-fit.tester.check.json", in: support.checks)
    try support.write("not a check", to: "notes.txt", in: support.checks)
    let state = support.read()
    #expect(state.rows.map(\.kind) == [.seed])
  }

  /// A profile above a seed that another display of the same model and size saved is that display's result.
  @Test func aMeasuredProfileOfAnotherDisplayOfTheSameSizeIsNoRow() throws {
    let support = try Support()
    try support.saveMeasured(product: 99)
    #expect(support.read().rows.isEmpty)
    let mine = try support.saveMeasured()
    #expect(support.read().rows.map(\.file) == [mine])
  }

  /// A measured profile in the seeds folder is skipped, and named, by every `notched` command: it is not where an
  /// export belongs, so it is no row.
  @Test func aProfileAboveASeedInTheSeedsFolderIsNoMeasuredRow() throws {
    let support = try Support()
    try support.write(
      String(decoding: try measuredFile().fileBytes(), as: UTF8.self), to: "Mac17,2-3024x1964.measured.json",
      in: support.seeds)
    #expect(support.read().rows.isEmpty)
  }

  @Test func theMeasuredLineMakesNoClaimTheCommandLineContradicts() {
    #expect(!ResultRow.Kind.measured.goodFor.contains("Wins over"))
    #expect(ResultRow.Kind.measured.goodFor.contains("notched contribute"))
  }

  @Test func theMeasuredFolderIsBesideTheSeeds() {
    let support = URL(fileURLWithPath: "/Users/someone/Library/Application Support", isDirectory: true)
    #expect(
      ResultsState.measuredFolder(beside: SeedsFolder.url(applicationSupport: support)).path
        == "/Users/someone/Library/Application Support/Notched/measured")
  }

  /// The card draws the first rows and says how many it did not; Reveal in Finder and Start over still hold them all.
  @Test @MainActor func manyRowsAreCappedAndTheRestCounted() throws {
    let support = try Support()
    try support.saveSeeds()
    try support.saveHole()
    try support.saveMeasured()
    for day in 10..<18 { try support.saveCheck(date: "2026-12-\(day)") }
    let state = support.read()
    #expect(state.rows.count == 3 + 8)
    #expect(state.shownRows == Array(state.rows.prefix(ResultsState.maxRows)))
    #expect(state.hiddenCount == state.rows.count - ResultsState.maxRows)
    #expect(state.files.count == state.rows.count, "Reveal in Finder selects every file")
    #expect(state.removal.count > ResultsState.maxRows, "Start over still lists every file")
    #expect(ResultsCard.moreNote(6) == "and 6 more. Reveal in Finder selects them all.")
  }

  /// Start over removes this display's seed, hole file, the copies beside them, the probe's answers and its check
  /// records, and nothing else.
  @Test func startOverListsTheseFilesAndNotAMeasuredProfile() throws {
    let support = try Support()
    try support.saveSeeds()
    try support.saveHole()
    try support.saveHole()
    try support.saveProbe()
    _ = try support.saveMeasured()
    let check = try support.saveCheck()
    let names = Set(support.read().removal.map(\.lastPathComponent))
    #expect(
      names == [
        "Mac17,2-3024x1964.json", "Mac17,2-3024x1964.previous.json", "Mac17,2-3024x1964.hole.json",
        "Mac17,2-3024x1964.hole.previous.json", "Mac17,2-3024x1964.probe.json", check.lastPathComponent,
      ])
  }

  /// Measure names the probe's file itself; Results must name the same one or Start over leaves it behind.
  @Test func theProbeRecordIsTheFileMeasureWrites() throws {
    let seeds = URL(fileURLWithPath: "/tmp/seeds", isDirectory: true)
    Storage.$rootOverride.withValue(seeds.deletingLastPathComponent()) {
      #expect(Storage.probeRecordURL(macKey) == ResultsState.probeRecordURL(macKey, in: Storage.seeds))
    }
  }

  @Test func theChecksFolderIsBesideTheSeedsAsTheCheckFolderPlacesIt() throws {
    let support = URL(fileURLWithPath: "/Users/someone/Library/Application Support", isDirectory: true)
    #expect(
      ResultsState.checksFolder(beside: SeedsFolder.url(applicationSupport: support))
        == VisualCheckFolder.url(applicationSupport: support))
  }

  /// The home screen's rows agree with each other: a saved seed alone, or a hole fit alone, is the outline done and one
  /// file in Results, never the outline done beside "no files yet".
  @Test func theHomeRowCountsTheFiles() throws {
    func rows(_ support: Support) throws -> [HomeStep: StepRow] {
      let state = HomeState.read(
        verdict: .ready(display()), seeds: support.seeds, macOS: "macOS 26.2", published: [])
      guard case .steps(_, let rows) = state.content else { throw CocoaError(.fileReadUnknown) }
      return Dictionary(uniqueKeysWithValues: rows.map { ($0.step, $0) })
    }
    let support = try Support()
    #expect(try rows(support)[.notchOutline]?.state == "not done yet")
    #expect(try rows(support)[.results]?.state == "no files yet")
    _ = try saveSeed(try seed("2026-12-20"), in: support.seeds)
    #expect(try rows(support)[.notchOutline]?.state == "done")
    #expect(try rows(support)[.results]?.state == "1 file")
    try support.saveCheck()
    try support.write(unreadableText, to: "Mac17,2-3024x1964-measured-2026-12-24.json", in: support.measured)
    #expect(try rows(support)[.results]?.state == "3 files")

    let hole = try Support()
    try hole.saveHole()
    #expect(try rows(hole)[.notchOutline]?.state == "done")
    #expect(try rows(hole)[.results]?.state == "1 file")
  }
}

/// A router over a Results screen on the files of a folder of its own, counting what it reveals and removes.
@MainActor private final class Rig {
  let support: Support
  var shown: [ResultsState] = []
  var revealed: [[URL]] = []
  var removals: [[URL]] = []
  var homes: [HomeState] = []
  /// What removing says went wrong, one line per file.
  var failures: [String] = []
  private(set) var router: AppRouter!

  init(published: [Profile] = []) throws {
    support = try Support()
    let support = support
    router = AppRouter(
      readHome: {
        HomeState.read(
          verdict: .ready(display()), seeds: support.seeds, macOS: "macOS 26.2", published: published)
      }, showHome: { [unowned self] state, _ in homes.append(state) }, hideHome: {}, startStep: { _, _ in },
      bringToFront: {}, startMeasure: { _ in },
      results: ResultsPorts(
        read: { ResultsState.read(name: $0, key: $1, seeds: support.seeds) },
        show: { [unowned self] in shown.append($0) }, reveal: { [unowned self] in revealed.append($0) },
        remove: { [unowned self] urls in
          removals.append(urls)
          return failures.isEmpty ? ResultsState.remove(urls) : failures
        }))
    router.launch()
  }

  var results: ResultsState? {
    if case .results(let state) = router.screen { state } else { nil }
  }
}

/// The screen as the router runs it: opened from home, Reveal in Finder, and Start over, which asks once, says what it
/// removes, keeps what it did not list, and comes home read again.
@Suite struct ResultsRouterTests {
  @Test @MainActor func theResultsStepOpensTheScreenAndHomeWaits() throws {
    let rig = try Rig()
    try rig.support.saveSeeds()
    rig.router.run(.results)
    let state = try #require(rig.results)
    #expect(state.name == "MacBook Pro 14-inch M5 (mini-LED)" && state.rows.map(\.kind) == [.seed])
    #expect(rig.shown == [state])
    // a step that runs from home is not run from here
    rig.router.run(.notchOutline)
    #expect(rig.router.screen == .results(state))
  }

  @Test @MainActor func closingComesHomeReadAgain() throws {
    let rig = try Rig()
    rig.router.run(.results)
    try rig.support.saveSeeds()
    rig.router.closeResults()
    #expect(rig.homes.count == 2)
    guard case .home(let home) = rig.router.screen, case .steps(_, let rows) = home.content else {
      Issue.record("home does not show")
      return
    }
    #expect(rows.first { $0.step == .results }?.state == "1 file")
  }

  @Test @MainActor func revealSelectsEveryFileInFinderAndNothingWhenThereIsNone() throws {
    let rig = try Rig()
    rig.router.run(.results)
    rig.router.reveal()
    #expect(rig.revealed.isEmpty, "no file, nothing to reveal")
    rig.router.closeResults()
    try rig.support.saveSeeds()
    try rig.support.saveHole()
    rig.router.run(.results)
    rig.router.reveal()
    #expect(rig.revealed == [[seedURL(macKey, in: rig.support.seeds), holeSeedURL(macKey, in: rig.support.seeds)]])
  }

  @Test @MainActor func startOverAsksOnceAndRemovesNothingUntilTheSecondAnswer() throws {
    let rig = try Rig()
    try rig.support.saveSeeds()
    try rig.support.saveCheck()
    rig.router.run(.results)
    rig.router.startOver()
    let asked = try #require(rig.results)
    #expect(asked.asking && rig.removals.isEmpty)
    #expect(try files(in: rig.support.seeds).count == 2)
    #expect(rig.shown.last == asked)
    rig.router.startOver()
    #expect(rig.removals.count == 1)
    #expect(try files(in: rig.support.seeds).isEmpty)
    #expect(try files(in: rig.support.checks).isEmpty)
  }

  @Test @MainActor func keepingAnswersNoAndRemovesNothing() throws {
    let rig = try Rig()
    try rig.support.saveSeeds()
    rig.router.run(.results)
    rig.router.startOver()
    rig.router.keepFiles()
    #expect(rig.results?.asking == false && rig.removals.isEmpty)
    #expect(try files(in: rig.support.seeds).count == 2)
    // asking again asks again: nothing was answered yes
    rig.router.startOver()
    #expect(rig.results?.asking == true && rig.removals.isEmpty)
  }

  @Test @MainActor func startOverWithNothingToRemoveDoesNothing() throws {
    let rig = try Rig()
    rig.router.run(.results)
    rig.router.startOver()
    #expect(rig.results?.asking == false && rig.shown.count == 1)
  }

  /// A profile that came with Notched is never listed or removed, and a measured profile and the session logs stay.
  @Test @MainActor func startOverKeepsABundledProfileAMeasuredOneAndTheLogs() throws {
    let bundled = try publishedProfile()
    let rig = try Rig(published: [bundled])
    try rig.support.saveSeeds()
    let measured = try rig.support.saveMeasured()
    let log = rig.support.root.appendingPathComponent("Notched Measure/sessions/2026-12-23-1.jsonl")
    try FileManager.default.createDirectory(
      at: log.deletingLastPathComponent(), withIntermediateDirectories: true)
    try Data("log".utf8).write(to: log)
    rig.router.run(.results)
    rig.router.startOver()
    rig.router.startOver()
    #expect(FileManager.default.fileExists(atPath: measured.path))
    #expect(FileManager.default.fileExists(atPath: log.path))
    #expect(try files(in: rig.support.seeds).isEmpty)
    #expect(try files(in: rig.support.measured) == [measured.lastPathComponent])
    guard case .home(let home) = rig.router.screen else {
      Issue.record("not home")
      return
    }
    #expect(home.source == .published(bundled.id), "the bundled profile still names the outline")
    #expect(BundledProfiles.profile(for: macKey)?.id == bundled.id)
  }

  @Test @MainActor func afterTheRemovalHomeIsReadAgain() throws {
    let rig = try Rig()
    try rig.support.saveSeeds()
    rig.router.launch()
    rig.router.run(.results)
    rig.router.startOver()
    rig.router.startOver()
    guard case .home(let home) = rig.router.screen, case .steps(_, let rows) = home.content else {
      Issue.record("not home")
      return
    }
    #expect(rows.first?.state == "not done yet" && rows.first { $0.step == .results }?.state == "no files yet")
    #expect(home.source == .neither)
  }

  /// A file that will not go stays on the screen, read again, and the card says which and why.
  @Test @MainActor func aRemovalThatFailsStaysAndSaysWhich() throws {
    let rig = try Rig()
    try rig.support.saveSeeds()
    rig.failures = ["Mac17,2-3024x1964.json: not permitted."]
    rig.router.run(.results)
    rig.router.startOver()
    rig.router.startOver()
    let state = try #require(rig.results)
    #expect(!state.asking && state.notice == "Not removed: Mac17,2-3024x1964.json: not permitted.")
    #expect(state.rows.map(\.kind) == [.seed], "read again: the seed is still there")
  }

  @Test @MainActor func startOverFromHomeOrWithoutAScreenDoesNothing() throws {
    let rig = try Rig()
    try rig.support.saveSeeds()
    rig.router.startOver()
    rig.router.reveal()
    rig.router.keepFiles()
    rig.router.closeResults()
    #expect(rig.removals.isEmpty && rig.revealed.isEmpty && rig.shown.isEmpty)
  }

  @Test @MainActor func removingReallyRemovesAndReportsAFileThatWillNot() throws {
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let there = folder.appendingPathComponent("a.json")
    try Data("x".utf8).write(to: there)
    let gone = folder.appendingPathComponent("gone.json")
    let failed = ResultsState.remove([there, gone])
    #expect(!FileManager.default.fileExists(atPath: there.path))
    #expect(failed.count == 1 && failed[0].hasPrefix("gone.json: "))
  }
}

/// What a key does on the Results screen.
@Suite struct ResultsKeyTests {
  private func state(rows: Bool, asking: Bool = false) -> ResultsState {
    let file = URL(fileURLWithPath: "/Users/someone/seed.json")
    return ResultsState(
      name: "Mac", key: macKey, rows: rows ? [ResultRow(kind: .seed, file: file, state: "seed")] : [],
      removal: rows ? [file] : [], asking: asking)
  }

  @Test func eachKeyDoesItsOneThing() {
    let full = state(rows: true)
    #expect(resultsKeyAction(keyCode: 53, characters: "\u{1b}", state: full) == .home)
    #expect(resultsKeyAction(keyCode: 3, characters: "f", state: full) == .reveal)
    #expect(resultsKeyAction(keyCode: 3, characters: "F", state: full) == .reveal)
    #expect(resultsKeyAction(keyCode: 15, characters: "r", state: full) == .startOver)
    #expect(resultsKeyAction(keyCode: 1, characters: "s", state: full) == nil, "S is Remove, on the card that asks")
    #expect(resultsKeyAction(keyCode: 36, characters: "\r", state: full) == .reveal, "Return presses Reveal in Finder")
  }

  @Test func whileAskingEscAndReturnKeepAndSRemoves() {
    let asking = state(rows: true, asking: true)
    #expect(resultsKeyAction(keyCode: 53, characters: "\u{1b}", state: asking) == .keep)
    #expect(resultsKeyAction(keyCode: 36, characters: "\r", state: asking) == .keep)
    #expect(resultsKeyAction(keyCode: 76, characters: "\r", state: asking) == .keep)
    #expect(resultsKeyAction(keyCode: 1, characters: "s", state: asking) == .startOver)
    #expect(resultsKeyAction(keyCode: 15, characters: "r", state: asking) == nil)
    #expect(resultsKeyAction(keyCode: 3, characters: "f", state: asking) == nil)
  }

  @Test func aKeyThatWouldDoNothingIsNoKey() {
    let none = state(rows: false)
    #expect(resultsKeyAction(keyCode: 3, characters: "f", state: none) == nil)
    #expect(resultsKeyAction(keyCode: 15, characters: "r", state: none) == nil)
    #expect(resultsKeyAction(keyCode: 53, characters: "\u{1b}", state: none) == .home)
    #expect(resultsKeyAction(keyCode: 36, characters: "\r", state: none) == .home, "Home is the filled button")
  }

  @Test func aHeldKeyDoesNothing() {
    let full = state(rows: true)
    #expect(resultsKeyAction(keyCode: 53, characters: "\u{1b}", isRepeat: true, state: full) == nil)
    #expect(resultsKeyAction(keyCode: 3, characters: "f", isRepeat: true, state: full) == nil)
    #expect(
      resultsKeyAction(keyCode: 36, characters: "\r", isRepeat: true, state: state(rows: true, asking: true)) == nil)
  }
}

private let smallScreen = CGRect(x: 0, y: 0, width: 1470, height: 956)
private let smallVisible = CGRect(x: 0, y: 80, width: 1470, height: 956 - 38 - 80)

/// Every state of the screen, each with the longest words it can hold.
@MainActor private func everyResults() throws -> [(name: String, state: ResultsState)] {
  let long = Support.longName
  func make(_ rows: [ResultRow], removal: [URL]? = nil, asking: Bool = false, notice: String? = nil)
    -> ResultsState
  {
    ResultsState(
      name: "MacBook Pro 14-inch M5 (mini-LED)", key: macKey, rows: rows, removal: removal ?? rows.map(\.file),
      asking: asking, notice: notice)
  }
  let folder = URL(fileURLWithPath: "/Users/someone/Library/Application Support/Notched/seeds", isDirectory: true)
  func row(_ kind: ResultRow.Kind, _ name: String, _ state: String, date: String? = nil, why: String? = nil)
    -> ResultRow
  {
    ResultRow(kind: kind, file: folder.appendingPathComponent(name), state: state, date: date, unreadable: why)
  }
  let seed = row(.seed, "Mac17,2-3024x1964.json", "seed", date: "2026-12-20")
  let hole = row(.holeFit, "Mac17,2-3024x1964.hole.json", "hole fit", date: "2026-12-21")
  let measured = row(.measured, "Mac17,2-3024x1964-measured-2026-12-24.json", "measured", date: "2026-12-24")
  let check = row(
    .check, "Mac17,2-3024x1964-hand-fit-2026-12-20.2026-12-22.tester.check.json", "1 of 2 fit", date: "2026-12-22")
  // Visual Check names a record `<profile-id>.<date>.<handle>.check.json`: one file per check, each of its own date
  let checks = [
    ("2026-12-22", "1 of 2 fit"), ("2026-12-23", "2 of 2 fit"), ("2026-12-26", "1 of 2 fit"),
    ("2026-12-29", "2 of 2 fit"),
  ]
  .map { (date: String, state: String) in
    row(.check, "Mac17,2-3024x1964-hand-fit-2026-12-20.\(date).tester.check.json", state, date: date)
  }
  let broken = row(
    .measured, "Mac17,2-3024x1964-measured-2026-12-24.json", "unreadable",
    why: "Mac17,2-3024x1964-measured-2026-12-24.json is not a valid profile: schema: a required field is missing")
  return [
    ("none", make([])),
    ("one", make([seed])),
    ("every", make([seed, hole, measured, check])),
    ("unreadable", make([seed, broken])),
    ("many", make([seed, hole, measured] + checks)),
    ("long name", make([row(.seed, long, "seed", date: "2026-12-20")])),
    ("asking", make([seed, hole, check], removal: [seed.file, hole.file, check.file], asking: true)),
    ("notice", make([seed], notice: "Not removed: Mac17,2-3024x1964.json: you cannot remove it.")),
  ]
}

extension Support {
  fileprivate static let longName = "Mac17,2-3024x1964-" + String(repeating: "hand-fit-", count: 12) + "tester.json"
}

/// The card fits the smallest default display, and reports its buttons where the design puts them.
@Suite struct ResultsLayoutTests {
  @Test @MainActor func everyStateFitsTheSmallestDefaultDisplayAndDrawsNothingPastItsEdge() throws {
    for (name, state) in try everyResults() {
      let card = ResultsCard(state: state)
      let window = HomeWindow.make(card, screen: smallScreen, visible: smallVisible)
      #expect(window.frame.size == NSHostingView(rootView: card).fittingSize, "\(name): the window is the card's size")
      #expect(abs(window.frame.width - HomeCard.width) < 0.5, "\(name): \(window.frame.width) pt wide")
      #expect(window.frame.minY >= smallVisible.minY, "\(name): reaches past the visible frame")
      let image = try renderCard(card, margin: HomeCard.width)
      #expect(try drawnPastTheCard(image, margin: HomeCard.width) == 0, "\(name): something reaches past the edge")
    }
  }

  /// Asking lists what it removes: a longer list makes a taller card, so the list is drawn from the state.
  @Test @MainActor func theQuestionDrawsEveryFileItRemoves() throws {
    let states = try everyResults()
    let two = try #require(states.first { $0.name == "asking" }?.state)
    var more = two
    more.removal += [URL(fileURLWithPath: "/Users/someone/a.json"), URL(fileURLWithPath: "/Users/someone/b.json")]
    let height = { (s: ResultsState) in NSHostingView(rootView: ResultsCard(state: s)).fittingSize.height }
    #expect(height(more) > height(two))
    var fewer = two
    fewer.removal = [two.removal[0]]
    #expect(height(two) > height(fewer))
  }

  /// The card draws `removedNames` and `kept` line by line (the height test above), so these are its text: every file
  /// it removes by name, and what it keeps in words.
  @Test @MainActor func theQuestionNamesEachRemovedFileAndWhatItKeeps() throws {
    let asking = try #require(try everyResults().first { $0.name == "asking" }?.state)
    #expect(
      asking.removedNames == [
        "Mac17,2-3024x1964.json", "Mac17,2-3024x1964.hole.json",
        "Mac17,2-3024x1964-hand-fit-2026-12-20.2026-12-22.tester.check.json",
      ])
    #expect(
      ResultsState.kept == [
        "Profiles published with Notched.", "A measured profile.",
        "Measure's session logs: they are the evidence a profile stands on.",
      ])
  }

  /// Many records never push the buttons past the bottom of the smallest display: the card stops growing at the cap.
  @Test @MainActor func manyRowsDoNotGrowTheCardPastTheCap() throws {
    let states = try everyResults()
    // each row is a file of its own, as the folder holds it: a repeated file is no state the app can show
    for (name, state) in states {
      #expect(Set(state.rows.map(\.file)).count == state.rows.count, "\(name): two rows name one file")
    }
    let height = { (s: ResultsState) in NSHostingView(rootView: ResultsCard(state: s)).fittingSize.height }
    let many = try #require(states.first { $0.name == "many" }?.state)
    #expect(many.hiddenCount == 2)
    var more = many
    more.rows += Array(repeating: many.rows[3], count: 20)
    #expect(height(more) == height(many), "a row past the cap changes nothing but the count")
    var capped = many
    capped.rows = Array(many.rows.prefix(ResultsState.maxRows))
    #expect(height(many) > height(capped), "the count line is drawn")
    #expect(height(more) < smallVisible.height)
  }

  @Test @MainActor func aRowGrowsTheCardByItsLines() throws {
    let states = try everyResults()
    let height = { (s: ResultsState) in NSHostingView(rootView: ResultsCard(state: s)).fittingSize.height }
    let one = try #require(states.first { $0.name == "one" }?.state)
    let every = try #require(states.first { $0.name == "every" }?.state)
    #expect(height(every) > height(one))
  }

  @Test @MainActor func theButtonsAreOnOneRowAtTheBottomRightThePrimaryRightmost() throws {
    let states = try everyResults()
    func buttons(_ name: String) throws -> [String: CGRect] {
      let state = try #require(states.first { $0.name == name }?.state)
      var found: [String: CGRect] = [:]
      for (part, rect) in cardFrames(of: ResultsCard(state: state)) {
        if case .button(let title) = part { found[title] = rect }
      }
      return found
    }
    let listing = try buttons("every")
    #expect(Set(listing.keys) == ["Home", "Start over", "Reveal in Finder"])
    let order = listing.sorted { $0.value.minX < $1.value.minX }.map(\.key)
    #expect(order == ["Home", "Start over", "Reveal in Finder"], "the primary is rightmost")
    #expect(Set(listing.values.map { $0.midY.rounded() }).count == 1)
    let width = NSHostingView(rootView: ResultsCard(state: try #require(states.first { $0.name == "every" }?.state)))
      .fittingSize.width
    #expect(abs(try #require(listing["Reveal in Finder"]).maxX - (width - NotchCard.padding)) < 0.01)
    #expect(Set(try buttons("asking").keys) == ["Remove", "Keep"])
    // with no file there is nothing to reveal and nothing to remove: those buttons are not drawn
    #expect(Set(try buttons("none").keys) == ["Home"])
  }

  @Test @MainActor func theButtonNamesAreVerbsWithNoEllipsis() {
    for title in [
      ResultsState.homeTitle, ResultsState.revealTitle, ResultsState.startOverTitle, ResultsState.removeTitle,
      ResultsState.keepTitle,
    ] {
      #expect(!title.hasSuffix("…") && !title.hasSuffix("..."))
    }
  }
}

@MainActor private func cardFrames(of view: some View) -> [CardPart: CGRect] {
  var found: [CardPart: CGRect] = [:]
  let host = NSHostingView(rootView: view.onPreferenceChange(CardFrames.self) { found = $0 })
  host.frame = CGRect(origin: .zero, size: host.fittingSize)
  let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
  window.contentView = host
  host.layoutSubtreeIfNeeded()
  RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
  return found
}

@MainActor private func renderCard(_ view: some View, margin: Double = 20) throws -> CGImage {
  let renderer = ImageRenderer(content: view.padding(margin).transaction { $0.animation = nil })
  renderer.scale = 2
  return try #require(renderer.cgImage)
}

/// How many pixels of the clear space round the card hold anything drawn.
private func drawnPastTheCard(_ image: CGImage, margin points: Double) throws -> Int {
  let w = image.width
  let h = image.height
  var data = [UInt8](repeating: 0, count: w * h * 4)
  let ctx = try #require(
    CGContext(
      data: &data, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
  ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
  let margin = Int(points * 2)
  var drawn = 0
  for y in 0..<h {
    for x in 0..<w where x < margin || x >= w - margin || y < margin || y >= h - margin {
      if data[(y * w + x) * 4 + 3] != 0 { drawn += 1 }
    }
  }
  return drawn
}

/// The stills for the pull request, written only when `NOTCHED_PR_SHOTS` names a folder.
private let resultsShots: URL? = ProcessInfo.processInfo.environment["NOTCHED_PR_SHOTS"].map {
  URL(fileURLWithPath: $0, isDirectory: true)
}

@Suite(.enabled(if: resultsShots != nil, "set NOTCHED_PR_SHOTS to write the Results screen's stills"), .serialized)
struct ResultsStillTests {
  @Test @MainActor func theResultsScreenInEachState() throws {
    let folder = try #require(resultsShots)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (name, state) in try everyResults() {
      let image = try renderCard(ResultsCard(state: state))
      let url = folder.appendingPathComponent("results-\(name.replacingOccurrences(of: " ", with: "-")).png")
      let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
      CGImageDestinationAddImage(out, image, nil)
      #expect(CGImageDestinationFinalize(out))
    }
  }
}
