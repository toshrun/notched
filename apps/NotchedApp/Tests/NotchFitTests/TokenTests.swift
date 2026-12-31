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

  /// Every Swift file under the sources of the app and its modules, as name and text.
  private static func sources() throws -> [(name: String, text: String)] {
    var found: [(String, String)] = []
    for app in ["apps/NotchedApp/Sources"] {
      let base = root.appendingPathComponent(app)
      let walker = try #require(FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil))
      for case let url as URL in walker where url.pathExtension == "swift" {
        found.append((url.path.replacingOccurrences(of: root.path + "/", with: ""), try String(contentsOf: url)))
      }
    }
    return found
  }

  /// Every library version vendored, with the SHA-256 of its `RiggingNotched.swift`. Append-only: a new version adds
  /// a line and no line changes, so the copy cannot change while `vendor/Rigging/VERSION` stays.
  private static let vendoredVersions: KeyValuePairs = [
    "68": "ddb42a007b758b8b8cff9b4c30808eab60c9c70a507a275ed01b915aac53c4d7"
  ]

  @Test func theVendoredFileIsTheLibrarysAndMatchesItsVersion() throws {
    let vendored = try Data(
      contentsOf: Self.root.appendingPathComponent("vendor/Rigging/Sources/Rigging/RiggingNotched.swift"))
    let library = try Data(contentsOf: Self.root.appendingPathComponent("docs/design/rigging/RiggingNotched.swift"))
    #expect(vendored == library, "vendor/Rigging's copy differs from docs/design/rigging/RiggingNotched.swift")
    let digest = SHA256.hash(data: vendored).map { String(format: "%02x", $0) }.joined()
    let version = try Self.read("vendor/Rigging/VERSION").trimmingCharacters(in: .whitespacesAndNewlines)
    // one pair, one literal: the file cannot change without the pin, and the pin's line shows the version beside it
    #expect(
      "\(version):\(digest)" == RiggingVendor.pin,
      "RiggingNotched.swift or VERSION changed: RiggingVendor.pin is the version and the file's SHA-256 as one pair")
    let libraryVersion = try Self.read("docs/design/rigging/VERSION").trimmingCharacters(in: .whitespacesAndNewlines)
    #expect(libraryVersion == version, "vendor/Rigging/VERSION differs from docs/design/rigging/VERSION")
    // the hash this version was vendored with, whatever the pin and the docs' copy now say
    #expect(Set(Self.vendoredVersions.map(\.key)).count == Self.vendoredVersions.count, "one line per version")
    let recorded = Self.vendoredVersions.first { $0.key == version }?.value
    #expect(
      recorded == digest,
      "version \(version) was vendored as \(recorded ?? "nothing"), not \(digest): a new copy is a new version, a new line"
    )
  }

  /// The token file the library replaced, its generator, and the Swift it wrote for each app stay gone: a value the
  /// library lacks lives in vendor/Rigging, named in docs/design/rules.md.
  @Test func theRetiredTokenFilesStayGone() {
    for path in [
      "docs/design/tokens.json", "scripts/gen-tokens.py", "apps/NotchedApp/Sources/NotchFit/Tokens.generated.swift",
      "apps/NotchedApp/Sources/NotchedMeasure/Tokens.generated.swift",
    ] {
      #expect(!FileManager.default.fileExists(atPath: Self.root.appendingPathComponent(path).path), "\(path) is back")
    }
  }

  /// Every line of the portable core, comments and strings included: it names the picture's colours in words.
  private static func coreLines() throws -> [(place: String, line: String)] {
    let base = root.appendingPathComponent("Sources/NotchFitCore")
    let walker = try #require(FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil))
    var found: [(String, String)] = []
    for case let url as URL in walker where url.pathExtension == "swift" {
      let name = url.path.replacingOccurrences(of: root.path + "/", with: "")
      for (i, line) in try String(contentsOf: url, encoding: .utf8).split(
        separator: "\n", omittingEmptySubsequences: false
      ).enumerated() {
        found.append(("\(name):\(i + 1)", String(line)))
      }
    }
    return found
  }

  /// The lines of both apps' sources that are code, each with its file and line number.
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

  /// A material: macOS blurs what lies behind it and tints it, so macOS, not the library, sets part of its colour.
  static let material =
    #"\b(ultraThin|thin|regular|thick|ultraThick)Material\b|\bMaterial\.|[(\s,:?]\.bar\b|NSVisualEffectView"#

  /// The one material docs/design/rules.md names, file and line: the toast's backdrop blur, standing for the library
  /// glass's blur, with the library's glass over it.
  static let namedMaterial = (
    file: "apps/NotchedApp/Sources/NotchFit/Parts.swift:",
    line: ".background(shape.fill(.ultraThinMaterial).overlay(shape.fill(Palette.glass)))"
  )

  /// A corner radius written as a number, as SwiftUI and Core Graphics take one.
  static let radiusLiteral = #"(cornerRadius|cornerWidth|cornerHeight):\s*[0-9]"#

  /// A type size written as a number, or a system text style, whose size is the system's.
  static let typeLiteral = #"\b(size|ofSize|fontSize):\s*[0-9]|fontSize\s*=\s*[0-9]|\.font\(\.(?!system\()"#

  @Test func noColourLiteralOutsideTheLibrary() throws {
    let literal = try Regex(Self.colourLiteral)
    let material = try Regex(Self.material)
    var named = 0
    for (place, line) in try Self.codeLines() {
      #expect(!line.contains(literal), "\(place) holds a colour literal or a system colour: \(line)")
      guard line.contains(material) else { continue }
      if place.hasPrefix(Self.namedMaterial.file),
        line.trimmingCharacters(in: .whitespaces) == Self.namedMaterial.line
      {
        named += 1
      } else {
        Issue.record("\(place) draws a material, whose colour macOS sets: \(line)")
      }
    }
    // the toast's backdrop blur, once, and named where the rules list what sits outside the library
    #expect(named == 1, "the toast's backdrop blur is drawn \(named) times, not once")
    #expect(
      try Self.read("docs/design/rules.md").contains("The toast's backdrop blur is macOS's `.ultraThinMaterial`"),
      "the toast's backdrop blur, the one material, is named in docs/design/rules.md")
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

  /// The scans find what they are for, and pass what the apps write.
  @Test func theScansFindALiteralAndPassALibraryValue() throws {
    let colour = try Regex(Self.colourLiteral)
    for bad in [
      "Text(a).foregroundStyle(.secondary)", "ctx.stroke(p, with: .color(.primary), lineWidth: 1)",
      "x ? Color.primary : Color.red", ".background(Color.black)", "layer.backgroundColor = NSColor.black.cgColor",
      ".fill(.white)", "CGColor(gray: 0.5, alpha: 1)", "Color(.sRGB, red: 1, green: 0, blue: 0)",
      "Divider().overlay(Palette.hairline)", "Divider()",
    ] { #expect(bad.contains(colour), "\(bad)") }
    for good in [
      "Text(a).foregroundStyle(Palette.secondary)", "static let secondary = D.textSecondary",
      ".font(.system(size: Size.secondary))", "Color.clear.preference(key: K.self, value: [])",
      "view.layer?.backgroundColor = space.grey(0.35)", "NSColorSpace(cgColorSpace: space.screen)", "CardRule()",
    ] { #expect(!good.contains(colour), "\(good)") }
    let material = try Regex(Self.material)
    for bad in [
      ".background(.ultraThinMaterial)", "shape.fill(.thinMaterial)", ".background(.regularMaterial, in: shape)",
      "x ? .thickMaterial : .clear", ".fill(.ultraThickMaterial)", ".background(.bar)", "let m: Material = .bar",
      "Material.regular", "let v = NSVisualEffectView()",
    ] { #expect(bad.contains(material), "\(bad)") }
    for good in [
      ".fill(Palette.glass)", "var bar = Path()", "bar.addLine(to: b)", "let toolbar = 1", "e.point.task.bar",
    ] { #expect(!good.contains(material), "\(good)") }
    let radius = try Regex(Self.radiusLiteral)
    for bad in [
      "RoundedRectangle(cornerRadius: 10, style: .continuous)",
      "CGPath(roundedRect: r, cornerWidth: 2, cornerHeight: 2, transform: nil)",
      "CGPath(roundedRect: r, cornerWidth: 2,",
      "  cornerHeight: 2, transform: nil)",
    ] { #expect(bad.contains(radius), "\(bad)") }
    for good in [
      "RoundedRectangle(cornerRadius: RiggingNotched.Radius.chip)",
      "CGPath(roundedRect: bar, cornerWidth: bar.width / 2, cornerHeight: bar.width / 2, transform: nil)",
    ] { #expect(!good.contains(radius), "\(good)") }
    let type = try Regex(Self.typeLiteral)
    for bad in [
      "Text(a).font(.caption)", "Text(a).font(.headline)", ".font(.system(size: 12, weight: .bold))",
      "NSFont.systemFont(ofSize: 22, weight: .medium)", "textLayer.fontSize = 22",
    ] { #expect(bad.contains(type), "\(bad)") }
    for good in [
      ".font(.system(size: Size.body, weight: .semibold))", ".font(Look.caption)",
      "NSFont.systemFont(ofSize: Size.stageText, weight: .medium)", "let size = CGSize(width: 2, height: 3)",
    ] { #expect(!good.contains(type), "\(good)") }
  }

  /// Amber, a shadow, and a lit edge (R1, R7). The library's warm yellow is amber: `stateYou` and its family, plain or
  /// with the HUD's prefix.
  static let bannedLook =
    #"(?i)\bamber\b|\bgold\b|\borange\b|stateYou|youFill|tintYou|badgeHostYou|\.shadow\(|shadow(Radius|Opacity|Offset)|edgeHi|hudEdgeHi"#

  /// The scan finds every name the vendored library gives its warm yellow, and passes the colours the apps use.
  @Test func theAmberScanFindsTheLibrarysWarmYellow() throws {
    let banned = try Regex(Self.bannedLook)
    let library = try Self.read("vendor/Rigging/Sources/Rigging/RiggingNotched.swift")
    let names = Set(
      library.matches(of: #/static let (\w+) =/#).map { String($0.output.1) }.filter {
        $0.lowercased().contains("you")
      })
    #expect(names.count == 11, "the warm yellow's names: \(names.sorted())")
    for name in names {
      #expect("static let x = D.\(name)".contains(banned), "\(name)")
    }
    for good in ["static let accent = D.hudBtnAccent", ".fill(Palette.passed)", "Text(\"Your fit\")"] {
      #expect(!good.contains(banned), "\(good)")
    }
  }

  @Test func noAmberNoShadowNoLitEdge() throws {
    let banned = try Regex(Self.bannedLook)
    for (place, line) in try Self.codeLines() {
      #expect(!line.contains(banned), "\(place): \(line)")
    }
    // the portable core draws no view, and says its colours in words: HUD strings and comments
    let core = try Self.coreLines()
    #expect(core.count > 1000, "Sources/NotchFitCore is read: \(core.count) lines")
    let word = try Regex(#"(?i)\bamber\b|\bgold\b|\borange\b"#)
    for (place, line) in core {
      #expect(!line.contains(word), "\(place): \(line)")
    }
  }

  @Test func everyTypeSizeIsALibrarySizeOrNamedInTheRules() throws {
    let library = try Self.read("vendor/Rigging/Sources/Rigging/RiggingNotched.swift")
    // each mirrored size against its own library style, read from the vendored line that declares it
    for (name, size) in [
      ("caption", Size.caption), ("secondary", Size.secondary), ("body", Size.body), ("heading", Size.heading),
      ("title", Size.title),
    ] {
      let style = try Regex(#"static let \#(name) = Font\.system\(size: ([0-9.]+),"#)
      let declared = library.firstMatch(of: style).flatMap { Double($0.output[1].substring ?? "") }
      #expect(declared != nil, "RiggingNotched.Typography.\(name) is declared with a size in the vendored file")
      #expect(size == declared, "Size.\(name) \(size) is not RiggingNotched.Typography.\(name)'s size")
    }
    let rules = try Self.read("docs/design/rules.md")
    for name in [
      "`Size.glyph`", "`Size.stageText`", "`Size.stageHint`", "`space.grey`", "`NotchedColour.fitLine`",
      "`NotchedColour.lineKeycapOnAccent`", "`NotchCard.referenceNotchRadius` (8.5)", "`NotchedSpace.keycapGap` (3)",
      "`Size.value` (32)", "`NotchCard.padding` is the library's `Space.gapPane` (20)", "`NotchedColour.fitLineTint`",
    ] {
      #expect(rules.contains(name), "\(name), which the library lacks, is named in docs/design/rules.md")
    }
    #expect(rules.contains("`FitColour.apron`"), "the apron's full black is named in docs/design/rules.md R1")
    #expect(Size.glyph == 7 && Size.stageText == 22 && Size.stageHint == 17 && Size.value == 32)
    #expect(NotchCard.referenceNotchRadius == 8.5, "the reference notch radius is the value docs/design/rules.md names")
    #expect(NotchedSpace.keycapGap == 3, "the gap between one label's keycaps is the value docs/design/rules.md names")
  }

  @Test func aCardAtTheNotchRoundsFromTheNotchAndItsPadding() {
    #expect(NotchCard.radius(notch: 8.5, padding: 16) == 24.5)
    #expect(NotchCard.radius(notch: 10, padding: 12) == 22)
    #expect(NotchCard.padding == Double(RiggingNotched.Space.gapPane), "the cards' padding is the library's")
    #expect(NotchCard.padding == 20, "the cards' padding is the drawings' 20 pt")
    #expect(NotchCard.radius() == NotchCard.referenceNotchRadius + Double(RiggingNotched.Space.gapPane))
  }

  /// The portable picture's bytes (NotchFitCore cannot import SwiftUI) are the library's colours, and its slack and its
  /// fit line the grey and the yellow the library lacks, named in docs/design/rules.md.
  @Test func thePicturesColoursAreTheLibrarys() throws {
    func bytes(_ c: Color) -> [UInt8] {
      let ns = NSColor(c).usingColorSpace(.sRGB)!
      return [ns.redComponent, ns.greenComponent, ns.blueComponent].map { UInt8(($0 * 255).rounded()) } + [255]
    }
    #expect(FitColour.slack == bytes(NotchedColour.slack), "the slack is the fit's grey the library lacks")
    #expect(bytes(Palette.slack) == bytes(NotchedColour.slack), "a preview's housing is the same slack grey")
    #expect(FitColour.apron == bytes(RiggingNotched.Dark.stageNotch), "the apron is the stage's black")
    #expect(FitColour.dot == bytes(NotchedColour.fitLine), "the dots are the fit line's yellow")
    #expect(FitColour.mark == bytes(NotchedColour.fitLine), "the screen corner lines are the same yellow")
    #expect(bytes(Palette.fitLine) == bytes(NotchedColour.fitLine), "the marks, the crop and the previews too")
    // the colours the library lacks, held to the values docs/design/rules.md names
    #expect(bytes(NotchedColour.fitLine) == [0xff, 0xe5, 0x00, 255])
    #expect(try Self.read("docs/design/rules.md").contains("`NotchedColour.fitLine` (`#ffe500`)"))
    #expect(bytes(NotchedColour.slack) == [0x55, 0x55, 0x5c, 255])
    // the parts' colours the screens page names, each the library's: the lower corners cyan, the shoulders pink
    #expect(bytes(Palette.lowerCorners) == bytes(RiggingNotched.Dark.hudStateRunning))
    #expect(bytes(Palette.lowerCorners) == [0x78, 0xdc, 0xe8, 255], "the lower corners are the page's #78dce8")
    #expect(bytes(Palette.shoulders) == bytes(RiggingNotched.Dark.hudStateDecision))
    #expect(bytes(Palette.shoulders) == [0xe9, 0x8b, 0xda, 255], "the shoulders are the page's #e98bda")
    let rules = try Self.read("docs/design/rules.md")
    #expect(rules.contains("`hudStateRunning` (`Palette.lowerCorners`, `#78dce8`)"), "R7 names the lower corners'")
    #expect(rules.contains("`hudStateDecision` (`Palette.shoulders`, `#e98bda`)"), "R7 names the shoulders'")
    #expect(try Self.read("docs/design/rules.md").contains("`NotchedColour.slack` (`#55555c`)"))
  }

  /// The declaration of `type` in NotchFit's `file`, from its `struct` line to the next at the margin.
  private static func declaration(of type: String, in file: String) throws -> String {
    let text = try read("apps/NotchedApp/Sources/NotchFit/\(file)")
    let start = try #require(text.range(of: "struct \(type): "), "no struct \(type) in \(file)")
    let rest = text[start.lowerBound...]
    return String(rest[..<(rest.range(of: "\n}\n")?.upperBound ?? rest.endIndex)])
  }

  /// R6: the step row marks each step by a tick in the passed colour, its number and its words' weight and colour,
  /// never a dot, a fill or the accent.
  @Test func theStepRowMarksAStepByItsTickNumberAndWordsAlone() throws {
    let rules = try Self.read("docs/design/rules.md")
    #expect(rules.contains("No dot, no fill and no accent marks a step."), "R6 says how a step is marked")
    let row = try Self.declaration(of: "FitStepRow", in: "Parts.swift")
    #expect(row.contains("Icon(.tick, colour: Palette.passed)"), "a step done is a tick in the passed colour")
    for drawn in ["Palette.accent", "Circle()", ".fill(", "Palette.selected"] {
      #expect(!row.contains(drawn), "the step row draws \(drawn)")
    }
    #expect(PartText.stepTitle(current: true).colour(Ink()) == Palette.paper)
    #expect(PartText.stepTitle(current: true).weight == .semibold)
    #expect(PartText.stepTitle(current: false).colour(Ink()) == Palette.secondary)
    #expect(PartText.stepTitle(current: false).weight == .regular)
  }

  /// R7: each part's colour is the one the screens page tables, the value is the text colour, and a hand fit's chip is
  /// the fit line on its tint.
  @Test func eachPartHasThePagesColourAndTheValueIsTheTextColour() throws {
    func bytes(_ c: Color) -> [UInt8] {
      let ns = NSColor(c).usingColorSpace(.sRGB)!
      return [ns.redComponent, ns.greenComponent, ns.blueComponent, ns.alphaComponent].map {
        UInt8(($0 * 255).rounded())
      }
    }
    let colours: [PartColour: Color] = [
      .notch: NotchedColour.fitLine, .lowerCorners: RiggingNotched.Dark.hudStateRunning,
      .shoulders: RiggingNotched.Dark.hudStateDecision, .screenCorners: RiggingNotched.Dark.hudBtnAccent,
    ]
    for part in PartColour.allCases {
      #expect(bytes(part.colour) == bytes(try #require(colours[part])), "\(part)")
      #expect(PartText.partLabel(part).colour(Ink()) == part.colour, "\(part)'s label is in its colour")
    }
    #expect(PartText.value.colour(Ink()) == Palette.paper, "the value is the text colour, not the fit line")
    #expect(bytes(NotchedColour.fitLineTint) == [0xff, 0xe5, 0x00, 38], "the hand fit's tint is the fit line at 15%")
    #expect(ChipTint.handFit.fill == Palette.handFitTint && ChipTint.handFit.ink(Ink()) == Palette.fitLine)
    let rules = try Self.read("docs/design/rules.md")
    for line in [
      "The value a step sets is drawn in the text colour (`hudText`), not the fit line",
      "the screen corners the accent; done `hudStatePassed`; failed `stateFailed`",
      "A hand fit's chip is the fit line on `NotchedColour.fitLineTint`.",
    ] {
      #expect(rules.contains(line), "R7 lacks: \(line)")
    }
  }

  /// R11: More and Details are the one `Disclosure`, closed at first, opened and closed by Tab.
  @Test func moreAndDetailsAreTheOneDisclosureThatTabOpens() throws {
    let rules = try Self.read("docs/design/rules.md")
    #expect(rules.contains("In NotchFit it is one part, `Disclosure`"), "R11 names the part")
    #expect(rules.contains("Tab opens and closes it, and each new card opens with it closed."))
    let cards = try Self.read("apps/NotchedApp/Sources/NotchFit/StepCards.swift")
    #expect(cards.contains(#"Disclosure(title: "More""#) && cards.contains(#"Disclosure(title: "Details""#))
    #expect(FitWindowController.tabKeyCode == 48, "Tab's key code")
    let disclosure = try Self.declaration(of: "Disclosure", in: "Parts.swift")
    #expect(disclosure.contains("isOpen ? .chevronOpen : .chevron") && disclosure.contains(".partText(.disclosure)"))
    #expect(PartText.disclosure.colour(Ink()) == Palette.secondary, "the word is the secondary text")
  }
}
