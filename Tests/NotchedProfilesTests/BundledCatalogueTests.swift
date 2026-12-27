import Foundation
import NotchedCore
import NotchedProfiles
import Testing

/// The tracked folder the module's resources are copied from.
private let catalogueFolder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().appendingPathComponent("Sources/NotchedProfiles/Catalogue")

private typealias Cited<Value: Equatable> = (value: Value, sources: [String])

/// One catalogue row as pinned here: what the file must hold, so a change to a value, a source, or the set of
/// identifiers is a change to this table too.
private struct Pinned {
  let identifier: String
  let identifierSource: String
  let panel: Cited<[Int]>?
  let kind: Cited<CutoutKind>?
}

private let air = "apple-support-102869"
private let pro = "apple-support-108052"

/// The 40 identifiers, in file order, with the values their cited sources state; the rows are pinned to the file.
private let pinnedRows: [Pinned] = [
  Pinned(
    identifier: "MacBookAir10,1", identifierSource: air, panel: ([2560, 1600], ["apple-support-111883"]),
    kind: (.noCutout, ["notchdude-which-macbooks"])),
  Pinned(
    identifier: "Mac14,2", identifierSource: air, panel: ([2560, 1664], ["apple-support-111867"]),
    kind: (.notch, ["notchdude-air-13-m2-later"])),
  Pinned(
    identifier: "Mac15,12", identifierSource: air, panel: ([2560, 1664], ["apple-support-118551"]),
    kind: (.notch, ["notchdude-air-13-m2-later"])),
  Pinned(
    identifier: "Mac16,12", identifierSource: air, panel: ([2560, 1664], ["apple-support-122209"]),
    kind: (.notch, ["notchdude-air-13-m2-later"])),
  Pinned(
    identifier: "Mac17,3", identifierSource: air, panel: ([2560, 1664], ["apple-support-126320"]),
    kind: (.notch, ["notchdude-air-13-m2-later"])),
  Pinned(
    identifier: "Mac14,15", identifierSource: air, panel: ([2880, 1864], ["apple-support-111346"]),
    kind: (.notch, ["notchdude-air-15-later"])),
  Pinned(
    identifier: "Mac15,13", identifierSource: air, panel: ([2880, 1864], ["apple-support-118552"]),
    kind: (.notch, ["notchdude-air-15-later"])),
  Pinned(
    identifier: "Mac16,13", identifierSource: air, panel: ([2880, 1864], ["apple-support-122210"]),
    kind: (.notch, ["notchdude-air-15-later"])),
  Pinned(
    identifier: "Mac17,4", identifierSource: air, panel: ([2880, 1864], ["apple-support-126321"]),
    kind: (.notch, ["notchdude-air-15-later"])),
  Pinned(
    identifier: "MacBookPro18,3", identifierSource: pro, panel: ([3024, 1964], ["apple-support-111902"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "MacBookPro18,4", identifierSource: pro, panel: ([3024, 1964], ["apple-support-111902"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "MacBookPro18,1", identifierSource: pro, panel: ([3456, 2234], ["apple-support-111901"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "MacBookPro18,2", identifierSource: pro, panel: ([3456, 2234], ["apple-support-111901"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac14,5", identifierSource: pro, panel: ([3024, 1964], ["apple-support-111340"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac14,9", identifierSource: pro, panel: ([3024, 1964], ["apple-support-111340"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac14,6", identifierSource: pro, panel: ([3456, 2234], ["apple-support-111838"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac14,10", identifierSource: pro, panel: ([3456, 2234], ["apple-support-111838"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac15,3", identifierSource: pro, panel: ([3024, 1964], ["apple-support-117735"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac15,6", identifierSource: pro, panel: ([3024, 1964], ["apple-support-117736"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac15,8", identifierSource: pro, panel: ([3024, 1964], ["apple-support-117736"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac15,10", identifierSource: pro, panel: ([3024, 1964], ["apple-support-117736"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac15,7", identifierSource: pro, panel: ([3456, 2234], ["apple-support-117737"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac15,9", identifierSource: pro, panel: ([3456, 2234], ["apple-support-117737"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac15,11", identifierSource: pro, panel: ([3456, 2234], ["apple-support-117737"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac16,1", identifierSource: pro, panel: ([3024, 1964], ["apple-support-121552"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac16,6", identifierSource: pro, panel: ([3024, 1964], ["apple-support-121553"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac16,8", identifierSource: pro, panel: ([3024, 1964], ["apple-support-121553"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac16,7", identifierSource: pro, panel: ([3456, 2234], ["apple-support-121554"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac16,5", identifierSource: pro, panel: ([3456, 2234], ["apple-support-121554"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac17,2", identifierSource: pro,
    panel: ([3024, 1964], ["apple-support-125405", "macrumors-miniled-oled", "macworld-touchscreen-guide"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac17,7", identifierSource: pro,
    panel: ([3024, 1964], ["apple-support-126318", "macrumors-miniled-oled", "macworld-touchscreen-guide"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac17,9", identifierSource: pro,
    panel: ([3024, 1964], ["apple-support-126318", "macrumors-miniled-oled", "macworld-touchscreen-guide"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac17,6", identifierSource: pro,
    panel: ([3456, 2234], ["apple-support-126319", "macrumors-miniled-oled", "macworld-touchscreen-guide"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(
    identifier: "Mac17,8", identifierSource: pro,
    panel: ([3456, 2234], ["apple-support-126319", "macrumors-miniled-oled", "macworld-touchscreen-guide"]),
    kind: (.notch, ["notchdude-pro-14-16-later"])),
  Pinned(identifier: "Mac18,1", identifierSource: pro, panel: ([3024, 1964], ["apple-support-148300"]), kind: nil),
  Pinned(
    identifier: "Mac17,11", identifierSource: pro,
    panel: ([3024, 1986], ["apple-support-148301", "macrumors-miniled-oled", "macworld-touchscreen-guide"]),
    kind: (.hole, ["sixcolors-review"])),
  Pinned(
    identifier: "Mac17,13", identifierSource: pro,
    panel: ([3024, 1986], ["apple-support-148301", "macrumors-miniled-oled", "macworld-touchscreen-guide"]),
    kind: (.hole, ["sixcolors-review"])),
  Pinned(
    identifier: "Mac17,10", identifierSource: pro,
    panel: ([3472, 2266], ["apple-support-148302", "macworld-16-review"]), kind: (.hole, ["sixcolors-review"])),
  Pinned(
    identifier: "Mac17,12", identifierSource: pro,
    panel: ([3472, 2266], ["apple-support-148302", "macworld-16-review"]), kind: (.hole, ["sixcolors-review"])),
  Pinned(
    identifier: "Mac17,5", identifierSource: "ifixit-neo", panel: ([2408, 1506], ["apple-support-126322"]), kind: nil),
]

/// The sources as pinned: id, title, `dated` as the page prints it (nil where the page prints no date), and the day
/// read. The Apple technical-specifications pages first cited are pinned with the day they were first read, 2026-11-28;
/// the 2021 to 2024 MacBook Pro pages and the M5 pages were read on 2026-12-05; every other source on 2026-11-29,
/// except the five NotchDude entries, one page read again on 2026-12-27.
private let pinnedSources: [(id: String, title: String, dated: String?, read: String)] = [
  ("apple-support-102869", "Identify your MacBook Air model (102869)", "September 14, 2026", "2026-11-29"),
  ("apple-support-108052", "Identify your MacBook Pro model (108052)", "November 05, 2026", "2026-11-29"),
  ("apple-support-111340", "MacBook Pro (14-inch, 2023) technical specifications (111340)", nil, "2026-12-05"),
  ("apple-support-111346", "MacBook Air (15-inch, M2, 2023) technical specifications (111346)", nil, "2026-11-28"),
  ("apple-support-111838", "MacBook Pro (16-inch, 2023) technical specifications (111838)", nil, "2026-12-05"),
  ("apple-support-111867", "MacBook Air (M2, 2022) technical specifications (111867)", nil, "2026-11-28"),
  ("apple-support-111883", "MacBook Air (M1, 2020) technical specifications (111883)", nil, "2026-11-28"),
  ("apple-support-111901", "MacBook Pro (16-inch, 2021) technical specifications (111901)", nil, "2026-12-05"),
  ("apple-support-111902", "MacBook Pro (14-inch, 2021) technical specifications (111902)", nil, "2026-12-05"),
  ("apple-support-117735", "MacBook Pro (14-inch, M3, Nov 2023) technical specifications (117735)", nil, "2026-12-05"),
  (
    "apple-support-117736", "MacBook Pro (14-inch, M3 Pro or M3 Max, Nov 2023) technical specifications (117736)", nil,
    "2026-12-05"
  ),
  ("apple-support-117737", "MacBook Pro (16-inch, Nov 2023) technical specifications (117737)", nil, "2026-12-05"),
  ("apple-support-118551", "MacBook Air (13-inch, M3, 2024) technical specifications (118551)", nil, "2026-11-28"),
  ("apple-support-118552", "MacBook Air (15-inch, M3, 2024) technical specifications (118552)", nil, "2026-11-28"),
  ("apple-support-121552", "MacBook Pro (14-inch, M4, 2024) technical specifications (121552)", nil, "2026-11-28"),
  (
    "apple-support-121553", "MacBook Pro (14-inch, M4 Pro or M4 Max, 2024) technical specifications (121553)", nil,
    "2026-12-05"
  ),
  ("apple-support-121554", "MacBook Pro (16-inch, 2024) technical specifications (121554)", nil, "2026-12-05"),
  ("apple-support-122209", "MacBook Air (13-inch, M4, 2025) technical specifications (122209)", nil, "2026-11-28"),
  ("apple-support-122210", "MacBook Air (15-inch, M4, 2025) technical specifications (122210)", nil, "2026-11-28"),
  ("apple-support-125405", "MacBook Pro (14-inch, M5) technical specifications (125405)", nil, "2026-12-05"),
  (
    "apple-support-126318", "MacBook Pro (14-inch, M5 Pro or M5 Max) technical specifications (126318)", nil,
    "2026-12-05"
  ),
  (
    "apple-support-126319", "MacBook Pro (16-inch, M5 Pro or M5 Max) technical specifications (126319)", nil,
    "2026-12-05"
  ),
  ("apple-support-126320", "MacBook Air (13-inch, M5) technical specifications (126320)", nil, "2026-11-28"),
  ("apple-support-126321", "MacBook Air (15-inch, M5) technical specifications (126321)", nil, "2026-11-28"),
  ("apple-support-126322", "MacBook Neo technical specifications (126322)", nil, "2026-11-28"),
  ("apple-support-148300", "MacBook Pro (14-inch, M6) technical specifications (148300)", nil, "2026-11-28"),
  (
    "apple-support-148301", "MacBook Pro (14-inch PROLED XDR, M5 Pro or M5 Max) technical specifications (148301)", nil,
    "2026-12-05"
  ),
  (
    "apple-support-148302", "MacBook Pro (16-inch PROLED XDR, M5 Pro or M5 Max) technical specifications (148302)", nil,
    "2026-12-05"
  ),
  ("ifixit-neo", "MacBook Neo device page", nil, "2026-11-29"),
  ("macrumors-miniled-oled", "Mini-LED vs OLED guide", "Thursday October 29, 2026 8:58 AM PDT", "2026-11-29"),
  (
    "macworld-16-review", "16-inch MacBook Pro with PROLED XDR Display review: Simply irresistible", "Nov 9, 2026",
    "2026-11-29"
  ),
  ("macworld-touchscreen-guide", "Touchscreen MacBook Pro guide", "Updated Nov 10, 2026", "2026-11-29"),
  (
    "notchdude-air-13-m2-later", "Which MacBooks have a notch, and do notch apps work on external monitors?",
    "2 October 2026", "2026-12-27"
  ),
  (
    "notchdude-air-15-later", "Which MacBooks have a notch, and do notch apps work on external monitors?",
    "2 October 2026", "2026-12-27"
  ),
  (
    "notchdude-pro-14-16-later", "Which MacBooks have a notch, and do notch apps work on external monitors?",
    "2 October 2026", "2026-12-27"
  ),
  (
    "notchdude-which-macbooks", "Which MacBooks have a notch, and do notch apps work on external monitors?",
    "2 October 2026", "2026-12-27"
  ),
  ("sixcolors-review", "Six Colors review", "November 5, 2026 6:00 AM PT", "2026-11-29"),
]

/// What a model needs a cut-out source to name: the family as the source writes it, and the release year (nil where
/// the source names no year).
private typealias Generation = (family: String, year: Int?)

/// The generation of each catalogued model, by name prefix; the year is the year the model was released.
private let pinnedGenerations: [(prefix: String, generation: Generation)] = [
  // generations no model has, so a bad case can reach a year outside a source's range
  ("MacBook Pro 14-inch (2020, unreleased)", ("MacBook Pro 14-inch", 2020)),
  ("MacBook Air (M1, 2020)", ("M1 MacBook Air (2020)", 2020)),
  ("MacBook Air 13-inch M2", ("MacBook Air 13-inch", 2022)), ("MacBook Air 13-inch M3", ("MacBook Air 13-inch", 2024)),
  ("MacBook Air 13-inch M4", ("MacBook Air 13-inch", 2025)), ("MacBook Air 13-inch M5", ("MacBook Air 13-inch", 2026)),
  ("MacBook Air 15-inch M2", ("MacBook Air 15-inch", 2023)), ("MacBook Air 15-inch M3", ("MacBook Air 15-inch", 2024)),
  ("MacBook Air 15-inch M4", ("MacBook Air 15-inch", 2025)), ("MacBook Air 15-inch M5", ("MacBook Air 15-inch", 2026)),
  ("MacBook Pro 14-inch M1", ("MacBook Pro 14-inch", 2021)), ("MacBook Pro 16-inch M1", ("MacBook Pro 16-inch", 2021)),
  ("MacBook Pro 14-inch M2", ("MacBook Pro 14-inch", 2023)), ("MacBook Pro 16-inch M2", ("MacBook Pro 16-inch", 2023)),
  ("MacBook Pro 14-inch M3", ("MacBook Pro 14-inch", 2023)), ("MacBook Pro 16-inch M3", ("MacBook Pro 16-inch", 2023)),
  ("MacBook Pro 14-inch M4", ("MacBook Pro 14-inch", 2024)), ("MacBook Pro 16-inch M4", ("MacBook Pro 16-inch", 2024)),
  ("MacBook Pro 14-inch M5 (", ("MacBook Pro 14-inch", 2025)),
  ("MacBook Pro 14-inch M5 Pro", ("MacBook Pro 14-inch", 2026)),
  ("MacBook Pro 16-inch M5", ("MacBook Pro 16-inch", 2026)),
]

private func generation(ofModelNamed name: String) -> Generation? {
  if name.contains("PROLED") { return ("PROLED MacBook Pro", nil) }
  return pinnedGenerations.first { name.hasPrefix($0.prefix) }?.generation
}

/// What a cut-out source states, as pinned: the kind, and the years it covers (nil where it names none; a nil
/// `through` is an open range, "and later" or "onward").
private let pinnedCutoutCoverage: [String: (kind: CutoutKind, from: Int?, through: Int?)] = [
  "notchdude-air-13-m2-later": (.notch, 2022, nil), "notchdude-air-15-later": (.notch, 2023, nil),
  "notchdude-pro-14-16-later": (.notch, 2021, nil),
  "notchdude-which-macbooks": (.noCutout, 2020, 2020), "sixcolors-review": (.hole, nil, nil),
  // synthetic: no catalogue source has a closed range of two years, so the end-year check is reached only through it
  "synthetic-closed-range": (.notch, 2022, 2024),
]

/// The kind a `supports` text states.
private func statedKind(_ supports: String) -> CutoutKind? {
  if supports.contains("no notch") { return .noCutout }
  if supports.contains("small hole") { return .hole }
  if supports.contains("notch") { return .notch }
  return nil
}

/// Whether the source's `supports` names the model's generation and year, and the model's kind is the kind the source
/// states.
private func cutoutSource(_ supports: String, pinnedFor id: String, covers model: ModelCatalogue.Model) -> Bool {
  guard let cited = model.expectedCutout, let pin = pinnedCutoutCoverage[id],
    let generation = generation(ofModelNamed: model.name), supports.contains(generation.family),
    pin.kind == cited.kind, statedKind(supports) == cited.kind
  else { return false }
  guard let from = pin.from else { return true }
  guard let year = generation.year, year >= from, supports.contains(String(from)) else { return false }
  if let through = pin.through { return year <= through && supports.contains(String(through)) }
  return supports.contains("and later") || supports.contains("onward")
}

/// The cut-out citations whose source does not name the model's generation, year, and kind, as `identifier: source`.
private func uncoveredCutoutCitations(_ catalogue: ModelCatalogue) -> [String] {
  catalogue.models.flatMap { model -> [String] in
    guard let cited = model.expectedCutout else { return [] }
    return cited.sources.filter { id in
      guard let supports = catalogue.source(id)?.supports else { return true }
      return !cutoutSource(supports, pinnedFor: id, covers: model)
    }.map { "\(model.modelIdentifier): \($0)" }
  }
}

/// The address of each source that is not an Apple technical-specifications page, and the quote it carries (nil where
/// no single run of the page's text carries the cited values).
private let pinnedAddresses: [String: (url: String, quote: String?)] = [
  "apple-support-102869": ("https://support.apple.com/en-us/102869", nil),
  "apple-support-108052": ("https://support.apple.com/en-us/108052", nil),
  "ifixit-neo": ("https://www.ifixit.com/Device/MacBook_Neo", "A3404 EMC 8984 2026 Mac17,5 A18 Pro"),
  "macrumors-miniled-oled": ("https://www.macrumors.com/guide/macbook-pro-mini-led-vs-oled/", nil),
  "macworld-16-review": (
    "https://www.macworld.com/article/3279129/touchscreen-macbook-pro-proled-display-review.html",
    "16.3-inch tandem OLED; 3472-by-2266 native resolution at 254 pixels per inch"
  ),
  "macworld-touchscreen-guide": (
    "https://www.macworld.com/article/2931833/touchscreen-macbook-pro-guide-design-processor-specs-release.html", nil
  ),
  // table rows: their cells are not one run of the page's text
  "notchdude-air-13-m2-later": ("https://www.notchdude.com/blog/which-macbooks-have-a-notch.html", nil),
  "notchdude-air-15-later": ("https://www.notchdude.com/blog/which-macbooks-have-a-notch.html", nil),
  "notchdude-pro-14-16-later": (
    "https://www.notchdude.com/blog/which-macbooks-have-a-notch.html",
    "No. The 13-inch MacBook Pro, including the M1 and M2 versions, has no notch. "
      + "The 14-inch and 16-inch MacBook Pro models from 2021 onward do."
  ),
  "notchdude-which-macbooks": (
    "https://www.notchdude.com/blog/which-macbooks-have-a-notch.html",
    "The M1 MacBook Air (2020) has a flat top bezel."
  ),
  "sixcolors-review": (
    "https://sixcolors.com/post/2026/11/macbook-pro-with-proled-review-you-could-even-say-it-glows/",
    "is now a small circular cut-out from the display."
  ),
]

@Suite struct BundledCatalogueTests {
  private func trackedBytes() throws -> [UInt8] {
    [UInt8](try Data(contentsOf: catalogueFolder.appendingPathComponent("models.json")))
  }

  /// The bundled catalogue is valid, in canonical form, and holds exactly the pinned identifiers with the pinned
  /// panels, kinds, and sources.
  @Test func bundledCatalogueIsTheVerifiedMatrix() throws {
    let report = validateModelCatalogue(bytes: try trackedBytes())
    #expect(report.ok, "\(report.problems)")
    let catalogue = try #require(report.catalogue)
    #expect(catalogue.models.map(\.modelIdentifier) == pinnedRows.map(\.identifier))
    for (model, pinned) in zip(catalogue.models, pinnedRows) {
      #expect(model.identifierSources == [pinned.identifierSource], "\(pinned.identifier) identifier sources")
      #expect(model.panel.map { [$0.width, $0.height] } == pinned.panel?.value, "\(pinned.identifier) panel")
      #expect(model.panel?.sources == pinned.panel?.sources, "\(pinned.identifier) panel sources")
      // a quoted source carries the words of the value it is cited for
      if let panel = model.panel {
        for id in panel.sources {
          if let quote = catalogue.source(id)?.quote {
            #expect(
              quote.contains("\(panel.width)-by-\(panel.height) native resolution"),
              "\(pinned.identifier): the quote of \(id) does not state \(panel.width) x \(panel.height)")
          }
        }
      }
      #expect(model.expectedCutout?.kind == pinned.kind?.value, "\(pinned.identifier) kind")
      #expect(model.expectedCutout?.sources == pinned.kind?.sources, "\(pinned.identifier) kind sources")
    }
  }

  /// Every source is one of the pinned ones, with its title, dates, and an `https` address; an Apple
  /// technical-specifications page has its address derived from the id and the words it is cited for, and each other
  /// source has the address and quote pinned in `pinnedAddresses`.
  @Test func everySourceIsPinnedWithItsDates() throws {
    let catalogue = try #require(validateModelCatalogue(bytes: try trackedBytes()).catalogue)
    #expect(catalogue.sources.map(\.id) == pinnedSources.map(\.id))
    for (source, pinned) in zip(catalogue.sources, pinnedSources) {
      #expect(source.title == pinned.title, "\(source.id) title")
      #expect(source.dated == pinned.dated, "\(source.id) dated")
      #expect(source.read == pinned.read, "\(source.id) read")
      #expect(source.url.hasPrefix("https://"), "\(source.id) url")
      if let address = pinnedAddresses[source.id] {
        #expect(source.url == address.url, "\(source.id) url")
        #expect(source.quote == address.quote, "\(source.id) quote")
      } else {
        #expect(source.url == "https://support.apple.com/en-us/\(source.id.dropFirst("apple-support-".count))")
        #expect(source.quote?.contains("native resolution") == true, "\(source.id) quote")
      }
    }
  }

  /// A value stays only with a source: no model cites a source that was removed, and every panel and cut-out source
  /// is defined.
  @Test func noValueCitesARemovedSource() throws {
    let catalogue = try #require(validateModelCatalogue(bytes: try trackedBytes()).catalogue)
    let removed: Set = ["apple-proled-specs", "appleinsider-review", "heise-review", "toms-hardware-review"]
    for model in catalogue.models {
      let cited = Set(model.identifierSources + (model.panel?.sources ?? []) + (model.expectedCutout?.sources ?? []))
      #expect(cited.isDisjoint(with: removed), "\(model.modelIdentifier) cites a removed source")
    }
    #expect(catalogue.sources.allSatisfy { !removed.contains($0.id) })
  }

  /// A cut-out is cited only to a source whose `supports` names the model's generation: no citation is uncovered, and
  /// a source cited for a generation it does not name is reported.
  @Test func everyCutoutCitationNamesTheGenerationItCovers() throws {
    let catalogue = try #require(validateModelCatalogue(bytes: try trackedBytes()).catalogue)
    #expect(uncoveredCutoutCitations(catalogue).isEmpty, "\(uncoveredCutoutCitations(catalogue))")
    #expect(catalogue.models.filter { $0.expectedCutout != nil }.count == 38)
    // each source cited for a model it does not cover: another size, another generation, a year before the source's
    // range or after its end, another kind, no pinned generation
    func model(_ name: String, _ kind: CutoutKind, _ id: String) -> ModelCatalogue.Model {
      ModelCatalogue.Model(
        modelIdentifier: name, name: name, identifierSources: [], expectedCutout: .init(kind: kind, sources: [id]))
    }
    let air13 = "notchdude-air-13-m2-later"
    let air15 = "notchdude-air-15-later"
    let m1Air = "notchdude-which-macbooks"
    let pro = "notchdude-pro-14-16-later"
    let bad = ModelCatalogue(
      sources: catalogue.sources,
      models: [
        model("MacBook Pro 14-inch M1 Pro or M1 Max", .notch, air15),
        model("MacBook Neo (A18 Pro)", .notch, air15),
        model("MacBook Air 15-inch M2", .notch, air13),
        model("MacBook Air 13-inch M1", .notch, air13),
        model("MacBook Air (M1, 2020)", .notch, air13),
        model("MacBook Air 13-inch M2", .noCutout, air13),
        model("MacBook Air 13-inch M5", .notch, m1Air),
        model("MacBook Pro 14-inch PROLED, M5 Pro or M5 Max", .hole, pro),
        model("MacBook Pro 14-inch PROLED, M5 Pro or M5 Max", .notch, pro),
        model("MacBook Pro 14-inch (2020, unreleased)", .notch, pro),
        model("Unlisted Mac", .notch, air15),
      ])
    #expect(
      uncoveredCutoutCitations(bad).map { String($0.split(separator: ":")[0]) } == bad.models.map(\.modelIdentifier))
    // a source whose `supports` omits the year its range starts at covers no model, though family, kind, and year match
    let unyeared = ModelCatalogue(
      sources: catalogue.sources.map { source in
        source.id == air15
          ? .init(
            id: source.id, publisher: source.publisher, title: source.title, dated: source.dated, read: source.read,
            supports: "the MacBook Air 15-inch and later has a notch", url: source.url, quote: source.quote)
          : source
      },
      models: [model("MacBook Air 15-inch M5", .notch, air15)])
    #expect(uncoveredCutoutCitations(unyeared).count == 1)
    // a closed range whose `supports` omits the year it ends at covers no model of that year, though the start year,
    // family, and kind match
    func closed(_ supports: String) -> ModelCatalogue {
      ModelCatalogue(
        sources: [
          .init(
            id: "synthetic-closed-range", publisher: "Synthetic", title: "Synthetic", dated: nil, read: "2026-12-27",
            supports: supports, url: "https://example.com/", quote: nil)
        ],
        models: [model("MacBook Air 13-inch M3", .notch, "synthetic-closed-range")])
    }
    #expect(uncoveredCutoutCitations(closed("the MacBook Air 13-inch from 2022 has a notch")).count == 1)
    #expect(uncoveredCutoutCitations(closed("the MacBook Air 13-inch from 2022 to 2024 has a notch")).isEmpty)
    // and each is covered where it should be
    let good = ModelCatalogue(
      sources: catalogue.sources,
      models: [
        model("MacBook Air 13-inch M3", .notch, air13), model("MacBook Air 15-inch M5", .notch, air15),
        model("MacBook Air (M1, 2020)", .noCutout, m1Air),
        model("MacBook Pro 16-inch M4 Pro or M4 Max", .notch, pro),
        model("MacBook Pro 16-inch PROLED, M5 Pro or M5 Max", .hole, "sixcolors-review"),
      ])
    #expect(uncoveredCutoutCitations(good).isEmpty, "\(uncoveredCutoutCitations(good))")
  }

  /// The resource bundle holds exactly the tracked file.
  @Test func theBundleHoldsTheTrackedCatalogue() throws {
    let directory = try #require(BundledCatalogue.directory(searching: BundledProfiles.candidates))
    #expect(
      try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() == [BundledCatalogue.fileName])
    let tracked = try trackedBytes()
    #expect(BundledCatalogue.bytes == tracked)
    #expect(BundledCatalogue.catalogue == validateModelCatalogue(bytes: tracked).catalogue)
  }

  /// The second resource folder does not hide the first: the profiles are still found beside the catalogue.
  @Test func theProfilesAreStillFoundBesideTheCatalogue() throws {
    let profiles = try #require(BundledProfiles.directory)
    let catalogue = try #require(BundledCatalogue.directory(searching: BundledProfiles.candidates))
    #expect(profiles.deletingLastPathComponent() == catalogue.deletingLastPathComponent())
    #expect(!BundledProfiles.all.isEmpty)
  }

  @Test func noBundleGivesNoCatalogue() throws {
    let empty = FileManager.default.temporaryDirectory.appendingPathComponent("notched-cat-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: empty) }
    #expect(BundledCatalogue.directory(searching: [empty]) == nil)
    #expect(BundledCatalogue.bytes(searching: [empty]) == nil)
  }
}
