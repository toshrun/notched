import Foundation
import NotchedCore
import Testing

@testable import Notched
@testable import NotchedMac

private let vector = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().appendingPathComponent("vectors/profile-synthetic-seed.json").path

private func seed(id: String, date: String) throws -> Profile {
  var p = try loadProfile(atPath: vector)
  p.id = id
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

/// `ScreenShape` and `Notch` combine published profiles and seeds by the one rule: a published profile at `seed` or
/// better wins over a saved seed, whatever its date.
@Suite struct SeedPrecedenceTests {
  @Test @MainActor func screenShapeKeepsThePublishedSeedOverANewerSavedOne() throws {
    let published = try seed(id: "published-seed", date: "2026-01-01")
    let saved = try seed(id: "saved-seed", date: "2026-12-01")
    let shape = ScreenShape(facts: facts(), allowSeed: true, seeds: [saved], published: [published])
    #expect(shape.profileID == "published-seed" && shape.trust == .seed)
    let alone = ScreenShape(facts: facts(), allowSeed: true, seeds: [saved], published: [])
    #expect(alone.profileID == "saved-seed")
  }

  @Test func notchKeepsThePublishedSeedOverANewerSavedOne() throws {
    let published = try seed(id: "published-seed", date: "2026-01-01")
    let saved = try seed(id: "saved-seed", date: "2026-12-01")
    let notch = try #require(
      Notch(display: facts(), extra: [], seeds: [saved], published: [published], allowSeed: true))
    #expect(notch.profile?.id == "published-seed")
    let alone = try #require(Notch(display: facts(), extra: [], seeds: [saved], published: [], allowSeed: true))
    #expect(alone.profile?.id == "saved-seed")
  }
}
