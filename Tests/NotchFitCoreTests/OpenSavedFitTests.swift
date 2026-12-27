import Foundation
import NotchedCore
import NotchedDesign
import NotchedTestSupport
import Testing

@testable import NotchFitCore

/// Opening a seed NotchFit wrote gives back the fit it was saved with, within the time limits of decision 175.4: 1 s
/// where the search before took 2 s or more, a quarter of its time before where it was faster (release build, Apple
/// silicon), raised to 30 times the new time where that is larger (decision 175.13). A seed from the display outline
/// has 25 ms, half its time before, and must open in under half the time of the search it skips (decisions 175.16 and
/// 175.21). A contour no fit draws opens within 1 s on a Mac, and its search is timed as well (decisions 175.14 and
/// 175.21). Times are the thread's processor time (decision 175.20).
@Suite struct OpenSavedFitTests {
  private typealias Reading = (fit: HandFit?, unreadableApart: Bool)

  /// The processor time the calling thread has used. Time spent waiting for a core, which the rest of a parallel test
  /// run makes long and uneven, is left out (decision 175.20).
  private func threadTime() -> Duration {
    var t = timespec()
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t)
    return .seconds(t.tv_sec) + .nanoseconds(t.tv_nsec)
  }

  /// Runs `body` up to three times: its result, and the least processor time a run took on this thread. It stops at
  /// the first run under `limit`, or at the first over five times it, so a slow run is not repeated.
  private func timed<T>(limit: Duration, _ body: () -> T) -> (value: T, time: Duration) {
    var value: T?
    var best: Duration?
    for _ in 0..<3 {
      let start = threadTime()
      value = body()
      let time = threadTime() - start
      best = min(best ?? time, time)
      if time < limit || time > limit * 5 { break }
    }
    return (value!, best!)
  }

  /// Opens `seed` as NotchFit does, timed as `timed(limit:_:)` times it.
  private func open(_ seed: Profile, limit: Duration) -> (reading: Reading, time: Duration) {
    let (reading, time) = timed(limit: limit) { HandFit.start(reading: seed) }
    return (reading, time)
  }

  /// Fails when `time` is not under `limit`, in a release build only: a debug build runs the search about 100 times
  /// slower.
  private func expectQuick(
    _ time: Duration, under limit: Duration, _ name: String, sourceLocation: SourceLocation = #_sourceLocation
  ) {
    #if !DEBUG
      #expect(time < limit, "\(name) opened in \(time), over \(limit)", sourceLocation: sourceLocation)
    #endif
  }

  /// The read fit draws the seed's contour, rounded to thousandths as the profile stores it.
  private func expectDrawsTheSavedContour(
    _ fit: HandFit, _ seed: Profile, sourceLocation: SourceLocation = #_sourceLocation
  ) {
    let drawn = fit.shape.contour().map { [($0.x * 1000).rounded() / 1000, ($0.y * 1000).rounded() / 1000] }
    #expect(drawn == seed.contour.map { [$0.x, $0.y] }, sourceLocation: sourceLocation)
  }

  private func saved(_ f: HandFit) throws -> Profile {
    let bytes = try f.profile(key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "x")
      .fileBytes()
    return try #require(try validateProfile(bytes: bytes).profile)
  }

  private func vector(_ path: String) throws -> Profile {
    let report = try validateProfile(bytes: [UInt8](try Data(contentsOf: packageRoot.appendingPathComponent(path))))
    return try #require(report.profile)
  }

  // MARK: seeds NotchFit wrote

  /// The published Mac17,2 hand fit, saved with its sides mirrored (version 0.1.0): 82 s before.
  @Test func thePublishedHandFitOpensAsSaved() throws {
    let seed = try vector("Sources/NotchedProfiles/Profiles/Mac17,2-3024x1964-hand-fit-2026-11-07.json")
    #expect(seed.measurements.map(\.version) == [notchFitVersion])
    let (reading, time) = open(seed, limit: .seconds(1))
    let back = try #require(reading.fit)
    #expect(back == fit(halfWidth: 184, depth: 64, corner: 19, shoulder: 11))
    #expect(!reading.unreadableApart)
    expectDrawsTheSavedContour(back, seed)
    expectQuick(time, under: .seconds(1), "published hand fit")
  }

  /// A mirrored fit the two-radius model cannot describe: unlinked radii and squarer corners.
  @Test func aMirroredSeedOpensAsSaved() throws {
    var f = HandFit(panelWidth: 3024, panelHeight: 1964, halfWidth: 190, depth: 66)
    f.setShoulder(9)
    f.toggleCircular()
    f.setCornerX(24)
    f.setCornerY(18)
    f.setExponent(3.7)
    #expect(f.sides == .mirrored && !f.circular && f.exponent == 3.7)
    let seed = try saved(f)
    #expect(seed.measurements.map(\.version) == [notchFitVersion])
    // 1.22 s before
    let limit = Duration.milliseconds(300)
    let (reading, time) = open(seed, limit: limit)
    let back = try #require(reading.fit)
    #expect(back == f)
    #expect(!reading.unreadableApart)
    expectDrawsTheSavedContour(back, seed)
    expectQuick(time, under: limit, "mirrored seed")
  }

  /// Sides apart: edges 1290 and 1710, depth 66, a 14 × 10 corner and a 5 px shoulder on the left, a 26 × 20 corner
  /// and a 10 px shoulder on the right. Before, these opened in 1.93 s, 0.30 s, and 1.16 s, the last as the wrong fit:
  /// its wide corner's arc ends 0.002 px short of the corner's box at squareness 8 (decision 175.9).
  @Test(arguments: [(2.0, Duration.milliseconds(480)), (3.7, .milliseconds(150)), (8.0, .milliseconds(380))])
  func anApartSeedOpensAsSaved(_ exponent: Double, _ limit: Duration) throws {
    var f = HandFit(panelWidth: 3024, panelHeight: 1964, halfWidth: 210, depth: 66)
    f.split()
    f.setEdge(.left, x: 1290)
    f.setEdge(.right, x: 1710)
    f.toggleCircular()
    f.setCornerX(14, side: .left)
    f.setCornerY(10, side: .left)
    f.setCornerX(26, side: .right)
    f.setCornerY(20, side: .right)
    f.setShoulder(5, side: .left)
    f.setShoulder(10, side: .right)
    f.setExponent(exponent)
    #expect(
      f.left == 1290 && f.right == 1710 && f.values(of: .left).cornerX == 14 && f.values(of: .right).shoulder == 10)
    let seed = try saved(f)
    #expect(seed.measurements.map(\.version) == [handFitVersion])
    let (reading, time) = open(seed, limit: limit)
    let back = try #require(reading.fit)
    #expect(back == f)
    #expect(!reading.unreadableApart)
    expectDrawsTheSavedContour(back, seed)
    expectQuick(time, under: limit, "apart seed at \(exponent)")
  }

  /// A file that says its sides are mirrored is not searched for sides apart, even when its contour has them: it starts
  /// from the two-radius model, mirrored, and is not flagged unreadable (decision 175.2). Before, it read back apart.
  @Test func aSeedLabelledMirroredIsNotReadAsApart() throws {
    var f = HandFit(panelWidth: 3024, panelHeight: 1964, halfWidth: 188, depth: 64)
    f.split()
    f.setEdge(.left, x: 1300)
    f.setCircularCorner(12, side: .left)
    f.setCircularCorner(24, side: .right)
    var seed = try saved(f)
    #expect(HandFit.start(reading: seed).fit == f)
    seed.measurements = [Measurement(method: .handFit, version: notchFitVersion, date: "2026-11-07", contributor: "x")]
    seed = try seed.sealed()
    let reading = HandFit.start(reading: seed)
    #expect(reading.fit == fit(halfWidth: 200, depth: 64, corner: 18, shoulder: 1))
    #expect(reading.fit?.sides == .mirrored && !reading.unreadableApart)
  }

  /// The schema 0.6 vector, a seed saved from Apple's real display outline (version 0.3.0): 0.049 s before, about
  /// 2.5 ms now, so the limit of 25 ms fails the old code (decision 175.16).
  @Test func aSeedFromTheDisplayOutlineOpensAsSaved() throws {
    let seed = try vector("vectors/schema-0.6/profile-bezel-path-mac17-2.json")
    #expect(seed.measurements.first?.version == outlineFitVersion)
    let outline = try ScreenOutline.read(
      elements: BezelPathFixture.elements, frame: BezelPathFixture.frame, panelScale: BezelPathFixture.panelScale,
      osBuild: BezelPathFixture.osBuild
    ).get()
    let expected = HandFit.start(outline: outline, panelWidth: 3024, panelHeight: 1964)
    let limit = Duration.milliseconds(25)
    let (reading, time) = open(seed, limit: limit)
    let back = try #require(reading.fit)
    #expect(back == expected)
    #expect(!reading.unreadableApart)
    expectDrawsTheSavedContour(back, seed)
    expectQuick(time, under: limit, "outline seed")
    // the open skips the search for sides apart, which cannot read this seed (decision 175.21)
    let (found, searchTime) = timed(limit: .zero) { HandFit.apart(from: seed) != nil }
    #expect(!found)
    expectQuick(time, under: searchTime / 2, "outline seed, against the search it skips")
  }

  // MARK: a contour no fit draws

  /// The synthetic seed, which no fit draws, under each version a seed can carry, sealed as a file holds it: the answer
  /// before, its two-radius start, flagged unreadable only when the version says its sides were apart. The search the
  /// version leads to must fail within the limit, a quarter of its time before or 30 times its time now: the search
  /// for sides apart (0.0.0, 0.85 s before), the mirrored search (0.1.0, where the search for sides apart took 0.85 s
  /// before), and `isUnreadableApart` (0.2.0 and 0.3.0, 0.76 and 0.73 s before). The whole open, 1.27 to 2.09 s before
  /// and about 0.42 s now, nearly all of it the two-radius model fit, must take under 1 s on a Mac, where NotchFit
  /// runs, and under 3 s on Linux, about 2.65 times slower (decision 175.21).
  @Test(arguments: [
    ("0.0.0", false, Duration.milliseconds(290)), (notchFitVersion, false, .milliseconds(210)),
    (handFitVersion, true, .milliseconds(290)), (outlineFitVersion, true, .milliseconds(280)),
  ])
  func aContourNoFitDrawsStartsFromTheModel(_ version: String, _ unreadableApart: Bool, _ limit: Duration) throws {
    var seed = try syntheticSeed()
    if version != "0.0.0" {
      seed.measurements = [Measurement(method: .handFit, version: version, date: "2026-11-07", contributor: "x")]
      seed = try seed.sealed()
    }
    #if os(macOS)
      let openLimit = Duration.seconds(1)
    #else
      let openLimit = Duration.seconds(3)
    #endif
    let (reading, openTime) = open(seed, limit: openLimit)
    #expect(reading.fit == fit(halfWidth: 184, depth: 64, corner: 20, shoulder: 0))
    #expect(reading.unreadableApart == unreadableApart)
    expectQuick(openTime, under: openLimit, "contour no fit draws, \(version)")
    let (found, time) = timed(limit: limit) {
      switch version {
      case notchFitVersion: HandFit.mirroredFit(from: seed) != nil
      case handFitVersion, outlineFitVersion: !HandFit.isUnreadableApart(seed)
      default: HandFit.apart(from: seed) != nil
      }
    }
    #expect(!found)
    expectQuick(time, under: limit, "search of a contour no fit draws, \(version)")
  }
}
