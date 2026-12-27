import Foundation
import NotchedCore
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

/// `ScreenShape` and `Notch` combine published profiles and seeds by the one rule: a saved seed answers
/// before a published `seed`, and a published profile at `measured` or better wins over it, whatever its date.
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
}
