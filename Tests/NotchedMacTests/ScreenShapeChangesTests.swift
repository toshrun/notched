import AppKit
import Foundation
import NotchedCore
import Testing

@testable import Notched
@testable import NotchedMac

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// The synthetic seed vector as a seed of `id` measured on `date`, for the display `facts()` describes unless `model`
/// names another.
private func seed(id: String, date: String, model: String = "Test1,1") throws -> Profile {
  var p = try loadProfile(atPath: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
  p.id = id
  p.key.modelIdentifier = model
  p.measurements = [Measurement(method: .edgeIntegration, version: "0.0.0", date: date, contributor: "test")]
  return try p.sealed()
}

/// The synthetic hole vector, a seed, keyed to the display `facts()` describes.
private func holeSeed() throws -> Profile {
  var p = try loadProfile(
    atPath: packageRoot.appendingPathComponent("vectors/schema-0.4/profile-synthetic-hole.json").path)
  p.key = facts().key
  return try p.sealed()
}

/// The profiles, their file bytes, and the shapes the tests use, made once: sealing a profile and making a shape from
/// it take a large part of a second in a debug build, on the main actor the streams also send from.
private struct Fixtures: Sendable {
  let a: Profile
  let b: Profile
  /// Newer than A, so it is the answer whenever it is read as this display's seed.
  let newer: Profile
  /// Between A and the newer seed: the answer when it is this display's only seed, but not when the newer one is
  /// read too.
  let later: Profile
  /// A seed for another display, `Test2,1`.
  let other: Profile
  let hole: Profile
  let bytes: [String: [UInt8]]
  /// The shape for the seeds whose ids are joined by commas.
  let shapes: [String: ScreenShape]

  init() throws {
    a = try seed(id: "seed-a", date: "2026-11-01")
    b = try seed(id: "seed-b", date: "2026-12-01")
    newer = try seed(id: "seed-newer", date: "2026-12-01")
    later = try seed(id: "seed-later", date: "2026-11-15")
    other = try seed(id: "seed-other", date: "2026-12-01", model: "Test2,1")
    hole = try holeSeed()
    var bytes: [String: [UInt8]] = [:]
    for p in [a, b, newer, later, other, hole] { bytes[p.id] = try p.fileBytes() }
    self.bytes = bytes
    var shapes: [String: ScreenShape] = [:]
    for seeds in [[], [a], [b], [newer], [later], [newer, later], [a, other], [newer, other], [later, other]] {
      shapes[seeds.map(\.id).joined(separator: ",")] = makeShape(seeds)
    }
    self.shapes = shapes
  }
}

private let made = Result { try Fixtures() }

private func fixtures() throws -> Fixtures { try made.get() }

/// A built-in display with the synthetic seed's key, reporting a 184×32 pt notch.
private func facts() -> DisplayFacts {
  let key = ProfileKey(
    modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)
  let geometry = DisplayGeometry(
    panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
    pointHeight: 982)
  return DisplayFacts(
    displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in", key: key,
    fingerprint: Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2), geometry: geometry)
}

/// The shape `facts()` has with `seeds` and no published profile; the reported rectangle with none.
private func makeShape(_ seeds: [Profile]) -> ScreenShape {
  ScreenShape(facts: facts(), allowSeed: true, seeds: seeds, published: [])
}

/// `makeShape(seeds)`, made once.
private func shape(_ seeds: [Profile]) -> ScreenShape {
  (try? fixtures())?.shapes[seeds.map(\.id).joined(separator: ",")] ?? makeShape(seeds)
}

/// Saves `profile` as NotchFit does: the folder made, then written by rename with the replaced file kept as
/// `.previous.json`. `name` is the display's seed file unless given.
private func save(_ profile: Profile, in folder: URL, as name: String? = nil) throws {
  try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
  let name = name ?? seedFileName(profile.key, kind: .notch)!
  let bytes = try fixtures().bytes[profile.id] ?? profile.fileBytes()
  try writeKeepingPrevious(bytes, to: folder.appendingPathComponent(name))
}

/// Writes `profile` over the display's seed file by rename, as `save` does, but keeps no `.previous.json` copy, so a
/// copy already there stays as it is.
private func replace(_ profile: Profile, in folder: URL) throws {
  let bytes = try fixtures().bytes[profile.id] ?? profile.fileBytes()
  try Data(bytes).write(to: folder.appendingPathComponent(seedFileName(profile.key, kind: .notch)!), options: .atomic)
}

/// Writes the second half of `bytes` at the end of `file`, which holds the first: finished in place, so the folder's
/// names do not change and the watch sees nothing.
private func finishInPlace(_ file: URL, with bytes: [UInt8]) throws {
  let handle = try FileHandle(forWritingTo: file)
  try handle.seekToEnd()
  try handle.write(contentsOf: Data(bytes[(bytes.count / 2)...]))
  try handle.close()
}

/// A folder of its own for one test, standing for Application Support; removed by `remove`.
private func applicationSupport() throws -> URL {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("changes-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  return url
}

private func remove(_ url: URL) { try? FileManager.default.removeItem(at: url) }

/// The shapes `ScreenShape.changes` sends for the seeds folder under `support`, read by a task of its own until `end`.
/// A file that does not parse holds the answer up to `hold` seconds, and is then read again for up to `rereadFor`:
/// an hour by default, since a full test run can hold up the main actor for minutes, longer than any window short
/// enough to matter.
@MainActor
private final class Received {
  private(set) var shapes: [ScreenShape] = []
  private var task: Task<Void, Never>?

  init(
    support: URL, notifications: NotificationCenter = NotificationCenter(), hold: Double = 1, rereadFor: Double = 3600
  ) {
    // made before the stream starts, so its first shapes do not wait for them
    _ = try? fixtures()
    let stream = ScreenShape.changes(
      seedsFolder: SeedsFolder.url(applicationSupport: support), notifications: notifications, hold: hold,
      rereadFor: rereadFor, shape: shape)
    task = Task { @MainActor [weak self] in
      for await shape in stream { self?.shapes.append(shape) }
    }
  }

  func end() { task?.cancel() }
}

/// Whether `condition` holds within `seconds`, checked every 20 ms.
@MainActor
private func within(_ seconds: Double, _ condition: () -> Bool) async -> Bool {
  let end = ContinuousClock.now + .milliseconds(Int(seconds * 1000))
  while !condition() {
    if ContinuousClock.now > end {
      // once more after a last sleep: a shape queued on the main actor while it was held up by other work is taken
      try? await Task.sleep(for: .milliseconds(20))
      return condition()
    }
    try? await Task.sleep(for: .milliseconds(20))
  }
  return true
}

private func pause(_ seconds: Double) async {
  try? await Task.sleep(for: .milliseconds(Int(seconds * 1000)))
}

/// How many files this process has open inside `folder`, from the descriptors `/dev/fd` lists.
private func openFiles(in folder: URL) -> Int {
  guard let real = realpath(folder.path, nil) else { return 0 }
  let root = String(cString: real)
  free(real)
  let descriptors = (try? FileManager.default.contentsOfDirectory(atPath: "/dev/fd")) ?? []
  var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
  return descriptors.compactMap(Int32.init).filter { fd in
    guard fcntl(fd, F_GETPATH, &buffer) != -1 else { return false }
    let path = String(cString: buffer)
    return path == root || path.hasPrefix(root + "/")
  }.count
}

/// The waits for an expected shape are long, so a loaded runner does not fail them; they return as soon as it
/// arrives. That nothing is sent is checked by order instead of by a wait: a later change that must send is made, and
/// the shapes received must be exactly those before it and its own. The pauses leave time for the watch to open after
/// the stream starts, and for a change to be read before the next, so a change is seen by the watch and not by the read
/// that follows its opening.
@Suite struct ScreenShapeChangesTests {
  @Test @MainActor func aSavedSeedSendsOneShapeAndTheSameSeedNone() async throws {
    let support = try applicationSupport()
    defer { remove(support) }
    let folder = SeedsFolder.url(applicationSupport: support)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let received = Received(support: support)
    defer { received.end() }
    #expect(await within(30) { received.shapes == [shape([])] })
    await pause(0.3)
    let a = try fixtures().a
    try save(a, in: folder)
    #expect(await within(30) { received.shapes.count == 2 })
    #expect(received.shapes == [shape([]), shape([a])])
    try save(a, in: folder)
    await pause(0.6)
    let b = try fixtures().b
    try save(b, in: folder)
    #expect(await within(30) { received.shapes.last == shape([b]) })
    #expect(received.shapes == [shape([]), shape([a]), shape([b])], "the same seed again sends nothing")
  }

  @Test @MainActor func aHolePreviousOrOtherDisplaysSeedSendsNothing() async throws {
    let support = try applicationSupport()
    defer { remove(support) }
    let folder = SeedsFolder.url(applicationSupport: support)
    let a = try fixtures().a
    try save(a, in: folder)
    let received = Received(support: support)
    defer { received.end() }
    await pause(0.3)
    // each would be the answer if it were read as this display's seed: newer than A, or a hole
    let newer = try fixtures().newer
    try save(try fixtures().hole, in: folder, as: seedFileName(facts().key, kind: .hole)!)
    try save(
      newer, in: folder,
      as: previousURL(of: folder.appendingPathComponent(seedFileName(a.key, kind: .notch)!)).lastPathComponent)
    try save(try fixtures().other, in: folder)
    await pause(0.6)
    // the later seed is the answer only while none of those is read; written without moving A over the copy, so the
    // newer seed is still in `.previous.json` when the folder is read, however the reads fall
    let later = try fixtures().later
    try replace(later, in: folder)
    #expect(
      await within(30) { received.shapes.last == shape([later]) }, "the watch still sends a seed for this display")
    #expect(received.shapes == [shape([a]), shape([later])])
  }

  @Test @MainActor func aSeedWrittenInTwoStepsSendsOnlyTheWholeFile() async throws {
    let support = try applicationSupport()
    defer { remove(support) }
    let folder = SeedsFolder.url(applicationSupport: support)
    let a = try fixtures().a
    let b = try fixtures().b
    try save(a, in: folder)
    // a hold far longer than the test, so a loaded runner cannot let it run out between the two steps
    let received = Received(support: support, hold: 3600)
    defer { received.end() }
    await pause(0.3)
    let file = folder.appendingPathComponent(seedFileName(a.key, kind: .notch)!)
    let bytes = try b.fileBytes()
    try FileManager.default.removeItem(at: file)
    try Data(bytes[..<(bytes.count / 2)]).write(to: file)
    await pause(0.4)
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(bytes[(bytes.count / 2)...]))
    try handle.close()
    #expect(await within(30) { received.shapes.last == shape([b]) })
    #expect(received.shapes == [shape([a]), shape([b])], "never the rectangle from the half file")
  }

  @Test @MainActor func aHalfFileHeldPastTheHoldIsSentOnceFinishedInPlace() async throws {
    let support = try applicationSupport()
    defer { remove(support) }
    let folder = SeedsFolder.url(applicationSupport: support)
    let a = try fixtures().a
    let b = try fixtures().b
    try save(a, in: folder)
    let received = Received(support: support, hold: 0.2)
    defer { received.end() }
    await pause(0.3)
    let file = folder.appendingPathComponent(seedFileName(a.key, kind: .notch)!)
    let bytes = try b.fileBytes()
    try FileManager.default.removeItem(at: file)
    try Data(bytes[..<(bytes.count / 2)]).write(to: file)
    #expect(await within(30) { received.shapes.count == 2 }, "the half file is taken as it is after the hold")
    // finished in place: no change to the folder's names, so only a read again sees it
    let handle = try FileHandle(forWritingTo: file)
    try handle.seekToEnd()
    try handle.write(contentsOf: Data(bytes[(bytes.count / 2)...]))
    try handle.close()
    #expect(await within(30) { received.shapes.last == shape([b]) })
    #expect(received.shapes == [shape([a]), shape([]), shape([b])])
  }

  @Test @MainActor func twoHalfFilesHeldPastTheHoldAreEachSentOnceFinishedInPlace() async throws {
    let support = try applicationSupport()
    defer { remove(support) }
    let folder = SeedsFolder.url(applicationSupport: support)
    let a = try fixtures().a
    let newer = try fixtures().newer
    let later = try fixtures().later
    #expect(shape([newer, later]) != shape([later]))
    try save(a, in: folder)
    // read again far longer than the test, so a loaded runner cannot let the first file's reads run out
    let received = Received(support: support, hold: 0.2)
    defer { received.end() }
    await pause(0.3)
    let first = folder.appendingPathComponent(seedFileName(a.key, kind: .notch)!)
    let second = folder.appendingPathComponent("second.json")
    let firstBytes = try newer.fileBytes()
    let secondBytes = try later.fileBytes()
    try FileManager.default.removeItem(at: first)
    try Data(firstBytes[..<(firstBytes.count / 2)]).write(to: first)
    #expect(await within(30) { received.shapes.count == 2 }, "the first half file is taken as it is after the hold")
    try Data(secondBytes[..<(secondBytes.count / 2)]).write(to: second)
    // past the second file's hold, so it too is taken half made and read again
    await pause(1.5)
    try finishInPlace(second, with: secondBytes)
    #expect(await within(30) { received.shapes.last == shape([later]) })
    // the read that sees the second file parse must not end the reads again of the first, still half made
    try finishInPlace(first, with: firstBytes)
    #expect(await within(30) { received.shapes.last == shape([newer, later]) })
    #expect(received.shapes == [shape([a]), shape([]), shape([later]), shape([newer, later])])
  }

  @Test @MainActor func aHalfFileSeenJustBeforeAnotherFilesHoldEndsIsHeldOnItsOwnClock() async throws {
    let support = try applicationSupport()
    defer { remove(support) }
    let folder = SeedsFolder.url(applicationSupport: support)
    let a = try fixtures().a
    let b = try fixtures().b
    try save(a, in: folder)
    let received = Received(support: support, hold: 4)
    defer { received.end() }
    await pause(0.3)
    // a file that never parses, whose hold ends about 4 s from here
    try Data("{".utf8).write(to: folder.appendingPathComponent("broken.json"), options: .atomic)
    let broken = ContinuousClock.now
    await pause(3)
    // the display's seed half written over A by rename, 1 s before the broken file's hold ends
    let file = folder.appendingPathComponent(seedFileName(a.key, kind: .notch)!)
    let bytes = try b.fileBytes()
    try Data(bytes[..<(bytes.count / 2)]).write(to: file, options: .atomic)
    let half = ContinuousClock.now
    // past the broken file's hold, well inside the half file's own
    await pause(2)
    // a main actor held up past the windows (as in a full test run) leaves nothing this test can judge
    guard half - broken < .milliseconds(3600), ContinuousClock.now - half < .milliseconds(3600) else { return }
    try finishInPlace(file, with: bytes)
    #expect(await within(30) { received.shapes.last == shape([b]) })
    #expect(received.shapes == [shape([a]), shape([b])], "never the rectangle from the half file")
  }

  @Test @MainActor func aHalfFileAtTheStartIsSentOnceFinishedInPlace() async throws {
    let support = try applicationSupport()
    defer { remove(support) }
    let folder = SeedsFolder.url(applicationSupport: support)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let b = try fixtures().b
    let file = folder.appendingPathComponent(seedFileName(b.key, kind: .notch)!)
    let bytes = try b.fileBytes()
    try Data(bytes[..<(bytes.count / 2)]).write(to: file, options: .atomic)
    // read again far longer than the test, so a loaded runner cannot let the reads run out
    let received = Received(support: support)
    defer { received.end() }
    #expect(await within(30) { received.shapes == [shape([])] })
    await pause(0.3)
    // finished in place: no change to the folder's names, so only a read again sees it
    try finishInPlace(file, with: bytes)
    #expect(await within(30) { received.shapes.last == shape([b]) })
    #expect(received.shapes == [shape([]), shape([b])])
  }

  @Test @MainActor func theFirstSeedWhichMakesTheFolderIsSeen() async throws {
    let support = try applicationSupport()
    defer { remove(support) }
    let folder = SeedsFolder.url(applicationSupport: support)
    #expect(!FileManager.default.fileExists(atPath: folder.deletingLastPathComponent().path))
    let received = Received(support: support)
    defer { received.end() }
    await pause(0.3)
    let a = try fixtures().a
    try save(a, in: folder)
    #expect(await within(30) { received.shapes.count == 2 })
    #expect(received.shapes == [shape([]), shape([a])])
  }

  @Test @MainActor func aDeletedThenRemadeFolderIsFollowed() async throws {
    let support = try applicationSupport()
    defer { remove(support) }
    let folder = SeedsFolder.url(applicationSupport: support)
    let a = try fixtures().a
    try save(a, in: folder)
    let received = Received(support: support)
    defer { received.end() }
    await pause(0.3)
    try FileManager.default.removeItem(at: folder.deletingLastPathComponent())
    #expect(await within(30) { received.shapes.count == 2 })
    let b = try fixtures().b
    try save(b, in: folder)
    #expect(await within(30) { received.shapes.count == 3 })
    #expect(received.shapes == [shape([a]), shape([]), shape([b])])
  }

  @Test @MainActor func aMovedAwayFolderIsFollowed() async throws {
    let support = try applicationSupport()
    defer { remove(support) }
    let folder = SeedsFolder.url(applicationSupport: support)
    let a = try fixtures().a
    try save(a, in: folder)
    let received = Received(support: support)
    defer { received.end() }
    await pause(0.3)
    let moved = folder.deletingLastPathComponent().appendingPathComponent("seeds-moved")
    try FileManager.default.moveItem(at: folder, to: moved)
    #expect(await within(30) { received.shapes.count == 2 })
    try save(try fixtures().b, in: moved)
    await pause(0.3)
    let newer = try fixtures().newer
    try save(newer, in: folder)
    #expect(await within(30) { received.shapes.last == shape([newer]) })
    #expect(
      received.shapes == [shape([a]), shape([]), shape([newer])], "a change in the moved folder is not this one's")
  }

  @Test @MainActor func aHundredEndedStreamsLeaveNoOpenFile() async throws {
    let support = try applicationSupport()
    defer { remove(support) }
    try FileManager.default.createDirectory(
      at: SeedsFolder.url(applicationSupport: support), withIntermediateDirectories: true)
    let streams = (0..<100).map { _ in Received(support: support) }
    #expect(await within(30) { openFiles(in: support) == 100 }, "each stream watches the folder")
    for stream in streams { stream.end() }
    #expect(await within(30) { openFiles(in: support) == 0 })
  }

  @Test @MainActor func aScreenChangeSendsEvenAnEqualShape() async throws {
    let support = try applicationSupport()
    defer { remove(support) }
    let notifications = NotificationCenter()
    let received = Received(support: support, notifications: notifications)
    defer { received.end() }
    notifications.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
    #expect(await within(30) { received.shapes.count == 2 })
    #expect(received.shapes == [shape([]), shape([])])
  }

  @Test @MainActor func aScreenChangeReadsASeedRewrittenInPlace() async throws {
    let support = try applicationSupport()
    defer { remove(support) }
    let folder = SeedsFolder.url(applicationSupport: support)
    let a = try fixtures().a
    let b = try fixtures().b
    try save(a, in: folder)
    let notifications = NotificationCenter()
    let received = Received(support: support, notifications: notifications)
    defer { received.end() }
    #expect(await within(30) { received.shapes == [shape([a])] })
    await pause(0.3)
    // rewritten in place, not by rename: the folder's names do not change, so the watch sees nothing
    let handle = try FileHandle(forWritingTo: folder.appendingPathComponent(seedFileName(a.key, kind: .notch)!))
    try handle.truncate(atOffset: 0)
    try handle.write(contentsOf: Data(try b.fileBytes()))
    try handle.close()
    notifications.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
    #expect(await within(30) { received.shapes.count == 2 })
    #expect(received.shapes == [shape([a]), shape([b])])
  }
}
