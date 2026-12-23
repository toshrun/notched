import Foundation
import NotchFitCore
import NotchedCore
import Testing

/// SHA-256 of `bytes`, lowercase hex.
private func sha256(_ bytes: [UInt8]) -> String {
  var h = SHA256()
  h.update(bytes)
  return h.finalize().hex
}

/// The fits whose outputs are pinned: the ones SymmetryTests uses, an elliptical one, and one with squarer corners.
private func goldenFits() -> [(name: String, fit: HandFit)] {
  var elliptical = fit(corner: 20, shoulder: 4)
  elliptical.toggleCircular()
  elliptical.setCornerX(14)
  elliptical.setCornerY(26)
  var square = fit(corner: 20, shoulder: 6)
  square.setExponent(3.5)
  return [
    ("plain", fit()), ("wide-round", fit(halfWidth: 185, depth: 70, corner: 20)),
    ("corner12-shoulder8", fit(corner: 12, shoulder: 8)), ("corner28-shoulder3", fit(corner: 28, shoulder: 3)),
    ("small", fit(halfWidth: 100, depth: 33, corner: 7, shoulder: 5)), ("elliptical", elliptical),
    ("squareness-3.5", square), ("sharp-small", fit(halfWidth: 20, depth: 10)),
    ("tiny-corner", fit(halfWidth: 50, depth: 40, corner: 3, shoulder: 2)),
    ("big-shoulder", fit(halfWidth: 60, depth: 50, corner: 45, shoulder: 20)),
  ]
}

/// What one fit writes: its profile file, its ordered dots, and its picture over one window.
private struct Outputs: Equatable, CustomStringConvertible {
  var profile: String
  var dots: String
  var raster: String
  var description: String { "profile \(profile) dots \(dots) raster \(raster)" }

  init(_ f: HandFit) throws {
    let bytes = try f.profile(key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "iamramtin")
      .fileBytes()
    profile = sha256(bytes)
    dots = sha256(Array(f.dots.map { "\($0.column),\($0.row);" }.joined().utf8))
    raster = sha256(f.raster(window: PixelRect(x: 1300, y: 0, width: 424, height: 90), apronDistance: 48))
  }

  init(profile: String, dots: String, raster: String) {
    self.profile = profile
    self.dots = dots
    self.raster = raster
  }
}

@Suite struct GoldenTests {
  /// The published hand fit is a NotchFit output: halfWidth 184, depth 64, circular corner 19, shoulder 11.
  @Test func publishedHandFitRegeneratesByteForByte() throws {
    let url = packageRoot.appendingPathComponent(
      "Sources/NotchedProfiles/Profiles/Mac17,2-3024x1964-hand-fit-2026-11-07.json")
    let published = [UInt8](try Data(contentsOf: url))
    let regenerated = try fit(corner: 19, shoulder: 11).profile(
      key: testKey, fingerprint: testFingerprint, date: "2026-11-07", contributor: "iamramtin"
    ).fileBytes()
    #expect(regenerated == published)
  }

  @Test func mirroredFitsKeepTheirBytes() throws {
    let expected = Self.pinned
    for (name, f) in goldenFits() {
      let out = try Outputs(f)
      #expect(out == expected[name], "\(name): \(out)")
    }
  }

  fileprivate static let pinned: [String: Outputs] = [
    "plain": Outputs(
      profile: "801bba58371bbe2bca5396f7bdd5a14509558e2bafb4198d0ffc7ec9acdb2059",
      dots: "6b40f47848e6e1a0b831a52bb5bdd45172a646251433a17efa30f8c3b460df7a",
      raster: "774533104de22ff2d1f71012132ae96f49066825388e8e495eb05755c2afc514"),
    "wide-round": Outputs(
      profile: "a9f3d1643fd1ef54b0dd1a1280ba55654def1d072526e6bbeae295f96c3145b9",
      dots: "c815a70b7011c3e500459048faf6f874292c53eb7d674665d8eac08c7ce4ab21",
      raster: "34d2b77d88c799e601e08064c954caf19dadfe7216c431d7be1fa1c34b1e0447"),
    "corner12-shoulder8": Outputs(
      profile: "06826fbf356baa6071ab914e73d8a2f41113e85041858bae02d6704dac866afb",
      dots: "380fcf471bafeae12a257acf90c5c7293e45807b3406042ad4b779d45131a529",
      raster: "0b87bcededb490e40c6138db2373cbddf4bf85e7c1225b481eab55a82e690cc7"),
    "corner28-shoulder3": Outputs(
      profile: "5be5e4848e78cdf2a5c0c9d241defbcef10fd68f887ecbb52dc6ba8d9ed91ab2",
      dots: "f1f6da8b489b7275a774a19993a33b3937148e3ad767e9eddebf6873f5bab31d",
      raster: "865cf205af5372597a8beebfeea3c205782612a4ce2ff304583548cdee2bb9a5"),
    "small": Outputs(
      profile: "c1c7d17fbeaa0b752ae6fc6e4b1eea1430640ed3d3176043b184d834f8b7f985",
      dots: "88f8150047aa54dc7eb2bcaf355ce4441bf1cebbd808b716da63242790d28b8a",
      raster: "46455b22900b8f53989b902fc092d3fb11287c48710e9eebf28d7203b2d3d576"),
    "elliptical": Outputs(
      profile: "80ab899a612705499f261b3b321a5d645c111f48574ff6eae38ec3cf5f51235c",
      dots: "78ba2acf48c4e062f8be1a795e49584ebcf4d8b6664a1f110d2498f402db2e65",
      raster: "d59d95a9f284c9e074b08572c303002556e177917223a8540679f887cc417d92"),
    "squareness-3.5": Outputs(
      profile: "356fea388f1829439dd2630146029657c330b82f15659bf0e6e8ad9825be694c",
      dots: "75468ef1a4ee21cd8d6c1d4ed3ee8169cc9cfd06f7c755eca3081bda1ddb7c56",
      raster: "a63109ae24bf271d98c53cf301f9f591ffc82602951faabaa0f1c5dcbc38cbc5"),
    "sharp-small": Outputs(
      profile: "586e04cd79cea7df2219eda7c55e79641e0ffc54dd2a393534d42b2fff86c19d",
      dots: "42be5bfc62b86b1f6808432133ac0892f61f6cdadbf9362ac0f03ac94af9f02c",
      raster: "7c31ba799e9523766bceb41054743688034998d64938773ac4937c3827504226"),
    "tiny-corner": Outputs(
      profile: "30ecef1a3d31988ef4d18bab8bafcd039aa199f2c018d1d3c887f2451863d7a7",
      dots: "fcf16e6d469469240e1829ce0c2af683607f5f02fb86600f443f1e74f56fb8ac",
      raster: "458e7e8f812f17d291dc057761d3aaab835aef72f019e0abaa8f5754ca76deeb"),
    "big-shoulder": Outputs(
      profile: "59a3e433a3be3340c055a0107939ea04548f4497bae010432e6744b5b86a9128",
      dots: "4bbee3bc6ebd122f67b23d407e3a0d8ab1394d363a63b0e13e700b8257a1a514",
      raster: "328cc65c981f393ab8c0f3ea0f48349ebcd93a9c950cd17d32958db46cc3aa3e"),
  ]
}
