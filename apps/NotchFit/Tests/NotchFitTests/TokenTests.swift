import CryptoKit
import Foundation
import NotchFitCore
import Rigging
import SwiftUI
import Testing

@testable import NotchFit

/// The Rigging library's values, vendored once in vendor/Rigging, and the apps' use of them: see docs/design/rules.md.
struct TokenTests {
  private static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

  private static func read(_ path: String) throws -> String {
    try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
  }

  /// Every Swift file under the sources of both apps, as name and text.
  private static func sources() throws -> [(name: String, text: String)] {
    var found: [(String, String)] = []
    for app in ["apps/NotchFit/Sources", "apps/Measure/Sources"] {
      let base = root.appendingPathComponent(app)
      let walker = try #require(FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil))
      for case let url as URL in walker where url.pathExtension == "swift" {
        found.append((url.path.replacingOccurrences(of: root.path + "/", with: ""), try String(contentsOf: url)))
      }
    }
    return found
  }

  @Test func theVendoredFileIsTheLibrarysAndMatchesItsVersion() throws {
    let vendored = try Data(
      contentsOf: Self.root.appendingPathComponent("vendor/Rigging/Sources/Rigging/RiggingNotched.swift"))
    let library = try Data(contentsOf: Self.root.appendingPathComponent("docs/design/rigging/RiggingNotched.swift"))
    #expect(vendored == library, "vendor/Rigging's copy differs from docs/design/rigging/RiggingNotched.swift")
    let digest = SHA256.hash(data: vendored).map { String(format: "%02x", $0) }.joined()
    #expect(
      digest == RiggingVendor.sha256, "RiggingNotched.swift changed: update RiggingVendor.sha256 and .version together")
    let version = try Self.read("vendor/Rigging/VERSION").trimmingCharacters(in: .whitespacesAndNewlines)
    #expect(Int(version) == RiggingVendor.version)
    let libraryVersion = try Self.read("docs/design/rigging/VERSION").trimmingCharacters(in: .whitespacesAndNewlines)
    #expect(Int(libraryVersion) == RiggingVendor.version)
  }

  @Test func noColourLiteralOutsideTheLibrary() throws {
    let literal = try Regex(
      #"Color\(\s*\.sRGB|srgbRed|NSColor\((calibrated|deviceRed|white|red)|0x[0-9a-fA-F]{6}|#colorLiteral|\.white\b|\.black\b|Color\.(white|black|red|orange|blue|green|yellow)\b|\.foregroundStyle\(\.(red|orange|blue)\)"#
    )
    for (name, text) in try Self.sources() {
      let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
      for (i, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
        #expect(!line.contains(literal), "\(name):\(i + 1) holds a colour literal: \(line)")
      }
    }
  }

  @Test func noAmberNoShadowNoLitEdge() throws {
    let banned = try Regex(#"(?i)\bamber\b|\bgold\b|\.shadow\(|edgeHi|hudEdgeHi"#)
    for (name, text) in try Self.sources() {
      let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
      for (i, line) in lines.enumerated() where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
        #expect(!line.contains(banned), "\(name):\(i + 1): \(line)")
      }
    }
  }

  @Test func everyTypeSizeIsALibrarySizeOrNamedInTheRules() throws {
    let library = try Self.read("vendor/Rigging/Sources/Rigging/RiggingNotched.swift")
    for (name, size) in [
      ("caption", Size.caption), ("secondary", Size.secondary), ("body", Size.body), ("heading", Size.heading),
      ("title", Size.title),
    ] {
      #expect(library.contains("size: \(Int(size)), weight"), "Size.\(name) \(size) is not a library type size")
    }
    let rules = try Self.read("docs/design/rules.md")
    #expect(rules.contains("`Size.glyph`"), "the sizes the library lacks are named in docs/design/rules.md")
  }

  @Test func aCardAtTheNotchRoundsFromTheNotchAndItsPadding() {
    #expect(NotchCard.radius(notch: 8.5, padding: 16) == 24.5)
    #expect(NotchCard.radius(notch: 10, padding: 12) == 22)
    #expect(NotchCard.radius() == NotchCard.referenceNotchRadius + NotchCard.padding)
  }

  /// The portable picture's bytes (NotchFitCore cannot import SwiftUI) are the library's colours.
  @Test func thePicturesColoursAreTheLibrarys() throws {
    func bytes(_ c: Color) -> [UInt8] {
      let ns = NSColor(c).usingColorSpace(.sRGB)!
      return [ns.redComponent, ns.greenComponent, ns.blueComponent].map { UInt8(($0 * 255).rounded()) } + [255]
    }
    #expect(FitColour.slack == bytes(RiggingNotched.Dark.stageWall))
    #expect(FitColour.dot == bytes(RiggingNotched.Dark.hudBtnAccent))
    #expect(FitColour.mark == bytes(RiggingNotched.Dark.stageOutline))
  }
}
