import Foundation
import NotchedCore
import Testing

@testable import NotchedMeasure

/// Where the report's profile was last saved: set by a save, cleared by a failed save and by the next report.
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

  /// A save that cannot write forgets the earlier path, so the note never names a file this save did not make.
  @Test func aFailedSaveClearsThePath() throws {
    let model = try withTemporaryStorageRoot { AppModel(notifications: NotificationCenter()) }
    let profile = try syntheticProfile()
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    model.exportedPath = dir.appendingPathComponent("earlier.json").path
    let missing = dir.appendingPathComponent("no-such-folder").appendingPathComponent("profile.json")

    model.export(profile: profile, to: missing)

    #expect(model.exportedPath == nil)
    #expect(model.message?.hasPrefix("Could not save") == true)
    #expect(!FileManager.default.fileExists(atPath: missing.path))
  }

  /// The next report replaces the one the path was saved from, so the path goes with it. The log does not parse, so
  /// the reduction ends with no report, which is still the next report on screen.
  @Test func theNextReportClearsThePath() async throws {
    let model = try withTemporaryStorageRoot { AppModel(notifications: NotificationCenter()) }
    let dir = try temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: dir) }
    let log = dir.appendingPathComponent("session.jsonl")
    try Data("not a trial log\n".utf8).write(to: log)
    model.exportedPath = dir.appendingPathComponent("earlier.json").path
    model.selected = [log]

    model.reduceSelected()
    // counted in sleeps, each ended by a turn of the main actor, so other tests holding it spend none
    for _ in 0..<1000 where model.reducing { try await Task.sleep(for: .milliseconds(10)) }

    #expect(!model.reducing)
    #expect(model.exportedPath == nil)
  }
}
