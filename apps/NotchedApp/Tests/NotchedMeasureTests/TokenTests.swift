import AppKit
import Foundation
import Rigging
import SwiftUI
import Testing

@testable import NotchedMeasure

/// Notched Measure's sources hold no colour, radius, or type size of their own, no amber, and no shadow (NotchFit's
/// tests check the vendored library and the patterns): see docs/design/rules.md.
struct TokenTests {
  private static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

  /// Every Swift file under `folders`, the app's sources unless named, as name and text.
  private static func sources(in folders: [String] = ["apps/NotchedApp/Sources/NotchedMeasure"]) throws -> [(
    name: String, text: String
  )] {
    var found: [(String, String)] = []
    for app in folders {
      let base = root.appendingPathComponent(app)
      let walker = try #require(FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil))
      for case let url as URL in walker where url.pathExtension == "swift" {
        found.append((url.path.replacingOccurrences(of: root.path + "/", with: ""), try String(contentsOf: url)))
      }
    }
    return found
  }

  /// The lines of the sources under `folders` that are code, the app's unless named, each with its file and line
  /// number.
  private static func codeLines(in folders: [String] = ["apps/NotchedApp/Sources/NotchedMeasure"]) throws -> [(
    place: String, line: String
  )] {
    try sources(in: folders).flatMap { name, text in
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
  /// any heading is a `SectionTitle`, the library's section type in its secondary text colour. The Measure tab is a
  /// card now, with no form and no section.
  @Test func everySectionHeadingTakesTheLibrarysType() throws {
    let system = try Regex(#"\bSection\(\s*""#)
    let heading = try Regex(#"header:\s*\{(?!\s*SectionTitle\()"#)
    for (name, text) in try Self.sources() {
      #expect(!text.contains(system), "\(name): a section titled by a string, in the system's heading type")
      #expect(!text.contains(heading), "\(name): a section heading that is not a SectionTitle")
      #expect(!text.contains("Form {"), "\(name): a form, where the Measure tab is one card")
    }
  }

  /// Every button of the window is a card button, drawn with the fit's parts as the drawings draw them (146.11): its
  /// style is the card's (`CardButtonStyle`, which `CardKeyButton` gives it), or it is a plain one round a row, a chip,
  /// a tab, Details, a key or the Copy chip inside a command line. No button keeps the look's old capsule or takes a system
  /// style; the alert's OK is macOS's.
  @Test func everyButtonIsACardButton() throws {
    let lines = try Self.codeLines()
    #expect(lines.contains { $0.place.contains("/ReportCard.swift:") }, "the Report's card is read")
    for (place, line) in lines {
      for old in ["ButtonRow(", "RowButton(", "LookButtonStyle", ".primaryAction()", ": ButtonStyle"] {
        #expect(!line.contains(old), "\(place) draws a button the old way (\(old)): \(line)")
      }
      if line.contains(".buttonStyle(") {
        #expect(
          line.contains(".buttonStyle(CardButtonStyle(") || line.contains(".buttonStyle(.plain)"),
          "\(place) styles a button other than as a card button: \(line)")
      }
    }
  }

  /// The Measure card draws with the fit's parts (254.5): no capsule, button style or keycap of its own, nor the
  /// look's, and every button it draws takes the card's button style, or is a plain one round a chip, a tile or a key.
  @Test func theMeasureCardDrawsWithTheFitsParts() throws {
    let lines = try Self.codeLines().filter {
      $0.place.contains("/MeasureCard.swift:") || $0.place.contains("/CardKeys.swift:")
    }
    #expect(lines.count > 100, "MeasureCard.swift is read")
    for (place, line) in lines {
      for part in ["Capsule(", ": ButtonStyle", "Radius.code", "LookButtonStyle", "primaryAction()", "ButtonRow("] {
        #expect(!line.contains(part), "\(place) draws its own part (\(part)): \(line)")
      }
    }
    let text = lines.map(\.line).joined(separator: "\n")
    for part in ["CardButtonStyle(", "Chip(", "IconTile(", "Disclosure(", "keys: keycap"] {
      #expect(text.contains(part), "the card takes \(part) from the fit's parts")
    }
    for (place, line) in lines where line.contains(".buttonStyle(") {
      #expect(
        line.contains(".buttonStyle(CardButtonStyle(") || line.contains(".buttonStyle(.plain)"),
        "\(place) styles a button other than with the card's style: \(line)")
    }
  }

  /// The button names are the issue's and the drawings' (Save, Reduce, Open: 146.11), and a name that says less than
  /// the old one keeps it, without its ellipsis, as help text: #163.
  @Test func theButtonNamesAreTheIssues() {
    let table = ButtonName.allCases.map { [$0.title, $0.help ?? ""] }
    #expect(
      table == [
        ["Import seed", "Import a row-mask file as seed"], ["Probe a file", "Probe from a row-mask file"],
        ["Show target", "Show camera target"], ["Export logs", ""], ["Save", "Export profile"],
        ["Reduce", "Reduce selected"], ["Open", "Open profile"], ["Save", ""], ["Choose in Finder", ""],
      ])
  }

  /// No button in Notched Measure or the Notched app ends in an ellipsis: no string literal in either app's sources,
  /// or in the HUD the fit draws from NotchFitCore, ends in one.
  @Test func noButtonEndsInAnEllipsis() throws {
    let folders = ["apps/NotchedApp/Sources", "Sources/NotchFitCore"]
    let ellipsis = try Regex(#"(…|\.\.\.)""#)
    let lines = try Self.codeLines(in: folders)
    #expect(lines.contains { $0.place.hasPrefix("apps/NotchedApp/") }, "the Notched app's sources are read")
    #expect(lines.contains { $0.place.hasPrefix("Sources/NotchFitCore/") }, "NotchFitCore's sources are read")
    for (place, line) in lines {
      #expect(!line.contains(ellipsis), "\(place) holds a literal ending in an ellipsis: \(line)")
    }
  }

  /// The views name the buttons from the name table, so a title cannot drift from it: no source outside Look.swift
  /// writes a table title as a literal, and the views (Views.swift, MeasureCard.swift, ReportCard.swift and
  /// InspectorCard.swift) use every name.
  @Test func theViewsNameTheButtonsFromTheTable() throws {
    let sources = try Self.sources()
    for (name, text) in sources where !name.hasSuffix("/Look.swift") {
      for button in ButtonName.allCases {
        #expect(!text.contains("\"\(button.title)\""), "\(name) writes \"\(button.title)\" as a literal")
      }
    }
    let views = sources.filter {
      ["/Views.swift", "/MeasureCard.swift", "/ReportCard.swift", "/InspectorCard.swift"].contains(
        where: $0.name.hasSuffix)
    }
    #expect(views.count == 4)
    let text = views.map(\.text).joined()
    for button in ButtonName.allCases {
      #expect(text.contains(".\(button)"), "the views do not use .\(button)")
    }
  }

  /// A card button shows its help text, and the Report's buttons give theirs: Save says it exports the profile and
  /// Reduce that it reduces the selection. A hosted SwiftUI window shows its buttons to no accessibility reader in a
  /// test, so this reads the sources: weaker than reading the drawn button's help.
  @Test func theCardButtonsGiveTheirHelp() throws {
    let sources = try Self.sources()
    let keys = try #require(sources.first { $0.name.hasSuffix("/CardKeys.swift") }?.text)
    #expect(keys.contains(".help(help ?? \"\")"), "the card button sets its help")
    let report = try #require(sources.first { $0.name.hasSuffix("/ReportCard.swift") }?.text)
    #expect(report.contains("help: ReportCardState.help(button.action)"), "the Report's buttons pass theirs")
    #expect(ReportCardState.help(.save) == "Export profile" && ReportCardState.help(.reduce) == "Reduce selected")
    let inspector = try #require(sources.first { $0.name.hasSuffix("/InspectorCard.swift") }?.text)
    #expect(inspector.contains("help: ButtonName.openProfile.help"), "the Inspector's Open says it opens a profile")
  }

  /// The Details row tells VoiceOver whether it is expanded or collapsed and keeps its label: the Report and the
  /// Inspector draw it with the fit's `Disclosure`, which says so. A hosted SwiftUI window shows its views to no accessibility reader in a
  /// test, so this reads the sources, as `theCardButtonsGiveTheirHelp` does.
  @Test func theDetailsRowNamesItsState() throws {
    let parts = try String(
      contentsOf: Self.root.appendingPathComponent("apps/NotchedApp/Sources/NotchFit/Parts.swift"), encoding: .utf8)
    let start = try #require(parts.range(of: "public struct Disclosure: View {"))
    let end = try #require(parts.range(of: "\n}\n", range: start.upperBound..<parts.endIndex))
    let disclosure = parts[start.lowerBound..<end.lowerBound]
    #expect(
      disclosure.contains(#".accessibilityValue(isOpen ? "expanded" : "collapsed")"#),
      "the row says expanded or collapsed")
    #expect(disclosure.contains(".accessibilityLabel(title)"), "the row keeps its label")
    let report = try #require(try Self.sources().first { $0.name.hasSuffix("/ReportCard.swift") }?.text)
    #expect(report.contains(#"Disclosure(title: "Details""#), "the Report's row is Details, drawn by Disclosure")
    let inspector = try #require(try Self.sources().first { $0.name.hasSuffix("/InspectorCard.swift") }?.text)
    #expect(inspector.contains(#"Disclosure(title: "Details""#), "the Inspector's row is Details, drawn by Disclosure")
  }

  /// No line of Measure says the panel's layout is not confirmed (#258): the stripe order is a line of Details, and no
  /// source holds the old wording.
  @Test func noLineSaysThePanelsLayoutIsNotConfirmed() throws {
    let old = try Regex("not confirmed|not verified by a photo|panel description")
    let sources = try Self.sources()
    #expect(sources.count > 10, "the sources are read")
    for (name, text) in sources {
      #expect(!text.contains(old), "\(name) says the panel's layout is not confirmed")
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

  /// The window and the row fill are the two neutral greys the library lacks (146.2), held to the drawings' bytes, and
  /// the window is drawn in the first, not the library's violet-tinted `surfaceContent`.
  @Test func theWindowAndRowFillAreTheNeutralsTheLibraryLacks() {
    func bytes(_ c: Color) -> [Int] {
      let ns = NSColor(c).usingColorSpace(.sRGB)!
      return [ns.redComponent, ns.greenComponent, ns.blueComponent, ns.alphaComponent].map { Int(($0 * 255).rounded()) }
    }
    #expect(bytes(NotchedColour.window) == [0x1c, 0x1c, 0x1f, 255], "the window is the drawings' #1c1c1f")
    #expect(bytes(NotchedColour.rowFill) == [0x26, 0x26, 0x2a, 255], "the row fill is the drawings' #26262a")
    #expect(bytes(Look.window) == bytes(NotchedColour.window), "the window is drawn in the neutral grey")
    #expect(bytes(Look.window) != bytes(RiggingNotched.Dark.surfaceContent), "not the library's violet window")
    #expect(bytes(Look.rowFill) == bytes(NotchedColour.rowFill))
    #expect(NotchedRadius.pane == 16, "a pane rounds by the drawings' 16 pt")
  }
}
