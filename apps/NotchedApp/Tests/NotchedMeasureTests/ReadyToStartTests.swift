import AppKit
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import Testing

@testable import NotchedMeasure

/// Measure opens ready to start: a handle is made once and kept, the glass is glossy until changed, the display check
/// shows Checking before every result, and "No reflection?" switches a session to nano-texture before its first answer.
@MainActor
struct ReadyToStartTests {
  /// A hand fit saved as the display's notch seed: the outline a session starts from.
  private static func handFitSeed() throws -> Profile {
    let contour = ReportFixture.evenStart.map { ContourVertex(x: $0.x, y: $0.y, sigma: nil) }
    return try Profile(
      id: "hand-fit", key: DisplayPauseTests.key, fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
      contour: contour, status: .seed, scope: .device,
      measurements: [Measurement(method: .handFit, version: "0.1.0", date: "2026-11-07", contributor: "t")]
    ).sealed()
  }

  /// The built-in display at its panel's own size in Display P3, on this Mac's first screen, if any.
  private static func readyReading() -> BuiltInReading {
    BuiltInReading(facts: DisplayPauseTests.facts(), screen: NSScreen.screens.first, space: DisplayPauseTests.p3)
  }

  /// Runs `body` with defaults of its own, inside a storage root of its own.
  private func withRootAndDefaults(_ body: @MainActor (UserDefaults) async throws -> Void) async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("measure-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    try await Storage.$rootOverride.withValue(dir) { @MainActor in
      let suite = "NotchedMeasureTests.ready.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      try await body(defaults)
    }
  }

  /// A model over `defaults` reading `reader`, drawing on `stage`, told of screen changes on `centre`.
  private func model(
    _ defaults: UserDefaults, reader: DisplayReader, stage: RecordingStage = RecordingStage(),
    centre: NotificationCenter = NotificationCenter(), checkMinimum: Duration = .zero,
    checkWait: @escaping @Sendable (ContinuousClock.Instant) async -> Void = {
      try? await Task.sleep(until: $0, clock: .continuous)
    }
  ) -> AppModel {
    // the caller's storage root
    AppModel(
      defaults: defaults, readDisplay: { reader.reading }, notifications: centre,
      stage: { input, _, _ in
        stage.input = input
        return stage
      }, checkMinimum: checkMinimum, checkWait: checkWait)
  }

  private func reader(_ reading: BuiltInReading? = readyReading()) -> DisplayReader {
    let reader = DisplayReader()
    reader.reading = reading
    return reader
  }

  // MARK: handle and glass

  /// With a saved fit and nothing set, Start needs nothing: the session starts, and its log records the handle made
  /// from the model identifier, behind glossy glass, which is not written.
  @Test(.enabled(if: hasAScreen, "a runner the model starts needs a screen"))
  func withASavedFitAndEmptySettingsASessionStartsWithTheMadeHandle() async throws {
    try await withRootAndDefaults { defaults in
      try Storage.saveSeed(try Self.handFitSeed())
      let model = model(defaults, reader: reader())
      #expect(model.ready && model.seed != nil, "\(model.problem ?? "no seed")")
      #expect(model.sessionNeeds.isEmpty, "\(model.sessionNeeds)")
      let handle = model.handle
      #expect(handle.range(of: #"^test1-1-[a-z0-9]{4}$"#, options: .regularExpression) != nil, "\(handle)")
      #expect(isValidHandle(handle) && defaults.string(forKey: "handle") == handle)
      #expect(model.glass == .glossy && defaults.object(forKey: "glass") == nil, "glossy, and nothing written")
      model.startSession()
      #expect(model.activity == .measuring, "\(model.message ?? "")")
      let logs = Storage.sessionLogs()
      try #require(logs.count == 1)
      let header = try TrialLog.parse([UInt8](try Data(contentsOf: logs[0]))).header
      #expect(header.observer == handle && header.glass == .glossy && header.alignment == .reflection)
      model.leave()
      model.close()
      // a relaunch: the same handle, and still nothing written for the glass
      let again = self.model(defaults, reader: reader())
      #expect(again.handle == handle && defaults.object(forKey: "glass") == nil)
      again.close()
    }
  }

  /// A handle typed and a glass chosen in 0.5.0 are kept, whether in the Notched domain or carried over from the old
  /// app's; an invalid saved handle is replaced by a made one, written once.
  @Test func aTypedHandleAndAChosenGlassFrom050AreKept() async throws {
    try await withRootAndDefaults { defaults in
      defaults.set("typed_by-hand", forKey: "handle")
      defaults.set("nano-texture", forKey: "glass")
      let kept = model(defaults, reader: reader(nil))
      #expect(kept.handle == "typed_by-hand" && kept.glass == .nanoTexture && kept.alignment == .fixed)
      #expect(defaults.string(forKey: "handle") == "typed_by-hand")
      kept.close()

      defaults.removeObject(forKey: "handle")
      defaults.removeObject(forKey: "glass")
      let old = "NotchedMeasureTests.old.\(UUID().uuidString)"
      let oldDefaults = try #require(UserDefaults(suiteName: old))
      defer { oldDefaults.removePersistentDomain(forName: old) }
      oldDefaults.set("ana", forKey: "handle")
      oldDefaults.set("nano-texture", forKey: "glass")
      MeasureSettings.carryOver(from: old, into: defaults)
      let carried = model(defaults, reader: reader(nil))
      #expect(carried.handle == "ana" && carried.glass == .nanoTexture)
      carried.close()

      defaults.set("not a handle", forKey: "handle")
      let replaced = model(defaults, reader: reader(nil))
      #expect(replaced.handle.range(of: #"^mac-[a-z0-9]{4}$"#, options: .regularExpression) != nil, "no display: mac")
      #expect(defaults.string(forKey: "handle") == replaced.handle)
      replaced.glass = .glossy
      #expect(defaults.string(forKey: "glass") == "glossy", "a change is written")
      replaced.close()
    }
  }

  // MARK: display check

  /// Every check shows Checking first, then its result: at launch, on a screen change, and on Check again, the same
  /// result twice in a row included.
  @Test func everyCheckShowsCheckingThenItsResult() async throws {
    try await withRootAndDefaults { defaults in
      let centre = NotificationCenter()
      let reader = reader()
      let model = model(defaults, reader: reader, centre: centre)
      #expect(model.displayCheck == .checking, "at launch")
      await model.checkTask?.value
      // a machine with no screen reads no display
      let ready: DisplayCheck = model.ready ? .ready : .problem(.noDisplay)
      #expect(model.displayCheck == ready)
      for name in [NSApplication.didChangeScreenParametersNotification, NSScreen.colorSpaceDidChangeNotification] {
        centre.post(name: name, object: nil)
        #expect(model.displayCheck == .checking, "\(name.rawValue)")
        await model.checkTask?.value
        #expect(model.displayCheck == ready, "\(name.rawValue)")
      }
      for _ in 1...2 {
        model.check()
        #expect(model.displayCheck == .checking, "the same result passes through Checking")
        await model.checkTask?.value
        #expect(model.displayCheck == ready)
      }
      reader.reading = Self.reading(DisplayPauseTests.facts(framebuffer: (3456, 2234), points: (1728, 1117)))
      model.check()
      #expect(model.displayCheck == .checking && !model.ready, "Start follows the reading at once")
      await model.checkTask?.value
      #expect(model.displayCheck == .problem(.wrongSize))
      model.close()
    }
  }

  /// The result never shows before the minimum: with a long one it is still Checking after a while, while `ready`
  /// already says what was read; a check waits until the minimum has passed since it began, and only then lands.
  @Test func theResultWaitsForTheMinimum() async throws {
    try await withRootAndDefaults { defaults in
      let reader = reader(nil)
      let long = model(defaults, reader: reader, checkMinimum: .seconds(3600))
      try await Task.sleep(for: .milliseconds(300))
      #expect(long.displayCheck == .checking && !long.ready)
      long.close()

      let minimum = Duration.milliseconds(400)
      let waited = WaitedUntil()
      let before = ContinuousClock.now
      let short = model(defaults, reader: reader, checkMinimum: minimum, checkWait: { await waited.record($0) })
      let after = ContinuousClock.now
      #expect(short.displayCheck == .checking)
      await short.checkTask?.value
      let end = try #require(await waited.instants.first)
      #expect(end >= before + minimum && end <= after + minimum, "waited until the minimum from the check's start")
      #expect(short.displayCheck == .problem(.noDisplay))
      short.close()
    }
  }

  /// Each problem the reading finds shows as its own chip, sentence and fix (254.13).
  @Test func eachProblemShowsItsChipSentenceAndFix() async throws {
    try await withRootAndDefaults { defaults in
      let reader = reader(nil)
      let model = model(defaults, reader: reader)
      let cases: [(BuiltInReading?, DisplayProblem)] = [
        (nil, .noDisplay),
        (Self.reading(DisplayPauseTests.facts(framebuffer: (3456, 2234), points: (1728, 1117))), .wrongSize),
        (BuiltInReading(facts: DisplayPauseTests.facts(), screen: nil, space: nil), .colourProfile),
        (Self.reading(Self.noNotch(DisplayPauseTests.facts())), .noNotch),
      ]
      for (reading, problem) in cases {
        reader.reading = reading
        model.check()
        await model.checkTask?.value
        #expect(model.displayCheck == .problem(problem) && !model.ready, "\(problem)")
      }
      model.close()
    }
    #expect(DisplayProblem.wrongSize.chip == "Wrong size" && DisplayProblem.noDisplay.chip == "No display")
    #expect(DisplayProblem.colourProfile.chip == "Colour profile" && DisplayProblem.noNotch.chip == "No notch")
    #expect(DisplayProblem.wrongSize.sentence == "Set the display to its default size to carry on.")
    #expect(
      [DisplayProblem.wrongSize, .colourProfile, .noDisplay, .noNotch].map(\.fix)
        == [.openSettings, .openSettings, .checkAgain, .checkAgain])
    #expect(DisplayFix.openSettings.title == "Settings" && DisplayFix.checkAgain.title == "Check again")
  }

  private static func reading(_ facts: DisplayFacts) -> BuiltInReading {
    BuiltInReading(facts: facts, screen: NSScreen.screens.first, space: DisplayPauseTests.p3)
  }

  private static func noNotch(_ facts: DisplayFacts) -> DisplayFacts {
    DisplayFacts(
      displayID: facts.displayID, isMain: facts.isMain, isBuiltIn: facts.isBuiltIn, name: facts.name, key: facts.key,
      fingerprint: Fingerprint(reportedNotch: nil, scale: 2), geometry: facts.geometry)
  }
}

/// The instants a check waited until, in place of waiting.
private actor WaitedUntil {
  private(set) var instants: [ContinuousClock.Instant] = []

  func record(_ instant: ContinuousClock.Instant) { instants.append(instant) }
}
