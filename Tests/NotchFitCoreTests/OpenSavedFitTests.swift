import Foundation
import NotchedCore
import NotchedTestSupport
import Testing

@testable import NotchFitCore
@testable import NotchedDesign

/// Opening a seed NotchFit wrote gives back the fit it was saved with, within the time limits of decision 175.4: 1 s
/// where the search before took 2 s or more, a quarter of its time before where it was faster (release build, Apple
/// silicon), raised to 30 times the new time where that is larger (decision 175.13). A seed from the display outline
/// has 25 ms, half its time before, and must open in under three quarters of the time of the search it skips
/// (decisions 175.16, 175.21, and 175.25). A contour no fit draws opens in under 1 s, its search within the limits
/// of decision 286.6, and its two-radius model fit within bounds on its work counts (decision 286.1).
/// Times are the processor time of a thread of user-interactive quality of service (decisions 175.20 and 224.6).
@Suite struct OpenSavedFitTests {
  private typealias Reading = (fit: HandFit?, unreadableApart: Bool)

  /// The processor time the calling thread has used. Time spent waiting for a core, which the rest of a parallel test
  /// run makes long and uneven, is left out (decision 175.20).
  private func threadTime() -> Duration {
    var t = timespec()
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &t)
    return .seconds(t.tv_sec) + .nanoseconds(t.tv_nsec)
  }

  /// Runs `body` up to three times: its result, and the least processor time a run took. It stops at the first run
  /// under `limit`, or at the first over five times it, so a slow run is not repeated. The runs are on a thread of
  /// user-interactive quality of service, as NotchFit opens a seed from its window: on a busy Mac a test's own thread
  /// can be moved to an efficiency core, where the model fit takes about 1.8 times as long (decision 224.6).
  private func timed<T>(limit: Duration, _ body: () -> T) -> (value: T, time: Duration) {
    withoutActuallyEscaping(body) { body in
      let runs = TimedRuns(body)
      let done = DispatchSemaphore(value: 0)
      let thread = Thread {
        for _ in 0..<3 {
          let start = threadTime()
          runs.value = runs.body?()
          let time = threadTime() - start
          runs.best = min(runs.best ?? time, time)
          if time < limit || time > limit * 5 { break }
        }
        // the body must not outlive `withoutActuallyEscaping`
        runs.body = nil
        done.signal()
      }
      thread.qualityOfService = .userInteractive
      thread.start()
      done.wait()
      return (runs.value!, runs.best!)
    }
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
      #expect(time < limit, "\(name) took \(time), over \(limit)", sourceLocation: sourceLocation)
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
    expectQuick(time, under: searchTime * 3 / 4, "outline seed, against the search it skips")
  }

  // MARK: a contour no fit draws

  /// The synthetic seed, which no fit draws, under each version a seed can carry, sealed as a file holds it: the answer
  /// before, its two-radius start, flagged unreadable only when the version says its sides were apart. The search the
  /// version leads to must fail within the limit, set midway (by ratio) between its slowest time now under the
  /// heaviest load measured and its fastest time before: the search for sides apart (0.0.0, 46 ms now, 0.73 s before),
  /// the mirrored search (0.1.0, 24 ms now, where the search for sides apart took 0.85 s before), and
  /// `isUnreadableApart` (0.2.0 and 0.3.0, as 0.0.0). Linux, about 2.65 times slower, gets 2.65 times the limit
  /// (decisions 175.23 and 286.6). The whole open, nearly all of it the two-radius model fit, takes under 1 s on every
  /// platform: about 0.42 s before, about 0.15 s now (decision 224.3); it keeps that limit (decision 286.6).
  @Test(arguments: [
    ("0.0.0", false, 180), (notchFitVersion, false, 140), (handFitVersion, true, 180), (outlineFitVersion, true, 180),
  ])
  func aContourNoFitDrawsStartsFromTheModel(_ version: String, _ unreadableApart: Bool, _ macLimitMs: Int) throws {
    #if os(macOS)
      let limit = Duration.milliseconds(macLimitMs)
    #else
      let limit = Duration.milliseconds(macLimitMs) * 2.65
    #endif
    var seed = try syntheticSeed()
    if version != "0.0.0" {
      seed.measurements = [Measurement(method: .handFit, version: version, date: "2026-11-07", contributor: "x")]
      seed = try seed.sealed()
    }
    let (reading, openTime) = open(seed, limit: .seconds(1))
    #expect(reading.fit == fit(halfWidth: 184, depth: 64, corner: 20, shoulder: 0))
    #expect(reading.unreadableApart == unreadableApart)
    expectQuick(openTime, under: .seconds(1), "open of a contour no fit draws, \(version)")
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

  /// The two-radius model fit of the synthetic seed gives the model it gave before #224, bit for bit on macOS and
  /// within 1e-5 px elsewhere, where the platform's own arithmetic gives other bits (decision 224.1). Its work is
  /// bounded by counts, not time, so a busy machine cannot fail it (decision 286.1): 831 cost evaluations on macOS
  /// (826 in the Linux container of decision 224.1), at most 1050; each of the contour's 2009 points measured against
  /// every modelled outline by the nearest-point index, at 10.3 segment distances a point on average, at most 16. The
  /// cost before #224 computes no segment distances and fails; so does an index that stops skipping segments.
  @Test func theSeedsModelFitIsUnchangedAndQuick() throws {
    let contour = try NotchContour(profile: try syntheticSeed())
    let work = FitWork()
    let fit = try contour.fitModel(.twoRadius, work: work)
    let m = fit.model
    let fields = [m.left, m.right, m.depth, m.cornerRadius, m.exponent, m.shoulderRadius]
    let before: [UInt64] = [
      0x4094_c001_4320_2aca, 0x409a_7ffe_ebe2_7f7c, 0x4050_0020_2962_f6bf, 0x4033_fd67_8554_8e48, 0x4000_0000_0000_0000,
      0,
    ]
    #if os(macOS)
      #expect(fields.map(\.bitPattern) == before)
      #expect(fit.rms.bitPattern == 0x3fb5_31a2_f10e_9eb4)
      #expect(fit.maxDeviation.bitPattern == 0x3fdf_66fb_d75f_4fbb)
    #else
      for (field, bits) in zip(fields, before) {
        #expect(abs(field - Double(bitPattern: bits)) < 1e-5, "\(field) against \(Double(bitPattern: bits))")
      }
      #expect(abs(fit.rms - Double(bitPattern: 0x3fb5_31a2_f10e_9eb4)) < 1e-5)
      #expect(abs(fit.maxDeviation - Double(bitPattern: 0x3fdf_66fb_d75f_4fbb)) < 1e-5)
    #endif
    // every point of every modelled outline measured by the nearest-point index (decision 224.2), which computes at
    // least the distance to the segment it starts from, and on average under 16 of them
    let points = contour.curve.count
    #expect(work.modelled > 0)
    #expect(work.evaluations <= 1050, "\(work.evaluations) cost evaluations")
    #expect(work.segments >= work.modelled * points, "\(work.segments) segment distances")
    #expect(work.segments <= 16 * work.modelled * points, "\(work.segments) segment distances")
  }
}

/// The body `timed(limit:_:)` runs on its own thread, and what the runs gave. The thread that made it waits until the
/// runs end before it reads them.
private final class TimedRuns<T>: @unchecked Sendable {
  var body: (() -> T)?
  var value: T?
  var best: Duration?

  init(_ body: @escaping () -> T) { self.body = body }
}
