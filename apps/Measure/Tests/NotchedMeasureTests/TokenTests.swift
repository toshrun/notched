import Foundation
import Testing

@testable import NotchedMeasure

/// Notched Measure's sources hold no colour literal, amber, or shadow (NotchFit's tests check the vendored library): see docs/design/rules.md.
struct TokenTests {
  private static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

  /// Every Swift file under the sources of both apps, as name and text.
  private static func sources() throws -> [(name: String, text: String)] {
    var found: [(String, String)] = []
    for app in ["apps/Measure/Sources"] {
      let base = root.appendingPathComponent(app)
      let walker = try #require(FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil))
      for case let url as URL in walker where url.pathExtension == "swift" {
        found.append((url.path.replacingOccurrences(of: root.path + "/", with: ""), try String(contentsOf: url)))
      }
    }
    return found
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
}
