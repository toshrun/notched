import Foundation
import NotchedCore
import Testing

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

private func document(_ path: String) throws -> String {
  try String(contentsOf: packageRoot.appendingPathComponent(path), encoding: .utf8)
}

/// The backticked words of `text`.
func backticked(_ text: Substring) -> [String] {
  text.split(separator: "`", omittingEmptySubsequences: false).enumerated().filter { $0.offset % 2 == 1 }.map {
    String($0.element)
  }
}

/// The first cell of each row of every table whose header row starts with `| HEADER |`, under the `## ` section that
/// holds it: section title to the backticked words of that cell.
func firstColumns(ofTablesHeaded header: String, in text: String) -> [(section: String, cell: [String])] {
  var rows: [(String, [String])] = []
  var section = ""
  var inTable = false
  for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
    if line.hasPrefix("## ") { section = String(line.dropFirst(3)) }
    if line.hasPrefix("| \(header) |") {
      inTable = true
      continue
    }
    guard inTable else { continue }
    guard line.hasPrefix("|") else {
      inTable = false
      continue
    }
    if line.hasPrefix("|---") || line.hasPrefix("| ---") { continue }
    let cell = line.dropFirst().prefix { $0 != "|" }
    rows.append((section, backticked(cell)))
  }
  return rows
}

/// The commands of each group of `notched --help`, by group name.
func commandGroups(inHelp help: String) -> [String: Set<String>] {
  var groups: [String: Set<String>] = [:]
  var current: String?
  for line in help.split(separator: "\n", omittingEmptySubsequences: false) {
    if !line.hasPrefix(" ") && line.hasSuffix(":") {
      current = line.hasSuffix(" SUBCOMMANDS:") ? String(line.dropLast(" SUBCOMMANDS:".count)) : nil
      continue
    }
    if let group = current, line.hasPrefix("  "), !line.hasPrefix("   "), let word = line.split(separator: " ").first {
      groups[group, default: []].insert(String(word))
    }
  }
  return groups
}

/// The numbers that stand before "models" or "model identifiers" in `text`, and after "Models: ".
func modelCounts(in text: String) -> [Int] {
  let pattern = #"\b(\d+) (?:catalogued )?model(?:s| identifiers)\b|Models: (\d+)"#
  let regex = try! NSRegularExpression(pattern: pattern)
  let whole = NSRange(text.startIndex..., in: text)
  return regex.matches(in: text, range: whole).compactMap { match in
    for group in 1...2 {
      if let range = Range(match.range(at: group), in: text) { return Int(text[range]) }
    }
    return nil
  }
}

/// The status of each `static let NAME: Int32 = N` of `ExitStatus`.
func exitStatuses(inSource source: String) -> Set<Int> {
  let regex = try! NSRegularExpression(pattern: #"static let \w+: Int32 = (\d+)"#)
  return Set(
    regex.matches(in: source, range: NSRange(source.startIndex..., in: source)).compactMap {
      Range($0.range(at: 1), in: source).flatMap { Int(source[$0]) }
    })
}

/// The commands whose help has no `--json`, as `docs/cli.md` names them after "takes `--json` except".
func namedWithoutJSON(in text: String) -> Set<String> {
  guard let range = text.range(of: "takes `--json` except ") else { return [] }
  return Set(backticked(text[range.upperBound...].prefix { $0 != "." }))
}

/// The folder each `Application Support/…/seeds` path in `text` names, such as `Notched/seeds`, with a shell escape
/// (`\ `) read as a space. A line that says releases up to 0.4 used a folder is history and is skipped; a path that
/// names the old `Notched Measure/seeds` folder without `Application Support` is found too, and so is a line about
/// seeds that gives the bare `Application Support/Notched Measure` folder as where they go.
func seedsFolders(in text: String) -> [String] {
  let regex = try! NSRegularExpression(
    pattern: #"(?:Application(?:\\ | )Support/)?(Notched(?:\\ | )Measure|Notched)/seeds\b"#)
  let bare = try! NSRegularExpression(pattern: #"Application(?:\\ | )Support/Notched(?:\\ | )Measure(?![/\w\\])"#)
  var found: [String] = []
  for line in text.split(separator: "\n", omittingEmptySubsequences: false) where !line.contains("up to 0.4") {
    let string = String(line)
    if line.contains("seeds"), bare.firstMatch(in: string, range: NSRange(string.startIndex..., in: string)) != nil {
      found.append("Notched Measure")
    }
    for match in regex.matches(in: string, range: NSRange(string.startIndex..., in: string)) {
      guard let range = Range(match.range(at: 1), in: string) else { continue }
      found.append(string[range].replacingOccurrences(of: "\\ ", with: " ") + "/seeds")
    }
  }
  return found
}

/// What the model catalogue paragraph of `docs/definition.md` claims: the identifier each "`ID` is listed with its
/// expected kind `KIND`" names, every identifier it backticks, and whether the 14-inch and 16-inch MacBook Pro models
/// of 2021 to 2024 are said to be listed or not catalogued.
func catalogueClaims(in text: String) -> (kinds: [String: String], identifiers: [String], proListed: Bool?) {
  guard let start = text.range(of: "The inclusion rule:") else { return ([:], [], nil) }
  let paragraph = text[start.lowerBound...].prefix { $0 != "\n" }
  var kinds: [String: String] = [:]
  let regex = try! NSRegularExpression(pattern: #"`([^`]+)` is listed with its expected kind `([^`]+)`"#)
  let string = String(paragraph)
  for match in regex.matches(in: string, range: NSRange(string.startIndex..., in: string)) {
    if let id = Range(match.range(at: 1), in: string), let kind = Range(match.range(at: 2), in: string) {
      kinds[String(string[id])] = String(string[kind])
    }
  }
  let identifiers = backticked(paragraph).filter { $0.contains(",") || $0.hasPrefix("Mac") }
  let proListed: Bool? =
    string.contains("MacBook Pro models of 2021 to 2024 are not catalogued")
    ? false : (string.contains("MacBook Pro models of 2021 to 2024 are listed") ? true : nil)
  return (kinds, identifiers, proListed)
}

/// The anchor GitHub gives a heading: lower case, punctuation dropped, spaces to hyphens.
func anchor(ofHeading heading: String) -> String {
  String(
    heading.lowercased().filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" }
      .map { $0 == " " ? "-" : $0 })
}

/// The anchors of the headings of `text`, outside code fences.
func headingAnchors(in text: String) -> Set<String> {
  var fenced = false
  var found = Set<String>()
  for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
    if line.hasPrefix("```") { fenced.toggle() }
    guard !fenced, line.hasPrefix("#") else { continue }
    let title = line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
    found.insert(anchor(ofHeading: title))
  }
  return found
}

/// The `(path.md#anchor)` links of `text`, each as the path and the anchor.
func anchorLinks(in text: String) -> [(path: String, anchor: String)] {
  let regex = try! NSRegularExpression(pattern: #"\]\(([^)#\s]*\.md)#([^)\s]+)\)"#)
  return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
    guard let path = Range(match.range(at: 1), in: text), let anchor = Range(match.range(at: 2), in: text) else {
      return nil
    }
    return (String(text[path]), String(text[anchor]))
  }
}

/// The docs say what the code does: the command table, the options, the exit statuses, the model count, and the list
/// of MCP tools. Each check names the drift it finds.
@Suite struct DocumentedCodeTests {
  /// Every guide: an option is documented when any of them names it.
  private static func guides() throws -> [String] {
    let docs = packageRoot.appendingPathComponent("docs")
    let names = try FileManager.default.contentsOfDirectory(atPath: docs.path).filter { $0.hasSuffix(".md") }.sorted()
    return ["README.md"] + names.map { "docs/\($0)" }
  }

  @Test func theCommandTablesAreTheHelp() throws {
    let help = try help()
    let groups = commandGroups(inHelp: help)
    let sections: [String: [String]] = [
      "Everyday": ["EVERYDAY"], "Advanced: design": ["ADVANCED: DESIGN"],
      "Advanced: measuring and maintenance": ["ADVANCED: MEASURING", "ADVANCED: MAINTENANCE"],
    ]
    #expect(Set(groups.keys) == Set(sections.values.flatMap { $0 }), "help groups \(groups.keys.sorted())")
    var documented = Set<String>()
    var perSection: [String: Set<String>] = [:]
    for (section, cell) in firstColumns(ofTablesHeaded: "Command", in: try document("docs/cli.md")) {
      #expect(cell.count == 1, "\(section): a command row names \(cell)")
      perSection[section, default: []].formUnion(cell)
      documented.formUnion(cell)
    }
    #expect(documented.count >= 17, "only \(documented.count) commands documented")
    for (section, names) in sections {
      let expected = names.reduce(into: Set<String>()) { $0.formUnion(groups[$1] ?? []) }
      #expect(
        perSection[section] == expected, "cli.md `\(section)`: \(perSection[section] ?? []) but help has \(expected)")
    }
    #expect(documented == subcommandNames(inHelp: help))
  }

  @Test func theHelpNamesDoctorAsTheStart() throws {
    let help = try help()
    #expect(help.contains("Start with `notched doctor`"), "\(help)")
    #expect(Set(commandGroups(inHelp: help).keys).isSuperset(of: ["EVERYDAY"]))
    #expect(try #require(commandGroups(inHelp: help)["EVERYDAY"]).contains("doctor"))
  }

  @Test func doctorHelpNamesExitZeroForAnUnknownCutout() throws {
    let text = try help(["doctor", "--help"]).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    #expect(
      text.contains("or when macOS reports none and nothing states one (then it says `cut-out unknown`)"), "\(text)")
    #expect(text.contains("and 4 (no profile) otherwise"), "\(text)")
  }

  @Test func jsonIsTakenByTheCommandsTheDocsSay() throws {
    let root = try help()
    var without = Set<String>()
    for name in subcommandNames(inHelp: root)
    where !GuideCommandTests.flags(in: try help(["help", name])).contains("--json") {
      without.insert(name)
    }
    let cli = try document("docs/cli.md")
    #expect(namedWithoutJSON(in: cli) == without, "docs name \(namedWithoutJSON(in: cli)); code has \(without)")
  }

  @Test func everyOptionIsDocumented() throws {
    let root = try help()
    var text = ""
    for path in try Self.guides() { text += try document(path) }
    var missing: [String] = []
    var checked = 0
    for name in subcommandNames(inHelp: root).sorted() {
      for flag in GuideCommandTests.flags(in: try help(["help", name])).sorted()
      where flag != "--help" && flag != "--version" {
        checked += 1
        if text.range(of: "\(flag)(?![A-Za-z-])", options: .regularExpression) == nil {
          missing.append("\(name) \(flag)")
        }
      }
    }
    #expect(checked >= 40, "only \(checked) options found")
    #expect(missing.isEmpty, "options in no document: \(missing)")
  }

  @Test func theExitStatusesAndErrorCodesAreTheCode() throws {
    let statuses = exitStatuses(inSource: try document("Sources/NotchedCore/Errors.swift"))
      .union(exitStatuses(inSource: try document("Sources/NotchedTools/FitLaunch.swift")))
    #expect(statuses.count >= 5, "\(statuses)")
    let cli = try document("docs/cli.md")
    var documented = Set<Int>()
    var inTable: Set<String> = []
    for line in cli.split(separator: "\n") where line.hasPrefix("| ") {
      let cells = line.split(separator: "|", omittingEmptySubsequences: false)
      guard cells.count >= 6, let status = Int(cells[1].trimmingCharacters(in: .whitespaces)) else { continue }
      documented.insert(status)
      inTable.formUnion(backticked(cells[3]))
    }
    let three = try #require(cli.split(separator: "\n").first { $0.hasPrefix("| 3 |") })
    #expect(three.contains("`fit`"), "status 3 is `fit`'s too: FitLaunch.appMissingExitStatus")
    #expect(documented == statuses, "cli.md has \(documented.sorted()); the code has \(statuses.sorted())")
    let codes = Set(ErrorCode.allCases.map(\.rawValue))
    #expect(inTable == codes, "cli.md `error` column has \(inTable.sorted()); the code has \(codes.sorted())")
    let agents = try document("docs/agents.md")
    let sentence = try #require(agents.range(of: "with CODE one of "))
    let listed = Set(backticked(agents[sentence.upperBound...].prefix { $0 != "." }))
    #expect(listed == codes, "agents.md lists \(listed.sorted()); the code has \(codes.sorted())")
  }

  @Test func theCompareFailureTextIsWhatComparePrints() throws {
    let agents = try document("docs/agents.md")
    #expect(
      agents.contains("`no profile file or id NAME among the published profiles`"),
      "agents.md must give the text Operations.profile(withID:) prints for a missing profile")
    #expect(!agents.contains("`no directories`"), "agents.md says `no directories`; the code prints no such text")
  }

  @Test func theModelCountIsTheCatalogue() throws {
    let catalogue = try JSONValue.parse(
      Array(try document("Sources/NotchedProfiles/Catalogue/models.json").utf8))
    let count = try #require(catalogue["models"]?.arrayValue?.count)
    var seen = 0
    for path in [
      "README.md", "docs/agents.md", "docs/cli.md", "docs/coverage.md", "docs/definition.md", "docs/recipes.md",
    ] {
      for found in modelCounts(in: try document(path)) {
        seen += 1
        #expect(found == count, "\(path) says \(found) models; the catalogue has \(count)")
      }
    }
    #expect(seen >= 4, "only \(seen) model counts found")
  }

  @Test func noPageGivesASeedsFolderOtherThanSeedsFolders() throws {
    let current = SeedsFolder.url(applicationSupport: URL(fileURLWithPath: "/support")).path.dropFirst(
      "/support/".count)
    var seen = 0
    for path in try Self.guides() + ["CONTRIBUTING.md"] {
      for folder in seedsFolders(in: try document(path)) {
        seen += 1
        #expect(folder == String(current), "\(path) gives \(folder); SeedsFolder's is \(current)")
      }
    }
    #expect(seen >= 6, "only \(seen) seeds paths found")
  }

  @Test func theCatalogueClaimsOfDefinitionAreTheCatalogue() throws {
    let catalogue = try JSONValue.parse(
      Array(try document("Sources/NotchedProfiles/Catalogue/models.json").utf8))
    let models = try #require(catalogue["models"]?.arrayValue)
    var byID: [String: JSONValue] = [:]
    for model in models { if let id = model["modelIdentifier"]?.stringValue { byID[id] = model } }
    let claims = catalogueClaims(in: try document("docs/definition.md"))
    #expect(!claims.kinds.isEmpty, "no expected-kind claim found")
    for (id, kind) in claims.kinds {
      let real = byID[id]?["expectedCutout"]?["kind"]?.stringValue ?? "not sourced"
      #expect(byID[id] != nil, "definition.md lists \(id); the catalogue does not")
      #expect(kind == real, "definition.md gives \(id) the expected kind \(kind); the catalogue has \(real)")
    }
    for id in claims.identifiers {
      #expect(byID[id] != nil, "definition.md names \(id), which the catalogue lacks")
    }
    let pro = models.compactMap { $0["name"]?.stringValue }.filter {
      $0.hasPrefix("MacBook Pro 14-inch") || $0.hasPrefix("MacBook Pro 16-inch")
    }
    let listed = try #require(claims.proListed, "no claim about the 14-inch and 16-inch MacBook Pro models")
    #expect(
      listed == !pro.isEmpty,
      "definition.md says the MacBook Pro models are \(listed ? "listed" : "not catalogued"); the catalogue has \(pro.count)"
    )
  }

  @Test func theSeedsAndCatalogueHelpersCatchDrift() {
    #expect(
      seedsFolders(
        in:
          "`~/Library/Application Support/Notched/seeds` and rm ~/Library/Application\\ Support/Notched\\ Measure/seeds/x\n"
          + "Notched Measure/seeds up to 0.4\nstill `Notched Measure/seeds` here\n"
          + "schema 0.4 seeds in `Notched Measure/seeds`\n"
          + "saves seeds under `~/Library/Application Support/Notched Measure`, not sessions\n"
          + "`Application Support/Notched Measure/sessions` and seeds")
        == [
          "Notched/seeds", "Notched Measure/seeds", "Notched Measure/seeds", "Notched Measure/seeds", "Notched Measure",
        ])
    let text =
      "The inclusion rule: x. `A1,1` is listed with its expected kind `none`, and the 14-inch and 16-inch MacBook Pro models of 2021 to 2024 are not catalogued.\nmore `Zed`"
    let claims = catalogueClaims(in: text)
    #expect(claims.kinds == ["A1,1": "none"] && claims.proListed == false)
    #expect(catalogueClaims(in: text.replacingOccurrences(of: "not catalogued", with: "listed")).proListed == true)
  }

  @Test func theToolListsAreTheServers() throws {
    let real = try toolNames()
    #expect(real.count >= 9)
    for path in ["docs/mcp.md", "docs/agents.md"] {
      let listed = firstColumns(ofTablesHeaded: "Tool", in: try document(path)).flatMap(\.cell)
      #expect(Set(listed) == real, "\(path) lists \(Set(listed).sorted()); the server has \(real.sorted())")
      #expect(listed.count == real.count, "\(path) lists a tool twice")
    }
  }

  /// A link to another page's heading breaks when the heading is renamed: it named "Signing the apps" after the heading
  /// became "Signing the app".
  @Test func everyLinkToAnotherPagesHeadingFindsTheHeading() throws {
    var seen = 0
    for path in try Self.guides() + ["CONTRIBUTING.md"] {
      let directory = (path as NSString).deletingLastPathComponent
      for link in anchorLinks(in: try document(path)) {
        let target = ((directory as NSString).appendingPathComponent(link.path) as NSString).standardizingPath
        seen += 1
        #expect(
          headingAnchors(in: try document(target)).contains(link.anchor),
          "\(path) links \(link.path)#\(link.anchor): no such heading")
      }
    }
    #expect(seen >= 10, "only \(seen) heading links found")
  }

  @Test func theAnchorHelpersFollowGitHub() {
    #expect(anchor(ofHeading: "Signing the app") == "signing-the-app")
    #expect(anchor(ofHeading: "Checks (on hardware), 2") == "checks-on-hardware-2")
    #expect(headingAnchors(in: "# A b\n```\n# not one\n```\n## C") == ["a-b", "c"])
    let links = anchorLinks(in: "see [x](../CONTRIBUTING.md#signing-the-apps) and [y](https://e.com/a) [z](b.md)")
    #expect(links.map(\.path) == ["../CONTRIBUTING.md"] && links.map(\.anchor) == ["signing-the-apps"])
  }

  /// The README's quick start gets a person from install to a saved seed in the Notched app alone: build, open, fit and
  /// save, then Results, in that order, with the build script and the seeds folder it names real.
  @Test func theReadmeQuickStartGoesFromBuildToASavedSeedInTheAppAlone() throws {
    let readme = try document("README.md")
    let marker = try #require(readme.range(of: "the Notched app alone is enough"), "the app-alone quick start is gone")
    let steps = readme[marker.upperBound...].split(separator: "\n").filter { $0.first?.isNumber == true }.prefix(4)
    #expect(steps.count == 4, "\(steps.count) numbered steps")
    let words = [
      ["Build it", "build-app.sh"], ["Open it", "Notched.app"], ["Fit outline", "saved to", "seeds"],
      ["Results", "listed"],
    ]
    for (step, expected) in zip(steps, words) {
      for word in expected { #expect(step.contains(word), "step `\(step.prefix(40))` lacks `\(word)`") }
    }
    let script = packageRoot.appendingPathComponent("apps/NotchedApp/scripts/build-app.sh").path
    #expect(FileManager.default.fileExists(atPath: script), "the README's build script is gone")
    let seedsFolder = seedsFolders(in: String(steps[2])).first
    #expect(seedsFolder == "Notched/seeds", "the README's seed goes to \(seedsFolder ?? "no folder")")
  }

  /// A measured profile in the seeds folder is skipped, and named, by every `notched` command: the docs never send an
  /// export there, and send it to the `measured` folder beside it, where the Results screen reads it.
  @Test func theDocsSendMeasuresExportToTheMeasuredFolderNotTheSeedsFolder() throws {
    let checking = try document("docs/checking.md")
    #expect(checking.contains("Application Support/Notched/measured"))
    #expect(!checking.contains("such as Measure's export saved there"))
    #expect(!checking.contains("Wins over a seed here"))
    #expect(try document("docs/measuring.md").contains("Application Support/Notched/measured"))
  }

  @Test func theHelpersCatchDrift() {
    let table = "## A\n\n| Command | Does |\n|---|---|\n| `x` | y `z` |\n| `w` | v |\n\ntext `q`\n"
    let rows = firstColumns(ofTablesHeaded: "Command", in: table)
    #expect(rows.map(\.section) == ["A", "A"] && rows.map(\.cell) == [["x"], ["w"]])
    let help =
      "USAGE: n\n\nEVERYDAY SUBCOMMANDS:\n  a   Does a.\n    wrapped\n  b   Does b.\n\nADVANCED: DESIGN SUBCOMMANDS:\n  c  C.\n\nOPTIONS:\n  -h  help\n"
    #expect(commandGroups(inHelp: help) == ["EVERYDAY": ["a", "b"], "ADVANCED: DESIGN": ["c"]])
    #expect(
      modelCounts(in: "the 21 models; each of the 40 model identifiers\n- Models: 7; 3 catalogued models; 5 more") == [
        21, 40, 7, 3,
      ])
    #expect(
      exitStatuses(inSource: "static let ok: Int32 = 0\n  static let noProfile: Int32 = 4\nlet x: Int = 9") == [0, 4])
    #expect(namedWithoutJSON(in: "Every command takes `--json` except `mcp` and `x`. Also `y`.") == ["mcp", "x"])
    #expect(namedWithoutJSON(in: "Every command takes `--json`.").isEmpty)
  }
}
