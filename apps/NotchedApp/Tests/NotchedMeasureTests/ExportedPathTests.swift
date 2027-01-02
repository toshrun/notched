import Foundation
import NotchedCore
import Testing

@testable import NotchedMeasure

/// Where the report's profile was last saved: set by a save, cleared by a failed save and by the next report. A save
/// that fails says why on the card, and Save stays on (146.6).
@MainActor
struct ExportedPathTests {
  private func temporaryDirectory() throws -> URL {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("measure-export-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
  }

  /// A save records the path it wrote, and the file holds the profile's bytes.
  @Test func aSaveRecordsThePathOfTheFileItWrote() throws {
    let model = try withTemporaryStorageRoot { AppModel(notifications: NotificationCenter()) }
    let profile = try syntheticProfile()
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let url = dir.appendingPathComponent("\(profile.id).json")

    model.export(profile: profile, to: url)

    #expect(model.exportedPath == url.path)
    #expect(try Data(contentsOf: url) == Data(try profile.fileBytes()))
  }

  /// A save that cannot write forgets the earlier path, so the note never names a file this save did not make, says
  /// why in a line on the card, not in an alert, and the next save that can write clears the line.
  @Test func aFailedSaveSaysWhyOnTheCardAndLeavesSaveOn() throws {
    let model = try withTemporaryStorageRoot { AppModel(notifications: NotificationCenter()) }
    let profile = try syntheticProfile()
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    model.exportedPath = dir.appendingPathComponent("earlier.json").path
    let missing = dir.appendingPathComponent("no-such-folder").appendingPathComponent("profile.json")

    model.export(profile: profile, to: missing)

    #expect(model.exportedPath == nil)
    let failure = try #require(model.saveFailure, "the card says why")
    #expect(failure.hasPrefix("profile.json could not be saved: "), "\(failure)")
    #expect(model.message == nil, "no alert opens")
    #expect(!FileManager.default.fileExists(atPath: missing.path))

    let written = dir.appendingPathComponent("profile.json")
    model.export(profile: profile, to: written)
    #expect(model.saveFailure == nil && model.exportedPath == written.path, "Save works again")
  }

  /// The next report replaces the one the path was saved from, so the path goes with it. The log does not parse, so
  /// the reduction ends with no report, which is still the next report on screen.
  @Test func theNextReportClearsThePath() async throws {
    let model = try withTemporaryStorageRoot { AppModel(notifications: NotificationCenter()) }
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let log = dir.appendingPathComponent("session.jsonl")
    try Data("not a trial log\n".utf8).write(to: log)
    model.selected = [log]
    model.exportedPath = dir.appendingPathComponent("earlier.json").path

    model.reduceSelected()
    // counted in sleeps, each ended by a turn of the main actor, so other tests holding it spend none
    for _ in 0..<1000 where model.reducingSelection != nil { try await Task.sleep(for: .milliseconds(10)) }

    #expect(model.reducingSelection == nil)
    #expect(model.reductionFailure != nil)
    #expect(model.exportedPath == nil)
  }
}
