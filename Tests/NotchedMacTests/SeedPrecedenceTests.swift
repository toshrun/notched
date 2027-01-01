import Foundation
import NotchedCore
import NotchedProfiles
import Testing

@testable import Notched
@testable import NotchedMac

private let vector = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().appendingPathComponent("vectors/profile-synthetic-seed.json").path

private func seed(id: String, date: String, status: ProfileStatus = .seed) throws -> Profile {
  var p = try loadProfile(atPath: vector)
  p.id = id
  p.status = status
  if status.isAuthoritative {
    p.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
    p.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
  }
  p.measurements = [Measurement(method: .edgeIntegration, version: "0.0.0", date: date, contributor: "test")]
  return try p.sealed()
}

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

/// A Mac17,2 at its native mode, keyed as the published hand fit is.
private func mac17Facts() -> DisplayFacts {
  let key = ProfileKey(
    modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41052)
  let geometry = DisplayGeometry(
    panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
    pointHeight: 982)
  return DisplayFacts(
    displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in", key: key,
    fingerprint: Fingerprint(reportedNotch: Rect(x: 663.5, y: 0, width: 185, height: 32), scale: 2),
    geometry: geometry)
}

/// One row of the seed table: what is published, whether a seed is saved on this Mac, and the profile that answers
/// (nil for the reported rectangle).
private struct Row: CustomStringConvertible {
  enum Published { case nothing, seed, measured }
  let allowSeed: Bool
  let published: Published
  let saved: Bool
  let answer: String?

  var description: String { "allowSeed \(allowSeed), published \(published), saved \(saved)" }
}

/// Every combination. With `allowSeed` true the answers are the ones before #234; with it false a published seed still
/// answers, and a saved seed never does.
private let rows: [Row] = [
  Row(allowSeed: true, published: .nothing, saved: false, answer: nil),
  Row(allowSeed: true, published: .nothing, saved: true, answer: "saved-seed"),
  Row(allowSeed: true, published: .seed, saved: false, answer: "published-seed"),
  Row(allowSeed: true, published: .seed, saved: true, answer: "saved-seed"),
  Row(allowSeed: true, published: .measured, saved: false, answer: "published-measured"),
  Row(allowSeed: true, published: .measured, saved: true, answer: "published-measured"),
  Row(allowSeed: false, published: .nothing, saved: false, answer: nil),
  Row(allowSeed: false, published: .nothing, saved: true, answer: nil),
  Row(allowSeed: false, published: .seed, saved: false, answer: "published-seed"),
  Row(allowSeed: false, published: .seed, saved: true, answer: "published-seed"),
  Row(allowSeed: false, published: .measured, saved: false, answer: "published-measured"),
  Row(allowSeed: false, published: .measured, saved: true, answer: "published-measured"),
]

/// The profiles of the table: a published seed, a published measured profile, and a newer seed saved on this Mac.
private struct Profiles {
  let publishedSeed: Profile
  let publishedMeasured: Profile
  let saved: Profile

  init() throws {
    publishedSeed = try seed(id: "published-seed", date: "2026-01-01")
    publishedMeasured = try seed(id: "published-measured", date: "2026-01-01", status: .measured)
    saved = try seed(id: "saved-seed", date: "2026-12-01")
  }

  func published(_ row: Row) -> [Profile] {
    switch row.published {
    case .nothing: []
    case .seed: [publishedSeed]
    case .measured: [publishedMeasured]
    }
  }

  func seeds(_ row: Row) -> [Profile] { row.saved ? [saved] : [] }

  func profile(_ id: String?) -> Profile? { [publishedSeed, publishedMeasured, saved].first { $0.id == id } }
}

/// `ScreenShape` and `Notch` combine published profiles and seeds by the one rule: a saved seed answers
/// before a published `seed`, and a published profile at `measured` or better wins over it, whatever its date.
/// `allowSeed` says whether seeds saved on this Mac count; a published seed answers either way.
@Suite struct SeedPrecedenceTests {
  @Test @MainActor func screenShapeAnswersWithTheSavedSeedBeforeAPublishedSeed() throws {
    let published = try seed(id: "published-seed", date: "2026-01-01")
    let saved = try seed(id: "saved-seed", date: "2026-12-01")
    let shape = ScreenShape(facts: facts(), allowSeed: true, seeds: [saved], published: [published])
    #expect(shape.profileID == "saved-seed" && shape.trust == .seed)
    let measured = try seed(id: "published-measured", date: "2026-01-01", status: .measured)
    let over = ScreenShape(facts: facts(), allowSeed: true, seeds: [saved], published: [measured])
    #expect(over.profileID == "published-measured")
    let off = ScreenShape(facts: facts(), allowSeed: false, seeds: [], published: [measured])
    #expect(off.profileID == "published-measured")
    let alone = ScreenShape(facts: facts(), allowSeed: true, seeds: [saved], published: [])
    #expect(alone.profileID == "saved-seed")
  }

  @Test func notchAnswersWithTheSavedSeedBeforeAPublishedSeed() throws {
    let published = try seed(id: "published-seed", date: "2026-01-01")
    let saved = try seed(id: "saved-seed", date: "2026-12-01")
    let notch = try #require(
      Notch(display: facts(), extra: [], seeds: [saved], published: [published], allowSeed: true))
    #expect(notch.profile?.id == "saved-seed")
    let measured = try seed(id: "published-measured", date: "2026-01-01", status: .measured)
    let over = try #require(
      Notch(display: facts(), extra: [], seeds: [saved], published: [measured], allowSeed: true))
    #expect(over.profile?.id == "published-measured")
    let off = try #require(
      Notch(display: facts(), extra: [], seeds: [], published: [measured], allowSeed: false))
    #expect(off.profile?.id == "published-measured")
    let alone = try #require(Notch(display: facts(), extra: [], seeds: [saved], published: [], allowSeed: true))
    #expect(alone.profile?.id == "saved-seed")
  }

  /// Each row through `ScreenShape`: the profile, its trust label, and its digest.
  @Test func screenShapeGivesAPublishedSeedWithSeedsOff() throws {
    let profiles = try Profiles()
    for row in rows {
      let shape = ScreenShape(
        facts: facts(), allowSeed: row.allowSeed, seeds: profiles.seeds(row), published: profiles.published(row))
      let expected = profiles.profile(row.answer)
      #expect(shape.profileID == row.answer, "\(row)")
      #expect(shape.profileDigest == expected?.digest, "\(row)")
      let trust: ScreenShape.Trust =
        switch expected?.status {
        case nil: .systemReported
        case .seed: .seed
        default: .measured(errorPixels: 0.3)
        }
      #expect(shape.trust == trust, "\(row)")
      #expect(shape.cutout == .notch, "\(row)")
    }
  }

  /// Each row through `Notch`: the profile, its status, and the data product the outline comes from.
  @Test func notchGivesAPublishedSeedWithSeedsOff() throws {
    let profiles = try Profiles()
    for row in rows {
      let notch = try #require(
        Notch(
          display: facts(), extra: [], seeds: profiles.seeds(row), published: profiles.published(row),
          allowSeed: row.allowSeed), "\(row)")
      let expected = profiles.profile(row.answer)
      #expect(notch.profile?.id == row.answer, "\(row)")
      #expect(notch.status == expected?.status ?? .reported, "\(row)")
      #expect(notch.source == (expected == nil ? .reportedGeometry : .profile), "\(row)")
    }
  }

  /// A seed among `extraProfiles` is one of this Mac's, not a published one: it needs `allowSeed`.
  @Test func notchCountsASeedAmongTheExtraProfilesOnlyWithSeedsOn() throws {
    let extra = try seed(id: "extra-seed", date: "2026-06-01")
    let off = try #require(Notch(display: facts(), extra: [extra], seeds: [], published: [], allowSeed: false))
    #expect(off.profile == nil && off.status == .reported)
    let on = try #require(Notch(display: facts(), extra: [extra], seeds: [], published: [], allowSeed: true))
    #expect(on.profile?.id == "extra-seed" && on.status == .seed)
  }

  /// The profiles published with Notched: the Mac17,2 hand fit gives the outline with seeds off, at `seed`.
  @Test func notchGivesThePublishedHandFitWithSeedsOff() throws {
    let fit = try #require(BundledProfiles.all.first { $0.key == mac17Facts().key && $0.status == .seed })
    let notch = try #require(Notch(display: mac17Facts(), profiles: BundledProfiles.all, allowSeed: false))
    #expect(notch.status == .seed && notch.source == .profile)
    #expect(notch.profile?.id == fit.id)
  }
}
