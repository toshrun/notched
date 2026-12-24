import Foundation
import Testing

@testable import NotchedMeasure

/// Notched Measure's sources hold no colour, radius, or type size of their own, no amber, and no shadow (NotchFit's
/// tests check the vendored library and the patterns): see docs/design/rules.md.
struct TokenTests {
  private static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

  /// Every Swift file under the app's sources, as name and text.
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

  /// The lines of the app's sources that are code, each with its file and line number.
  private static func codeLines() throws -> [(place: String, line: String)] {
    try sources().flatMap { name, text in
      text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { i, line in
        line.trimmingCharacters(in: .whitespaces).hasPrefix("//") ? nil : ("\(name):\(i + 1)", String(line))
      }
    }
  }

  /// A colour written in an app instead of taken from the library: a literal, a system colour, which follows the
  /// system's appearance and accent instead of the library's, or a `Divider`, which draws macOS's separator colour
  /// under whatever is laid over it. `Color.clear` is no colour.
  static let colourLiteral =
    #"\bDivider\(|Color\(\s*\.sRGB|srgbRed|NSColor\((calibrated|deviceRed|white|red)|CGColor\((red|gray|srgbRed|genericGray)|0x[0-9a-fA-F]{6}|#colorLiteral|\.white\b|\.black\b|\.gray\b|Color\.(white|black|gray|red|orange|blue|green|yellow|pink|purple|primary|secondary|accentColor)\b|NSColor\.[a-z]|[(\s,:?]\.(primary|secondary|tertiary|quaternary|red|orange|blue|green|yellow)\b"#

  /// A material: macOS blurs what lies behind it and tints it, so macOS, not the library, sets part of its colour. The
  /// one material docs/design/rules.md names is NotchFit's toast's backdrop blur; Notched Measure draws none.
  static let material =
    #"\b(ultraThin|thin|regular|thick|ultraThick)Material\b|\bMaterial\.|[(\s,:?]\.bar\b|NSVisualEffectView"#

  /// A corner radius written as a number, as SwiftUI and Core Graphics take one.
  static let radiusLiteral = #"(cornerRadius|cornerWidth|cornerHeight):\s*[0-9]"#

  /// A type size written as a number, or a system text style, whose size is the system's.
  static let typeLiteral = #"\b(size|ofSize|fontSize):\s*[0-9]|fontSize\s*=\s*[0-9]|\.font\(\.(?!system\()"#

  @Test func noColourLiteralOutsideTheLibrary() throws {
    let literal = try Regex(Self.colourLiteral)
    let material = try Regex(Self.material)
    for (place, line) in try Self.codeLines() {
      #expect(!line.contains(literal), "\(place) holds a colour literal or a system colour: \(line)")
      #expect(!line.contains(material), "\(place) draws a material, whose colour macOS sets: \(line)")
    }
  }

  @Test func noRadiusLiteralOutsideTheLibrary() throws {
    let literal = try Regex(Self.radiusLiteral)
    for (place, line) in try Self.codeLines() {
      #expect(!line.contains(literal), "\(place) holds a radius literal: \(line)")
    }
  }

  @Test func noTypeSizeOutsideTheLibrary() throws {
    let literal = try Regex(Self.typeLiteral)
    for (place, line) in try Self.codeLines() {
      #expect(!line.contains(literal), "\(place) holds a type size or a system text style: \(line)")
    }
  }

  /// No text field in macOS's own bezel and colours: each is drawn by `lookField()` in the library's fill, rim, radius
  /// and type, as frame 01 draws it.
  @Test func everyTextFieldIsDrawnInLibraryValues() throws {
    let bezel = try Regex(#"\.textFieldStyle\(\s*\.(roundedBorder|squareBorder|automatic)\b"#)
    for (place, line) in try Self.codeLines() {
      #expect(!line.contains(bezel), "\(place) draws a text field in macOS's bezel: \(line)")
    }
    var fields = 0
    for (name, text) in try Self.sources() {
      for field in text.matches(of: #/\bTextField\(/#) {
        fields += 1
        // the field's statement and its modifiers
        let statement = text[field.range.lowerBound...].prefix(400)
        #expect(statement.contains(".lookField()"), "\(name): a TextField not drawn by lookField()")
      }
    }
    #expect(fields > 0, "the handle field is found")
  }

  /// No form section heading in the system's bold: a section titled by a string takes the system's heading type, so
  /// every heading is a `SectionTitle`, the library's section type in its secondary text colour.
  @Test func everySectionHeadingTakesTheLibrarysType() throws {
    let system = try Regex(#"\bSection\(\s*""#)
    let heading = try Regex(#"header:\s*\{(?!\s*SectionTitle\()"#)
    var headings = 0
    for (name, text) in try Self.sources() {
      #expect(!text.contains(system), "\(name): a section titled by a string, in the system's heading type")
      #expect(!text.contains(heading), "\(name): a section heading that is not a SectionTitle")
      headings += text.matches(of: #/header:\s*\{\s*SectionTitle\(/#).count
    }
    #expect(headings == 5, "the Measure tab's five sections each have a SectionTitle: \(headings)")
  }

  /// Every button in the tabs is in a `ButtonRow`, which sets the row at the right and its primary last, as frames 01
  /// and 08 draw them; a button written on its own sits wherever its container puts it, whether its label is a string
  /// or a closure. The alert's OK is macOS's; `Look.swift` holds the row itself and the Copy chip inside a command line.
  @Test func everyButtonIsInAButtonRow() throws {
    let button = try Regex(#"\bButton\s*[({]|\.primaryAction\(\)"#)
    for (place, line) in try Self.codeLines() where !place.contains("/Look.swift:") {
      guard line.contains(button), !line.contains(#"Button("OK") { model.message = nil }"#) else { continue }
      Issue.record("\(place) draws a button outside a ButtonRow: \(line)")
    }
  }

  @Test func noAmberNoShadowNoLitEdge() throws {
    // amber, a shadow, a lit edge, and the library's warm yellow, which reads as amber: `stateYou` and its family
    let banned = try Regex(
      #"(?i)\bamber\b|\bgold\b|\borange\b|stateYou|youFill|tintYou|badgeHostYou|\.shadow\(|shadow(Radius|Opacity|Offset)|edgeHi|hudEdgeHi"#
    )
    for (place, line) in try Self.codeLines() {
      #expect(!line.contains(banned), "\(place): \(line)")
    }
  }
}
