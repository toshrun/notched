// notched: reads, validates, reduces, and exports display cut-out profiles, reports what macOS says about the built-in
// display (`report`), compares a profile with it (`compare`), and lists which catalogued models have profiles and
// records (`models`). Needs no Screen Recording permission.
//
// Exit status, the same for every command: 0 ok, 1 failed, 2 usage, 3 validate-shape outside its tolerance, 4 no profile
// for the display. With --json, every command prints one JSON object, and failures print
// {"ok": false, "error": CODE, "message": TEXT} with CODE one of display, profile, no-profile, file, or usage.
import ArgumentParser
import Foundation
import NotchedCore
import NotchedDesign
import NotchedTools

#if canImport(NotchedMac)
  import NotchedMac
#endif

#if canImport(AppKit)
  import AppKit
#endif

@main
struct NotchedCommand: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "notched",
    abstract: "Measured display cut-out geometry: profiles, validation, reduction, and export; and what macOS reports.",
    discussion: "Start with `notched doctor`: it names this Mac's profile, what that is good for, and the next step.",
    version: Notched.version,
    subcommands: [Coverage.self],
    groupedSubcommands: [
      CommandGroup(
        name: "Everyday",
        subcommands: [
          Identify.self, Doctor.self, Report.self, Compare.self, Show.self, Validate.self, Contribute.self, Export.self,
        ]),
      CommandGroup(name: "Advanced: design", subcommands: [Design.self, TransformPoints.self, ValidateShape.self]),
      CommandGroup(name: "Advanced: measuring", subcommands: [Fit.self, Target.self, Reduce.self]),
      CommandGroup(
        name: "Advanced: maintenance",
        subcommands: [Models.self, ReleaseAssetsCommand.self, CompareProfiles.self, Receive.self, Mcp.self]),
    ])

  /// Runs the command; parse errors exit 2, failures 1. `--json` is read from the parsed options; a command line the
  /// parser refuses has none, so there it is a `--json` before any `--`.
  static func main() {
    let command: ParsableCommand
    do {
      command = try parseAsRoot()
    } catch {
      let code = exitCode(for: error)
      if code == .success {
        print(fullMessage(for: error))
        terminate(0)
      }
      let beforeTerminator = CommandLine.arguments.dropFirst().prefix { $0 != "--" }
      fail(NotchedError(.usage, fullMessage(for: error)), json: beforeTerminator.contains("--json"))
    }
    let json = (command as? JSONOutput)?.json ?? false
    do {
      var c = command
      try c.run()
    } catch let e as NotchedError {
      fail(e, json: json)
    } catch let e as MeasureError {
      fail(e.notchedError, json: json)
    } catch let e as JSONParseError {
      fail(NotchedError(.file, e.description), json: json)
    } catch let e as ExitCode {
      terminate(e.rawValue)
    } catch {
      // help, version, and parse errors, raised while running
      let code = exitCode(for: error)
      if code == .success {
        print(fullMessage(for: error))
        terminate(0)
      }
      fail(NotchedError(.usage, fullMessage(for: error)), json: json)
    }
  }
}

/// A command that prints JSON with `--json`: `main` reads the flag from the parsed command, never from the raw
/// arguments, where an option's value or a point can be the text `--json`.
protocol JSONOutput { var json: Bool { get } }

/// The process's exit, outside any type, where `exit` would name ParsableCommand's own method.
func terminate(_ status: Int32) -> Never { exit(status) }

/// Prints a failure, as JSON with `--json`, and exits with its status.
func fail(_ e: NotchedError, json: Bool) -> Never {
  if json {
    printJSON(e.json)
  } else {
    FileHandle.standardError.write(Data("notched: \(e.brief ?? e.message)\n".utf8))
  }
  exit(e.exitStatus)
}

func printJSON(_ v: JSONValue) {
  let bytes =
    (try? v.canonicalCompact()) ?? Array(#"{"ok":false,"error":"file","message":"unserialisable output"}"#.utf8)
  FileHandle.standardOutput.write(Data(bytes + [0x0a]))
}

func readFile(_ path: String) throws -> [UInt8] {
  guard let data = FileManager.default.contents(atPath: path) else { throw NotchedError(.file, "cannot read \(path)") }
  return [UInt8](data)
}

func writeOutput(_ bytes: [UInt8], to path: String?) throws {
  guard let path else {
    FileHandle.standardOutput.write(Data(bytes))
    return
  }
  do {
    try Data(bytes).write(to: URL(fileURLWithPath: path), options: .atomic)
  } catch {
    // the system's reason names the folder it resolved the path to, which the path as given does not
    throw NotchedError(.file, "cannot write \(path)")
  }
}

/// A profile file, validated; throws a profile error listing its problems when it is not valid.
func loadValidProfile(_ path: String) throws -> Profile { try Operations.loadProfile(path) }

func statusJSON(_ p: Profile) -> [String: JSONValue] { Operations.status(p) }

/// The profile a command works on: `reference` as a file path or an id among the published profiles and those in
/// `directories`; with no reference, this display's most trusted profile (macOS). Unless `json`, a profile the command
/// chose or found by id is named on standard error: id, digest, status. `id` names a profile by id only, whatever
/// files exist.
func chosenProfile(
  _ reference: String?, id: String? = nil, directories: [String], json: Bool, seeds: SeedOptions? = nil
) throws -> Profile {
  // a command that passes no options reads no seeds: the commands the seeds issue does not name keep their behaviour
  let source = try seeds?.source() ?? .off
  let p: Profile
  if let id {
    guard reference == nil else { throw NotchedError(.usage, "give PROFILE or --id, not both") }
    p = try Operations.profile(withID: id, directories: directories, seeds: source)
  } else if let reference {
    p = try Operations.resolveProfile(reference, directories: directories, seeds: source)
    if FileManager.default.fileExists(atPath: reference) { return p }
  } else {
    p = try Operations.builtInProfile(directories: directories, seeds: source)
  }
  if !json {
    FileHandle.standardError.write(Data("profile: \(p.id)  \(p.digest)  status \(p.status.rawValue)\n".utf8))
  }
  return p
}

/// `--seeds DIR` and `--no-seeds`: where the seeds NotchFit and Notched Measure save are read from. Without either, the
/// seeds folder is read (`SeedsFolder.answersByDefault`, the default `ScreenShape` and the MCP server share).
struct SeedOptions: ParsableArguments {
  @Option(
    help:
      "A directory of seeds to read instead of ~/Library/Application Support/Notched/seeds. A seed is labelled seed and never authoritative."
  ) var seeds: String?
  @Flag(name: .customLong("no-seeds"), help: "Leave seeds out.") var noSeeds = false

  init() {}
  func source() throws -> SeedSource { try SeedSource.choose(folder: seeds, disabled: noSeeds) }
}

struct Identify: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "List the displays: model, panel, vendor, product, the notch macOS reports, and any matching profile.")

  @Option(help: "A directory of profiles to match against the displays, besides the published ones. May be repeated.")
  var profiles: [String] = []
  @OptionGroup var seeds: SeedOptions
  @Flag(help: "Print JSON.") var json = false

  func run() throws {
    #if canImport(NotchedMac)
      let displays = MainActor.assumeIsolated { activeDisplayFacts() }
      let known = Operations.profiles(in: profiles, seeds: try seeds.source())
      // the listing is printed whole; a display with a cut-out and no profile adds the failure's keys and its status
      let missing = Operations.noProfileFailure(displays, profiles: known)
      if json {
        printJSON(try Operations.identifyDocument(displays, profiles: known).document)
      } else {
        print(try Operations.identifyText(displays, profiles: known))
      }
      if let missing { terminate(missing.exitStatus) }
    #else
      throw NotchedError(.display, "identify reads displays through macOS; it is not available on this platform")
    #endif
  }
}

struct Doctor: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Say which profile applies to this Mac, what its status is good for, and the one next step.",
    discussion: """
      Prints this Mac (model, panel, macOS), the most trusted profile for the built-in display and its status in \
      plain words, what that status is good for, and one next step. Exits 0 when a profile matches, when the catalogue \
      states the model has no cut-out (then the report says `none`, `measured`), or when macOS reports none and \
      nothing states one (then it says `cut-out unknown`), and 4 (no profile) otherwise; the report is printed either \
      way. --record reads a reported-geometry record file instead of this Mac's own \
      display, so the command also runs where macOS is not available.
      """)

  @Option(help: "A reported-geometry record file; the built-in display's record when omitted (macOS).") var record:
    String?
  @Option(help: "A directory of profiles to match against, besides the published ones. May be repeated.")
  var profiles: [String] = []
  @OptionGroup var seeds: SeedOptions
  @Option(help: "A catalogue file; the published catalogue when omitted.") var catalogue: String?
  @Flag(help: "Print JSON.") var json = false

  func run() throws {
    let input = try Operations.doctorInput(record: record)
    let own = try seeds.source().load()
    let report = Operations.doctor(
      record: input.record, profiles: Operations.profiles(in: profiles, ownSeeds: own),
      catalogue: try Operations.catalogue(atPath: catalogue), outline: input.outline, seeds: own)
    if json { printJSON(report.json) } else { print(report.text) }
    if report.exitStatus != 0 { terminate(report.exitStatus) }
  }
}

struct Show: ParsableCommand {
  static let configuration = CommandConfiguration(abstract: "Summarise a profile: key, status, errors, and shape.")

  @Argument(help: "A profile file or id; this display's best profile when omitted (macOS).") var profile: String?
  @Option(help: "A profile id, even when a file of that name exists; instead of PROFILE.") var id: String?
  @Option(help: "A directory of profiles to find PROFILE's id in, besides the published ones. May be repeated.")
  var profiles: [String] = []
  @OptionGroup var seeds: SeedOptions
  @Flag(help: "Print JSON.") var json = false

  func run() throws {
    let p = try chosenProfile(profile, id: id, directories: profiles, json: json, seeds: seeds)
    if json {
      printJSON(Operations.describe(p))
      return
    }
    let e = p.error
    func f(_ d: Double?) -> String { d.map { String(format: "%.3f px", $0) } ?? "not measured" }
    // only when the profile states corners: a profile without them prints as before, and a schema 0.5 or 0.6 profile
    // with corners gains this line
    let corners = p.panel?.corners.map { "\ncorners: \(cornersText($0))" } ?? ""
    print(
      """
      \(p.id)  \(p.digest)
      status: \(p.status.rawValue)\(p.status.isAuthoritative ? "" : " (not authoritative: never presented as the real outline)")
      key: \(p.key.modelIdentifier), panel \(p.key.panelWidth)×\(p.key.panelHeight), vendor \(p.key.displayVendor), product \(p.key.displayProduct)
      contour: \(p.contour.count) vertices, area \(String(format: "%.3f", signedArea(p.polygon))) px²\(corners)
      error (95th percentile): straight \(f(e.contourMax95Straight)), corner \(f(e.contourMax95Corner)), coverage RMS \(e.coverageRMS.map { String(format: "%.3f", $0) } ?? "not measured")
      parallax: \(p.parallax.map { String(format: "d %.3f ± %.3f mm", $0.d, $0.sigma) } ?? "not measured")
      alignment: \(p.alignment.rawValue)
      Instrument verification: \(p.instrumentVerification.rawValue)\(p.measurements.contains { $0.method.isObserver } ? " (observer method)" : "")
      measurements: \(p.measurements.map { "\($0.method.rawValue) \($0.version) \($0.date) by \($0.contributor)" }.joined(separator: "; "))
      """)
    if let o = p.observer {
      let v = o.vernier.map { String(format: "%@ %+.3f px (spread %.3f)", $0.configuration, $0.bias.value, $0.sigma) }
      print("observer: \(o.handle); V0 bias \(v.joined(separator: ", "))")
      print(
        String(
          format: "M0: known = %.3f + %.3f × matched, largest bias %.3f", o.matching.offset, o.matching.gain,
          o.matching.maxBias))
      if let w = o.width { print(String(format: "width %.3f px (95%%: %.3f to %.3f)", w.value, w.lower, w.upper)) }
      if let c = o.centre { print(String(format: "centre %.3f px (95%%: %.3f to %.3f)", c.value, c.lower, c.upper)) }
      print("may corroborate: \(o.canCorroborate ? "yes" : "no")")
    }
  }
}

/// The four corners as `show` prints them, each with its kind: such as `top left circular R 40.000 px; top right
/// superellipse R 56.000 × 36.000 px, n 4.000; bottom left square; bottom right not measured`.
private func cornersText(_ corners: PanelCorners) -> String {
  func kind(_ corner: PanelCorner?) -> String {
    guard let corner else { return "not measured" }
    switch corner.curve {
    case .square: return "square"
    case .circular: return String(format: "circular R %.3f px", corner.radius)
    case .superellipse(let n):
      let radii =
        corner.radiusY.map { String(format: "%.3f × %.3f", corner.radius, $0) } ?? String(format: "%.3f", corner.radius)
      return "superellipse R \(radii) px, " + String(format: "n %.3f", n)
    }
  }
  let named: [(String, PanelCorner?)] = [
    ("top left", corners.topLeft), ("top right", corners.topRight), ("bottom left", corners.bottomLeft),
    ("bottom right", corners.bottomRight),
  ]
  return named.map { "\($0.0) \(kind($0.1))" }.joined(separator: "; ")
}

struct Validate: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract:
      "Check profiles, reported-geometry and visual-check records, and model catalogues against their schemas and the semantic rules, the digest included."
  )

  @Argument(help: "Profile, record, or catalogue files.") var profiles: [String]
  @Option(
    name: .customLong("profiles"),
    help: "A directory of profiles to check a visual-check record against, found by its profile id and digest.")
  var profilesDirectory: String?
  @Flag(help: "Print JSON.") var json = false

  func run() throws {
    if let directory = profilesDirectory {
      var isDirectory: ObjCBool = false
      guard FileManager.default.fileExists(atPath: directory, isDirectory: &isDirectory) else {
        throw NotchedError(.file, "--profiles \(directory) does not exist")
      }
      guard isDirectory.boolValue else {
        throw NotchedError(.file, "--profiles \(directory) is a file, not a folder")
      }
    }
    var items: [JSONValue] = []
    var allOK = true
    for path in profiles {
      let bytes = try readFile(path)
      if let document = try? JSONValue.parse(bytes), let schema = document["schema"]?.stringValue,
        ReportedGeometry.schemaNames.contains(schema)
      {
        let report = validateReportedGeometry(document)
        allOK = allOK && report.ok
        var o: [String: JSONValue] = [
          "file": .string(path), "ok": .bool(report.ok), "problems": .array(report.problems.map(JSONValue.string)),
          "schema": .string(schema),
        ]
        if let r = report.record { o["id"] = .string(r.id) }
        items.append(.object(o))
        if !json {
          print("\(path): " + (report.ok ? "valid record, \(report.record!.id)" : "invalid record"))
          for problem in report.problems { print("  \(problem)") }
        }
        continue
      }
      if let document = try? JSONValue.parse(bytes), document["schema"]?.stringValue == VisualCheck.schemaName {
        let report = validateVisualCheck(document)
        var problems = report.problems
        if let directory = profilesDirectory, let record = report.record {
          problems += record.problems(among: validProfiles(in: directory))
        }
        let ok = problems.isEmpty
        allOK = allOK && ok
        var o: [String: JSONValue] = [
          "file": .string(path), "ok": .bool(ok), "problems": .array(problems.map(JSONValue.string)),
          "schema": .string(VisualCheck.schemaName),
        ]
        if let r = report.record { o["profileId"] = .string(r.profileID) }
        items.append(.object(o))
        if !json {
          print("\(path): " + (ok ? "valid record, a check of \(report.record!.profileID)" : "invalid record"))
          for problem in problems { print("  \(problem)") }
        }
        continue
      }
      if let document = try? JSONValue.parse(bytes), document["schema"]?.stringValue == ModelCatalogue.schemaName {
        let report = validateModelCatalogue(bytes: bytes)
        allOK = allOK && report.ok
        items.append(
          .object([
            "file": .string(path), "ok": .bool(report.ok), "problems": .array(report.problems.map(JSONValue.string)),
            "schema": .string(ModelCatalogue.schemaName),
          ]))
        if !json {
          print(
            "\(path): "
              + (report.ok ? "valid catalogue, \(report.catalogue!.models.count) models" : "invalid catalogue"))
          for problem in report.problems { print("  \(problem)") }
        }
        continue
      }
      let report = try validateProfile(bytes: bytes)
      allOK = allOK && report.ok
      var o: [String: JSONValue] = [
        "file": .string(path), "ok": .bool(report.ok), "problems": .array(report.problems.map(JSONValue.string)),
      ]
      if let p = report.profile { o.merge(statusJSON(p)) { a, _ in a } }
      items.append(.object(o))
      if !json {
        print(report.ok ? Operations.validationLine(report.profile!, file: path) : "\(path): invalid")
        for problem in report.problems { print("  \(problem)") }
      }
    }
    if json { printJSON(.object(["ok": .bool(allOK), "files": .array(items)])) }
    if !allOK { throw ExitCode(1) }
  }
}

struct Report: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Print what macOS reports about the built-in display in its current mode, as a reported-geometry record.",
    discussion: """
      Reported geometry is what macOS says, never the real outline, and it never raises a profile's status. Changes no \
      display mode. The record keeps the outline macOS reports, fitted (the eight pieces and the scale), or the named \
      reason it could not be read. A record holds no serial number, host name, user name, path, or date. --out \
      writes the record's file; standard output still gets the text or the JSON.
      """)

  @Flag(
    help:
      "Print JSON: {\"ok\": true, \"record\": ...}; with --contribute also \"file\" (the record's file), \"form\" (the form's address), and \"recordInForm\" (whether the address carries the record)."
  )
  var json = false
  @Option(name: .shortAndLong, help: "Where to write the record file.") var out: String?
  @Flag(help: "Write the record to ID.json (or --out), say what it holds, and open the contribution form, pre-filled.")
  var contribute = false
  @Flag(help: "With --contribute: print the form's address instead of opening it.") var noOpen = false

  func run() throws {
    if noOpen && !contribute { throw NotchedError(.usage, "--no-open goes with --contribute") }
    let record = try MainActor.assumeIsolated { try Operations.reportedGeometryRecord() }
    if contribute {
      let (file, form) = try contributeRecord(record)
      if json {
        printJSON(Operations.reportContributionJSON(record: record, file: file, form: form))
      } else {
        print(Operations.reportText(record))
      }
      if !noOpen { openForm(form.address) }
      return
    }
    if let out { try writeOutput(try record.fileBytes(), to: out) }
    if json {
      printJSON(Operations.reportedGeometryJSON(record))
    } else {
      print(Operations.reportText(record))
    }
  }
}

extension Report {
  /// `--contribute`: writes the record's file, says what it holds and where the form is, and returns the file's path
  /// and the pre-filled form. When the record does not fit in the form's address, says to paste the file. Nothing is
  /// posted.
  func contributeRecord(_ record: ReportedGeometry) throws -> (file: String, form: RecordForm) {
    let path = out ?? "\(record.id).json"
    try writeOutput(try record.fileBytes(), to: path)
    let form = try Operations.contributionURL(record: record, version: Notched.version)
    let lines = Operations.contributionLines(record: record, file: path, form: form)
    FileHandle.standardError.write(Data((lines.joined(separator: "\n") + "\n").utf8))
    return (path, form)
  }
}

/// Opens a pre-filled issue form in the default browser, which posts nothing, and says on standard error whether it
/// opened. Outside macOS there is no opener: the address printed before is the way in.
func openForm(_ address: String) {
  #if os(macOS)
    let open = Process()
    open.executableURL = URL(fileURLWithPath: "/usr/bin/open")
    open.arguments = [address]
    var line = "could not open a browser; open the address above"
    do {
      try open.run()
      open.waitUntilExit()
      if open.terminationStatus == 0 { line = "opened the form in the default browser" }
    } catch {}
    FileHandle.standardError.write(Data((line + "\n").utf8))
  #endif
}

struct Contribute: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract:
      "Validate a profile file, then open the \"Submit a profile\" form with its digest and validation filled in, and the display on the profile's own Mac.",
    discussion: """
      Posts nothing: the form opens in the browser, and nothing is sent until it is submitted there. A profile is too \
      large for the form's address, so attach the file to the form (renamed to end in .txt, or zipped); the form gets \
      the file's name, never its folder. The display is what `notched identify` prints for the profile's display \
      alone (macOS), filled in only when a display of this Mac is the profile's; otherwise it is left for the person \
      to fill in. An invalid profile opens nothing, and every problem is named. Outside macOS the address is printed, \
      as with --no-open.
      """)

  @Argument(help: "The profile file.") var profile: String
  @Flag(help: "Print the form's address instead of opening it.") var noOpen = false
  @Flag(
    help:
      "Print JSON: {\"ok\": true, \"file\": ..., \"form\": ...}. The form's address has an identify field only when this Mac is the profile's; without it, fill in the Display field with `notched identify` run on the profile's Mac."
  ) var json = false

  func run() throws {
    let name = URL(fileURLWithPath: profile).lastPathComponent
    let c = try Operations.profileContribution(bytes: try readFile(profile), fileName: name, mac: thisMac())
    let leftOut = c.displayLeftOut.map { [Operations.displayLeftOutNote(c.profile, $0)] } ?? []
    if json {
      printJSON(.object(["ok": .bool(true), "file": .string(profile), "form": .string(c.form)]))
      for line in leftOut { FileHandle.standardError.write(Data((line + "\n").utf8)) }
    } else {
      let lines =
        [Operations.validationLine(c.profile, file: profile), "form: \(c.form)"] + leftOut + [
          "next: attach \(profile) to the form (renamed to end in .txt, or zipped), choose the rung, and submit it; nothing is sent before then"
        ]
      print(lines.joined(separator: "\n"))
    }
    if !noOpen { openForm(c.form) }
  }

  /// This Mac's displays, each with its key and what `notched identify` prints for it, for the form's display field;
  /// nil outside macOS or when no display is read.
  private func thisMac() -> ContributingMac? {
    #if canImport(NotchedMac)
      let displays = MainActor.assumeIsolated { activeDisplayFacts() }
      return Operations.contributingMac(displays, profiles: Operations.profiles(in: []))
    #else
      return nil
    #endif
  }
}

struct Compare: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Print a profile's bounding box against the cut-out rectangle macOS reports, per edge.",
    discussion: """
      A reported figure, never a pass mark: there is no tolerance and no verdict, and the exit status is 0 whatever the \
      difference. The record is --record FILE, or the built-in display's own when omitted (macOS). The profile and the \
      record must be for the same panel key.
      """)

  @Argument(help: "A profile file or id; this display's best profile when omitted (macOS).") var profile: String?
  @Option(help: "A profile id, even when a file of that name exists; instead of PROFILE.") var id: String?
  @Option(help: "A reported-geometry record file; the built-in display's record when omitted.") var record: String?
  @Option(help: "A directory of profiles to find PROFILE's id in, besides the published ones. May be repeated.")
  var profiles: [String] = []
  @OptionGroup var seeds: SeedOptions
  @Flag(help: "Print JSON.") var json = false

  func run() throws {
    let p = try chosenProfile(profile, id: id, directories: profiles, json: json, seeds: seeds)
    let r =
      try record.map(Operations.loadRecord) ?? MainActor.assumeIsolated { try Operations.reportedGeometryRecord() }
    let comparison = try ReportedComparison(profile: p, record: r)
    if json {
      printJSON(comparison.json)
    } else {
      print(Operations.compareText(comparison))
    }
  }
}

struct CompareProfiles: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "compare-profiles",
    abstract: "Measure how far two profiles of one display are apart, and say whether they agree.",
    discussion: """
      Prints the largest distance between the two outlines in panel pixels and where it is, and the differences in \
      width, height, lower corners, shoulders, and screen corners, the second profile's minus the first's. They agree \
      at \(ProfileComparison.agreementTolerance) px or less: two units of one model differ by about a pixel. With one \
      file, the first is the published profile in use for its display; none published exits 4. Profiles of two \
      displays exit 2. The exit status is 0 whether or not they agree; read `agrees`.
      """)

  @Argument(help: "A profile file; the published profile in use for its display when SECOND is omitted.")
  var first: String
  @Argument(help: "A second profile file, measured against FIRST.") var second: String?
  @Flag(help: "Print JSON.") var json = false

  func run() throws {
    let a = try loadValidProfile(first)
    let (reference, candidate): (Profile, Profile)
    if let second {
      (reference, candidate) = (a, try loadValidProfile(second))
    } else {
      guard let inUse = mostTrusted(Operations.profiles(in: []), for: a.key) else {
        throw NotchedError(.noProfile, "no profile published for \(a.key.described)")
      }
      (reference, candidate) = (inUse, a)
    }
    let comparison = try compareProfiles(reference, candidate)
    if json {
      printJSON(comparison.json)
    } else {
      print(comparison.text)
    }
  }
}

struct Receive: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Take the profile out of a submitted \"Submit a profile\" form's text, check it, and compare it.",
    discussion: """
      Reads the form's text on standard input, up to \(Operations.receiveLimit) bytes: its "### Profile file" section, \
      or the whole text when it has no section. The text is read, never run, and no path in it is used. A text that \
      is too long, not UTF-8, not JSON, of another schema, or that names a path or holds a second profile is refused \
      in one sentence, exit 1. The profile is compared with the published profile in use for its display, and \
      preferred.json must name that one when the two are of equal status or disagree, so the new one never takes \
      over quietly. With --into DIR the profile is written to DIR/<id>.json, the entry to DIR/preferred.json, and \
      DIR's profiles and preferred.json are the published ones compared with.
      """)

  @Argument(help: "-, for standard input.") var input: String
  @Option(help: "A folder of published profiles to write the profile and the preferred.json entry into.")
  var into: String?
  @Flag(help: "Print JSON.") var json = false

  func run() throws {
    guard input == "-" else { throw NotchedError(.usage, "receive reads standard input: give -") }
    var text: [UInt8] = []
    while text.count <= Operations.receiveLimit {
      let chunk = FileHandle.standardInput.readData(ofLength: 65536)
      if chunk.isEmpty { break }
      text += chunk
    }
    let published = try into.map(strictProfiles(in:)) ?? Operations.profiles(in: [])
    let preferred = try into.map { try PreferredProfiles.read(folder: $0) } ?? PreferredProfiles.published
    let received = try Operations.receive(text: text, published: published, preferred: preferred)
    let written = try into.map { try Operations.writeReceived(received, into: $0) }
    if json {
      printJSON(
        Operations.receiveJSON(received, file: written?.file, wrotePreferred: written?.wrotePreferred ?? false))
    } else {
      print(Operations.receiveText(received, file: written?.file, wrotePreferred: written?.wrotePreferred ?? false))
    }
  }
}

struct Fit: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Open Notched.app at the notch fit, or say how to build it when it is missing (macOS).",
    discussion: """
      Finds the app by its bundle id, \(FitLaunch.bundleIdentifier), which macOS knows once the app is in \
      /Applications or has been opened, and opens it with \(FitLaunch.fitLink.absoluteString), whether it is running \
      or not. Exits \(FitLaunch.appMissingExitStatus) when no app is found, naming the command that builds it, and 1 \
      when the app does not open. Off macOS it exits 2.
      """)

  @Flag(help: "Print JSON: {\"app\", \"build\", \"ok\", \"opened\"}.") var json = false

  func run() throws {
    #if canImport(AppKit)
      let launch = FitLaunch.run(
        locate: { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }, open: openWithWorkspace)
      if json {
        printJSON(launch.json)
      } else {
        let text = launch.text
        FileHandle.standardOutput.write(Data(text.stdout.utf8))
        FileHandle.standardError.write(Data(text.stderr.utf8))
      }
      if launch.exitStatus != 0 { terminate(launch.exitStatus) }
    #else
      throw NotchedError(.usage, "fit opens Notched.app, which needs macOS")
    #endif
  }
}

#if canImport(AppKit)
  /// What `NSWorkspace` hands back from another queue: the error of an open, once it is done.
  private final class OpenResult: @unchecked Sendable {
    var error: Error?
  }

  /// Opens `link` with the app at `app` and waits up to 30 s for macOS to say it did; throws its error.
  private func openWithWorkspace(_ link: URL, _ app: URL) throws {
    let done = DispatchSemaphore(value: 0)
    let result = OpenResult()
    // the handler runs on a queue of its own, so waiting here on the main thread does not block it
    NSWorkspace.shared.open([link], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, e in
      result.error = e
      done.signal()
    }
    guard done.wait(timeout: .now() + 30) == .success else {
      throw NotchedError(.file, "macOS did not open it within 30 s")
    }
    if let error = result.error { throw error }
  }
#endif

struct Target: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Draw the frames a camera session photographs, as PNG files.",
    discussion: """
      Draws the frames a camera session photographs; measures nothing. The session file gives the method, key, start \
      profile, and target parameters, and the frames are exactly those `reduce` reads: the edge target (edge.png), \
      and for photometry also dark.png and one phase-DX-DY.png per grid phase. Each is 8-bit greyscale at the \
      panel's size, 255 lit and 0 dark. The same session gives the same bytes. Show each frame one to one on the \
      panel and photograph it; the session lists the photos.
      """)

  @Argument(help: "The camera session file.") var session: String
  @Option(help: "The directory to write the frames in; created when missing.") var out: String
  @Flag(help: "Print a JSON summary of the layout and the frames.") var json = false

  func run() throws {
    let spec = try TargetSpec.decode(try JSONValue.parse(try readFile(session)))
    let base = URL(fileURLWithPath: session).deletingLastPathComponent()
    let start = try loadValidProfile(base.appendingPathComponent(spec.start).path)
    let plan = try targetPlan(spec, start: start)
    let directory = URL(fileURLWithPath: out, isDirectory: true)
    do {
      try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    } catch {
      throw NotchedError(.file, "cannot create \(out)")
    }
    var written: [(frame: TargetFrame, digest: String)] = []
    for frame in plan.frames {
      let levels = targetLevels(frame, plan: plan, panelWidth: spec.key.panelWidth, panelHeight: spec.key.panelHeight)
      let png = GreyscalePNG.encode(width: spec.key.panelWidth, height: spec.key.panelHeight, levels: levels)
      try writeOutput(png, to: directory.appendingPathComponent(frame.name).path)
      written.append((frame, SHA256.hash(png).prefixed))
    }
    if json {
      printJSON(summary(spec: spec, plan: plan, written: written))
    } else {
      for (frame, _) in written { print("\(frame.name)  \(describe(frame))") }
    }
  }

  private func describe(_ frame: TargetFrame) -> String {
    switch frame.role {
    case .edge: return "edge target"
    case .dark: return "dark frame"
    case .phase: return "grid phase dx \(frame.phase?.dx ?? 0), dy \(frame.phase?.dy ?? 0)"
    }
  }

  private func summary(spec: TargetSpec, plan: TargetPlan, written: [(frame: TargetFrame, digest: String)])
    -> JSONValue
  {
    func rect(_ r: PixelRect) -> JSONValue {
      .object(["x": .integer(r.x), "y": .integer(r.y), "width": .integer(r.width), "height": .integer(r.height)])
    }
    let layout = plan.layout
    var o: [String: JSONValue] = [
      "ok": .bool(true), "method": .string(spec.method.rawValue),
      "panel": .object(["width": .integer(spec.key.panelWidth), "height": .integer(spec.key.panelHeight)]),
      "layout": .object([
        "field": rect(layout.field),
        "fiducials": .array(layout.fiducials.map { .array([.number($0.x), .number($0.y)]) }),
        "fiducialSide": .integer(layout.fiducialSide), "sides": .array(layout.sides.map { .string($0) }),
      ]),
      "photometryArea": plan.photometryArea.map(rect) ?? .null,
    ]
    o["frames"] = .array(
      written.map { frame, digest in
        var f: [String: JSONValue] = [
          "file": .string(frame.name), "role": .string(frame.role.rawValue), "sha256": .string(digest),
        ]
        if let phase = frame.phase {
          f["dx"] = .integer(phase.dx)
          f["dy"] = .integer(phase.dy)
        }
        return .object(f)
      })
    return .object(o)
  }
}

struct Reduce: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract: "Reduce evidence to a profile: observer trial logs (.jsonl), or a camera session file.",
    discussion: """
      Observer trial logs of one display reduce together: one log gives status measured, logs from two or more days \
      may give corroborated. Observer profiles stay seed unless --panel gives a subpixel layout verified by a photo. \
      A camera session file names its photos relative to itself.
      """)

  @Argument(help: "Trial logs (.jsonl), or one camera session file.") var evidence: [String]
  @Option(name: .shortAndLong, help: "Where to write the profile; standard output when omitted.") var out: String?
  @Option(
    help:
      "A panel description (JSON): technology and subpixel layout with its verification. Observer trial logs only.")
  var panel: String?
  @Flag(help: "Print a JSON summary (the profile goes to --out).") var json = false

  func run() throws {
    guard let session = evidence.first else { throw NotchedError(.usage, "give trial logs or a session file") }
    if session.hasSuffix(".jsonl") { return try reduceLogs() }
    guard panel == nil else { throw NotchedError(.usage, "--panel applies to observer trial logs") }
    guard evidence.count == 1 else { throw NotchedError(.usage, "a camera session reduces one session file at a time") }
    let base = URL(fileURLWithPath: session).deletingLastPathComponent()
    let s = try Session.decode(try JSONValue.parse(try readFile(session)))
    let start = try loadValidProfile(base.appendingPathComponent(s.start).path)
    let load: EvidenceLoader = { name in
      let url = base.appendingPathComponent(name)
      #if canImport(NotchedMac)
        return try loadEvidenceImage(url)
      #else
        let bytes = try readFile(url.path)
        return (bytes, try readPFM(bytes))
      #endif
    }
    let r = try reduceSession(s, startProfile: start, load: load)
    let bytes = try r.profile.fileBytes()
    if json {
      guard out != nil else { throw NotchedError(.usage, "--json needs --out for the profile") }
      try writeOutput(bytes, to: out)
      var o: [String: JSONValue] = [
        "ok": .bool(true), "id": .string(r.profile.id), "digest": .string(r.profile.digest),
        "evidenceDigest": .string(r.profile.evidenceDigest ?? ""), "error": r.profile.json["error"]!,
        "vertices": .integer(r.profile.contour.count), "fixedStations": .integer(r.fixedStations),
      ]
      o.merge(statusJSON(r.profile)) { a, _ in a }
      printJSON(.object(o))
    } else {
      try writeOutput(bytes, to: out)
    }
  }
}

extension Reduce {
  func reduceLogs() throws {
    let logs = try evidence.map { try TrialLog.parse(try readFile($0)) }
    let description = try panel.map { try PanelConstruction.decodeFile(try readFile($0)) }
    let r = try reduceObserverLogs(logs, panel: description)
    func interval(_ i: Interval?) -> JSONValue {
      i.map { .object(["value": .number($0.value), "lower": .number($0.lower), "upper": .number($0.upper)]) } ?? .null
    }
    var o: [String: JSONValue] = [
      "ok": .bool(r.profile != nil), "eligibleStatus": .string(r.eligibleStatus.rawValue), "trials": .integer(r.trials),
      "statusCaps": .array(r.statusCaps.map(\.json)),
      "checks": .array(
        r.checks.map {
          .object([
            "name": .string($0.name), "passed": .bool($0.passed), "blocking": .bool($0.blocking),
            "detail": .string($0.detail),
          ])
        }),
      "width": interval(r.summary.width), "centre": interval(r.summary.centre),
      "lapseByBlock": .array(r.lapseByBlock.map(JSONValue.number)),
      "symmetry": .object([
        "chi2": .number(r.symmetry.chi2), "dof": .integer(r.symmetry.dof), "p": .number(r.symmetry.p),
      ]),
      "centred": .object(["z": .number(r.centred.z), "p": .number(r.centred.p)]),
    ]
    if let p = r.profile {
      o["id"] = .string(p.id)
      o["digest"] = .string(p.digest)
      o.merge(statusJSON(p)) { a, _ in a }
      if json {
        guard out != nil else { throw NotchedError(.usage, "--json needs --out for the profile") }
        try writeOutput(try p.fileBytes(), to: out)
        printJSON(.object(o))
        return
      }
      try writeOutput(try p.fileBytes(), to: out)
      if out != nil { printReport(r) }
      return
    }
    // the report object already says which checks failed; a second JSON object would not parse as one document
    let failed = r.checks.filter { $0.blocking && !$0.passed }.map(\.name).joined(separator: ", ")
    let failure = NotchedError(.profile, "no profile: blocking check failed: \(failed)")
    if json {
      o.merge(failure.json.objectValue!) { _, new in new }
      printJSON(.object(o))
      throw ExitCode(failure.exitStatus)
    }
    printReport(r)
    throw failure
  }

  func printReport(_ r: ObserverReport) {
    var lines = ["trials: \(r.trials); status the evidence supports: \(r.eligibleStatus.rawValue)"]
    for cap in r.statusCaps {
      lines.append("status capped at \(cap.status.rawValue): \(cap.reason.rawValue): \(cap.detail)")
    }
    if let w = r.summary.width {
      lines.append(String(format: "width %.3f px (95%%: %.3f to %.3f)", w.value, w.lower, w.upper))
    }
    if let c = r.summary.centre {
      lines.append(
        String(
          format: "centre %.3f px (95%%: %.3f to %.3f); centred on the panel: p %.3f", c.value, c.lower, c.upper,
          r.centred.p))
    }
    lines.append(String(format: "symmetry: χ² %.2f on %d, p %.3f", r.symmetry.chi2, r.symmetry.dof, r.symmetry.p))
    for c in r.checks { lines.append("\(c.passed ? "pass" : "FAIL") \(c.name): \(c.detail)") }
    FileHandle.standardError.write(Data((lines.joined(separator: "\n") + "\n").utf8))
  }
}

struct Export: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract:
      "Derive geometry from a profile: a coverage raster for a display mode (JSON or a greyscale PNG), row spans, or the outline (optionally offset) as SVG, SVG path data, or points.",
    discussion: """
      coverage and rows always print JSON.

      coverage-png writes the coverage as an 8-bit greyscale PNG the size of the framebuffer, 0 uncovered and 255 \
      covered; with --json it prints the derivation, bytes, and sha256 instead.

      svg writes the SVG document, svg-path the path data, and points JSON loops; with --json each prints one JSON \
      object with the derivation record, as the MCP server's export_path does.

      --offset is for svg, svg-path, and points only. Negative offsets need the --name=value form: --offset=-4.
      """)

  enum Format: String, ExpressibleByArgument, CaseIterable {
    case coverage, rows, svg
    case coveragePNG = "coverage-png"
    case svgPath = "svg-path"
    case points
  }

  @Argument(help: "A profile file or id; this display's best profile when omitted (macOS).") var profile: String?
  @Option(help: "A profile id, even when a file of that name exists; instead of PROFILE.") var id: String?
  @Option(help: "A directory of profiles to find PROFILE's id in, besides the published ones. May be repeated.")
  var profiles: [String] = []
  @OptionGroup var seeds: SeedOptions
  @Option(help: "coverage, coverage-png, rows, svg, svg-path, or points.") var format: Format
  @Option(
    help:
      "The framebuffer size for coverage and coverage-png, such as 3024x1964, at most \(Operations.maxRasterSide) px a side; the panel's own size when omitted."
  )
  var mode: String?
  @Option(help: "For svg, svg-path, and points: grow the outline by this many px (shrink when negative).") var offset:
    Double?
  @Flag(help: "Print one JSON object.") var json = false
  @Option(name: .shortAndLong, help: "Where to write; standard output when omitted.") var out: String?

  func run() throws {
    if offset != nil, [.coverage, .coveragePNG, .rows].contains(format) {
      throw NotchedError(.usage, "--offset applies to svg, svg-path, and points, not \(format.rawValue)")
    }
    let p = try chosenProfile(profile, id: id, directories: profiles, json: json, seeds: seeds)
    switch format {
    case .coverage, .coveragePNG:
      var m: DisplayMode?
      if let mode {
        guard let parsed = DisplayMode(mode) else { throw NotchedError(.usage, "--mode \(mode): use WIDTHxHEIGHT") }
        m = parsed
      }
      if format == .coveragePNG {
        let png = try Operations.coveragePNG(p, mode: m)
        if json {
          try writeOutput(try Operations.coveragePNGSummary(p, png).canonicalCompact() + [0x0a], to: out)
        } else {
          try writeOutput(png.bytes, to: out)
        }
        return
      }
      try writeOutput(try Operations.coverage(p, mode: m).canonicalPretty(), to: out)
    case .rows:
      try writeOutput(try Operations.rows(p).canonicalPretty(), to: out)
    case .svg, .svgPath, .points:
      let f = Operations.PathFormat(rawValue: format.rawValue)!
      if format == .svg && offset == nil && !json {
        // the contour itself, with the derivation record in the document's metadata
        try writeOutput(try Operations.svgDocument(p), to: out)
        return
      }
      let doc = try Operations.path(p, format: f, offset: offset ?? 0)
      if json || format == .points {
        try writeOutput(try doc.canonicalCompact() + [0x0a], to: out)
      } else {
        try writeOutput(Array((doc["data"]?.stringValue ?? "").utf8) + (format == .svgPath ? [0x0a] : []), to: out)
      }
    }
  }
}

struct ReleaseAssetsCommand: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "release-assets",
    abstract: "Write the release files of every published profile, or check a written set.",
    discussion: """
      --out DIR writes, for each profile in each --profiles DIR (the published profiles when omitted), its JSON, an SVG \
      outline, a coverage PNG, and a digests file, then SHA256SUMS over all of them. A profile with cut-out kind none \
      gets the JSON and the digests file only. The profile folder's dot-files and *.digests.json files are skipped. DIR is created when absent and must be empty (dot-files do not count). The same input gives the \
      same bytes. --check DIR rebuilds the set from the profile files in DIR and compares every file byte for byte; it \
      names each file that differs, is missing, or is extra; dot-files are ignored. Exactly one of --out and --check is needed.
      """)

  @Option(help: "Write the release files here; the folder is created when absent and must be empty.") var out: String?
  @Option(help: "Check the set written in this folder.") var check: String?
  @Option(
    help: "A profile folder to release from; the published profiles when omitted. May be repeated. Not with --check.")
  var profiles: [String] = []
  @Flag(help: "Print one JSON object.") var json = false

  func run() throws {
    switch (out, check) {
    case (let out?, nil): try write(to: out)
    case (nil, let check?):
      guard profiles.isEmpty else { throw NotchedError(.usage, "--profiles applies to --out, not --check") }
      try verify(check)
    default: throw NotchedError(.usage, "release-assets needs exactly one of --out DIR and --check DIR")
    }
  }

  private func write(to out: String) throws {
    let folders = try profileSources()
    let fm = FileManager.default
    var isDirectory: ObjCBool = false
    if fm.fileExists(atPath: out, isDirectory: &isDirectory) {
      guard isDirectory.boolValue else { throw NotchedError(.file, "--out \(out) is a file, not a folder") }
      guard let present = try? fm.contentsOfDirectory(atPath: out) else {
        throw NotchedError(.file, "cannot read the folder \(out)")
      }
      guard present.filter({ !$0.hasPrefix(".") }).isEmpty else {
        throw NotchedError(.usage, "--out \(out) is not empty: a release set is written into an empty folder")
      }
    }
    // each folder's files by name, the folders in the order given; with more than one folder a file is named with
    // its folder, so a message about two files says which folder each is in
    var sources: [(name: String, bytes: [UInt8])] = []
    for folder in folders {
      guard let present = try? fm.contentsOfDirectory(atPath: folder) else {
        throw NotchedError(.file, "cannot read the folder \(folder)")
      }
      let names = present.filter(ReleaseAssets.isProfileSource).sorted {
        Array($0.utf8).lexicographicallyPrecedes(Array($1.utf8))
      }
      sources += try names.map { name in
        let path = (folder as NSString).appendingPathComponent(name)
        return (name: folders.count > 1 ? path : name, bytes: try readFile(path))
      }
    }
    guard !sources.isEmpty else {
      throw NotchedError(.profile, "no profile .json files in \(folders.joined(separator: ", "))")
    }
    // everything is built and checked in memory before the first byte is written
    let files = try ReleaseAssets.build(sources)
    let built = Dictionary(uniqueKeysWithValues: files.map { ($0.name, $0.bytes) })
    let problems = ReleaseAssets.check(built)
    guard problems.isEmpty else {
      throw NotchedError(.file, "the built set fails its own check: " + problems.joined(separator: "; "))
    }
    do {
      try fm.createDirectory(atPath: out, withIntermediateDirectories: true)
    } catch {
      throw NotchedError(.file, "cannot create \(out)")
    }
    for f in files { try writeOutput(f.bytes, to: (out as NSString).appendingPathComponent(f.name)) }
    // the set was checked above, so equality with what was built is the whole read-back check
    guard try ReleaseAssetsCommand.read(out) == built else {
      throw NotchedError(.file, "the files written to \(out) do not read back as built")
    }
    let report = try ReleaseAssets.report(of: files)
    if json {
      printJSON(.object(["ok": .bool(true), "out": .string(out), "profiles": .array(report)]))
      return
    }
    for r in report {
      let id = r["id"]?.stringValue ?? ""
      if (r["omitted"]?.arrayValue ?? []).isEmpty {
        print("\(id): \(r["files"]?.arrayValue?.count ?? 0) files")
      } else {
        print("\(id): cutout kind none: profile JSON and digests only (no outline)")
      }
    }
  }

  private func verify(_ folder: String) throws {
    let problems = ReleaseAssets.check(try ReleaseAssetsCommand.read(folder))
    if json {
      printJSON(.object(["ok": .bool(problems.isEmpty), "problems": .array(problems.map(JSONValue.string))]))
    } else if problems.isEmpty {
      print("ok: \(folder) holds a complete, unchanged release set")
    } else {
      FileHandle.standardError.write(Data(problems.map { "notched: \($0)\n" }.joined().utf8))
    }
    if !problems.isEmpty { throw ExitCode(1) }
  }

  /// The profile folders: the ones named, or the published profiles' folder.
  private func profileSources() throws -> [String] {
    if !profiles.isEmpty { return profiles }
    guard let folder = Operations.publishedProfilesFolder else {
      throw NotchedError(.file, "the published profiles bundle is not found; give --profiles DIR")
    }
    return [folder]
  }

  /// Every file of `folder` by name, except dot-files (Finder writes `.DS_Store`); a sub-folder is an error (a
  /// release set is flat).
  static func read(_ folder: String) throws -> [String: [UInt8]] {
    guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else {
      throw NotchedError(.file, "cannot read the folder \(folder)")
    }
    var files: [String: [UInt8]] = [:]
    for name in names where !name.hasPrefix(".") {
      files[name] = try readFile((folder as NSString).appendingPathComponent(name))
    }
    return files
  }
}

struct TransformPoints: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "transform",
    abstract: "Move points between panel-px, framebuffer-px, display-pt, and global-pt by a display's geometry.",
    discussion: """
      Points are X,Y pairs. The geometry comes from an active display (--display, macOS) or is given as
      --geometry PANELWxPANELH,FBWxFBH,PTWxPTH[,ORIGINX,ORIGINY]. Negative coordinates need -- before them.
      """)

  @Option(help: "panel-px, framebuffer-px, display-pt, or global-pt.") var from: String
  @Option(help: "panel-px, framebuffer-px, display-pt, or global-pt.") var to: String
  @Option(help: "An active display's id, from identify.") var display: UInt32?
  @Option(help: "PANELWxPANELH,FBWxFBH,PTWxPTH[,ORIGINX,ORIGINY]") var geometry: String?
  @Flag(help: "Print JSON.") var json = false
  @Argument(help: "Points as X,Y.") var points: [String]

  func run() throws {
    guard let f = Operations.Space(rawValue: from), let t = Operations.Space(rawValue: to) else {
      throw NotchedError(.usage, "spaces are panel-px, framebuffer-px, display-pt, and global-pt")
    }
    guard let g = try displayGeometry(geometry: geometry, display: display) else {
      throw NotchedError(.usage, "give --display or --geometry")
    }
    let xy = try points.map { s -> [Double] in
      let v = s.split(separator: ",").map { Double($0) }
      guard v.count == 2, let x = v[0], let y = v[1] else { throw NotchedError(.usage, "point \(s): use X,Y") }
      return [x, y]
    }
    let doc = try Operations.transform(xy, from: f, to: t, geometry: g)
    if json {
      printJSON(doc)
    } else {
      for p in doc["points"]?.arrayValue ?? [] {
        print((p.arrayValue ?? []).map { String(format: "%.3f", $0.doubleValue ?? 0) }.joined(separator: ","))
      }
    }
  }

}

/// The display geometry a command was given, by `--geometry` text or an active `--display`; nil when neither.
private func displayGeometry(geometry: String?, display: UInt32?) throws -> DisplayGeometry? {
  if let geometry { return try parseGeometry(geometry) }
  if let display { return try Operations.displayGeometry(display) }
  return nil
}

private func parseGeometry(_ text: String) throws -> DisplayGeometry {
  let parts = text.split(separator: ",").map(String.init)
  func pair(_ s: String) -> (Double, Double)? {
    let v = s.lowercased().split(separator: "x").compactMap { Double($0) }
    return v.count == 2 ? (v[0], v[1]) : nil
  }
  guard parts.count == 3 || parts.count == 5, let panel = pair(parts[0]), let fb = pair(parts[1]),
    let pt = pair(parts[2])
  else { throw NotchedError(.usage, "--geometry: use PANELWxPANELH,FBWxFBH,PTWxPTH[,ORIGINX,ORIGINY]") }
  let origin = parts.count == 5 ? (Double(parts[3]), Double(parts[4])) : (0, 0)
  guard let ox = origin.0, let oy = origin.1 else { throw NotchedError(.usage, "--geometry: bad origin") }
  guard let panelWidth = Int(exactly: panel.0), let panelHeight = Int(exactly: panel.1),
    let framebufferWidth = Int(exactly: fb.0), let framebufferHeight = Int(exactly: fb.1)
  else { throw NotchedError(.usage, "--geometry: panel and framebuffer sizes are whole pixels") }
  return try Operations.geometry(
    from: .object([
      "panelWidth": .integer(panelWidth), "panelHeight": .integer(panelHeight),
      "framebufferWidth": .integer(framebufferWidth), "framebufferHeight": .integer(framebufferHeight),
      "pointWidth": .number(pt.0), "pointHeight": .number(pt.1), "originX": .number(ox), "originY": .number(oy),
    ]))
}

struct ValidateShape: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "validate-shape",
    abstract:
      "Compare a drawn shape (SVG path data, an SVG file, or a picture of it) with a profile's outline, within a tolerance.",
    discussion: """
      Exit status 3 when the shape departs from the outline by more than the tolerance. --image traces the outline of \
      the largest area of the --ink colour (hex, sRGB) in a picture and needs macOS (ImageIO): the picture is \
      converted to sRGB first, an untagged one is read as sRGB, and colours outside sRGB are clipped. Pixel (i, j) of \
      a picture is the square [i, i+1) × [j, j+1) of --space, its top-left at that space's origin.
      """)

  @Argument(help: "A profile file or id; this display's best profile when omitted (macOS).") var profile: String?
  @Option(help: "A profile id, even when a file of that name exists; instead of PROFILE.") var id: String?
  @Option(help: "A directory of profiles to find PROFILE's id in, besides the published ones. May be repeated.")
  var profiles: [String] = []
  @OptionGroup var seeds: SeedOptions
  @Option(help: "An SVG file whose first path is the shape.") var shape: String?
  @Option(help: "SVG path data.") var path: String?
  @Option(help: "A picture of the shape (macOS): the outline of its ink is the shape.") var image: String?
  @Option(help: "The ink's colour in sRGB, RRGGBB, for --image.") var ink: String?
  @Option(help: "How far from the ink colour a pixel counts as ink, in 8-bit RGB units, for --image (default 16).")
  var inkTolerance: Double?
  @Option(help: "Only trace inside X,Y,W,H, in picture pixels, for --image.") var region: String?
  @Option(help: "The shape's space: panel-px, framebuffer-px, display-pt, or global-pt (a picture: first two).")
  var space = Operations.Space.panel.rawValue
  @Option(help: "An active display's id, from identify, only with a space other than panel-px.") var display: UInt32?
  @Option(help: "PANELWxPANELH,FBWxFBH,PTWxPTH[,ORIGINX,ORIGINY]; only with a space other than panel-px.") var geometry:
    String?
  @Option(help: "The largest acceptable distance, panel pixels.") var tolerance = 0.5
  @Flag(help: "Print JSON.") var json = false

  func run() throws {
    // first, so that --image gives the same answer on Linux whatever else is wrong
    if image != nil, !Operations.canReadImages { throw NotchedError(.usage, Operations.imageNeedsMacOS) }
    let p = try chosenProfile(profile, id: id, directories: profiles, json: json, seeds: seeds)
    guard let sp = Operations.Space(rawValue: space) else {
      throw NotchedError(.usage, "spaces are panel-px, framebuffer-px, display-pt, and global-pt")
    }
    if sp == .panel, display != nil || geometry != nil {
      throw NotchedError(.usage, Operations.geometryNotForPanel)
    }
    let g = sp == .panel ? nil : try displayGeometry(geometry: geometry, display: display)
    let doc: JSONValue
    if let image {
      guard shape == nil, path == nil else { throw NotchedError(.usage, "give one of --image, --shape, and --path") }
      guard let ink else { throw NotchedError(.usage, "--image needs --ink RRGGBB") }
      doc = try Operations.validateShape(
        p, imageFile: image, ink: ink, inkTolerance: inkTolerance ?? Operations.defaultInkTolerance,
        region: try region.map(parseRegion),
        tolerance: tolerance, space: sp, geometry: g)
    } else {
      guard ink == nil, inkTolerance == nil, region == nil else {
        throw NotchedError(.usage, "--ink, --ink-tolerance, and --region go with --image")
      }
      let text: String
      if let shape {
        text = String(decoding: try readFile(shape), as: UTF8.self)
      } else if let path {
        text = path
      } else {
        throw NotchedError(.usage, "give --shape FILE, --path DATA, or --image FILE")
      }
      doc = try Operations.validateShape(p, shape: text, tolerance: tolerance, space: sp, geometry: g)
    }
    if json {
      printJSON(doc)
    } else {
      let within = doc["within"]?.boolValue ?? false
      print(
        String(
          format: "%@: largest distance %.3f px from %@ (tolerance %.3f)", within ? "within" : "outside",
          doc["maxDeviation"]?.doubleValue ?? 0, p.id, tolerance))
      for (k, v) in (doc["segments"]?.objectValue ?? [:]).sorted(by: { $0.key < $1.key }) {
        print(String(format: "  %@ %.3f px", k, v.doubleValue ?? 0))
      }
      if let traced = doc["traced"], let blobs = traced["blobs"]?.intValue {
        print(
          "traced \(traced["vertices"]?.intValue ?? 0) vertices; \(blobs) ink area\(blobs == 1 ? "" : "s"), largest traced"
        )
      }
      if let note = doc["note"]?.stringValue { print("note: \(note)") }
    }
    if doc["within"]?.boolValue != true { throw ExitCode(ExitStatus.outsideTolerance) }
  }
}

/// `X,Y,W,H`: whole pixels.
private func parseRegion(_ text: String) throws -> PixelRect {
  try Operations.pixelRegion(
    text.split(separator: ",", omittingEmptySubsequences: false).map { Int($0) }, named: "--region \(text)")
}

struct Design: ParsableCommand {
  static let configuration = CommandConfiguration(
    abstract:
      "Design geometry from a profile: segments, offsets by both methods, a ring, a smooth union, clearance, and fits.",
    discussion: """
      Negative offsets need the --name=value form: --offsets=-4,8,32. Every result names the profile and carries its \
      status; a seed stays a seed.
      """)

  @Argument(help: "A profile file or id; this display's best profile when omitted (macOS).") var profile: String?
  @Option(help: "A profile id, even when a file of that name exists; instead of PROFILE.") var id: String?
  @Option(help: "A directory of profiles to find PROFILE's id in, besides the published ones. May be repeated.")
  var profiles: [String] = []
  @OptionGroup var seeds: SeedOptions
  @Option(help: "Offsets in px, comma separated; negative shrinks.") var offsets = "-4,4,8,16,32"
  @Option(help: "A ring between two offsets: INNER,OUTER.") var ring: String?
  @Option(help: "A disc to join to the cut-out: X,Y,RADIUS in panel px.") var disc: String?
  @Option(help: "The smooth union's blend radius, px.") var blend = 8.0
  @Option(help: "The clearance for free rectangles, px.") var clearance = 4.0
  @Flag(help: "Fit the superellipse, two-radius, and Bézier models; the circle, stadium, and Bézier models for a hole.")
  var fit = false
  @Option(help: "Write an SVG preview here.") var svg: String?
  @Flag(help: "Print one JSON object.") var json = false

  func numbers(_ text: String, _ name: String, count: Int? = nil) throws -> [Double] {
    let v = text.split(separator: ",").map { Double($0.trimmingCharacters(in: .whitespaces)) }
    guard !v.isEmpty, v.allSatisfy({ $0 != nil }), count == nil || v.count == count else {
      throw NotchedError(.usage, "--\(name) \(text): expected \(count.map { "\($0) " } ?? "")comma-separated numbers")
    }
    return v.map { $0! }
  }

  func run() throws {
    let p = try chosenProfile(profile, id: id, directories: profiles, json: json, seeds: seeds)
    let c = try NotchContour(profile: p)
    let distances = try numbers(offsets, "offsets")
    let polygon = try c.offsets(distances, method: .polygon)
    let field = try c.offsets(distances, method: .distanceField)
    let agreement = zip(polygon, field).map { hausdorff($0.loops, $1.loops) }
    var ringShape: RingShape?
    if let ring {
      let r = try numbers(ring, "ring", count: 2)
      ringShape = try c.ring(inner: r[0], outer: r[1])
    }
    var union: FieldShape?
    if let disc {
      let d = try numbers(disc, "disc", count: 3)
      union = try c.smoothUnion(with: Disc(centre: Point(x: d[0], y: d[1]), radius: d[2]), radius: blend)
    }
    let rects = try c.freeRectangles(clearance: clearance)
    let isHole = c.isClosed || c.profile.resolvedCutout.kind == .hole
    let models = fit && !isHole ? try ModelFit.Kind.allCases.map { try c.fitModel($0) } : []
    let holes = fit && isHole ? try HoleModelFit.Kind.allCases.map { try c.fitHole($0) } : []
    let bezier = fit ? try c.fitBezier() : nil

    if let svg { try writeOutput(Array(try preview(c, polygon, ringShape, union, rects, bezier).utf8), to: svg) }

    if json {
      func rect(_ r: Rect<PanelPixels>) -> JSONValue {
        .object(["x": .number(r.x), "y": .number(r.y), "width": .number(r.width), "height": .number(r.height)])
      }
      var doc: [String: JSONValue] = [
        "ok": .bool(true), "profile": .string(p.id), "digest": .string(p.digest),
        "residual": .object(["rms": .number(c.residual.rms), "max": .number(c.residual.max)]),
        "segments": .array(
          c.segments.map {
            .object([
              "name": .string($0.name), "from": .number($0.range.lowerBound), "to": .number($0.range.upperBound),
              "meanCurvature": .number($0.meanCurvature), "peakCurvature": .number($0.peakCurvature),
            ])
          }),
        "length": .number(c.arcLength(from: 0, to: c.length)),
        "offsets": .array(
          polygon.indices.map { i in
            .object([
              "distance": .number(distances[i]), "area": .number(area(polygon[i].loops)),
              "maxDeviation": .object([
                "polygon": .number(polygon[i].maxDeviation), "distanceField": .number(field[i].maxDeviation),
              ]),
              "agreement": .number(agreement[i]), "derivation": polygon[i].derivation.json,
            ])
          }),
        "freeRectangles": .array(rects.map { .object(["side": .string($0.side.rawValue), "rect": rect($0.rect)]) }),
      ]
      doc.merge(statusJSON(p)) { $1 }
      if let ringShape {
        doc["ring"] = .object([
          "area": .number(area(ringShape.loops)), "maxDeviation": .number(ringShape.maxDeviation),
          "derivation": ringShape.derivation.json,
        ])
      }
      if let union {
        doc["union"] = .object([
          "loops": .integer(union.loops.count), "area": .number(area(union.loops)),
          "maxDeviation": .number(union.maxDeviation), "derivation": union.derivation.json,
        ])
      }
      if fit {
        doc["fits"] = .array(
          models.map { m in
            .object([
              "kind": .string(m.kind.rawValue), "maxDeviation": .number(m.maxDeviation), "rms": .number(m.rms),
              "model": m.derivation.parameters["model"] ?? .null,
            ])
          }
            + holes.map { m in
              .object([
                "kind": .string(m.kind.rawValue), "maxDeviation": .number(m.maxDeviation), "rms": .number(m.rms),
                "model": m.derivation.parameters["model"] ?? .null,
              ])
            }
            + (bezier.map {
              [
                .object([
                  "kind": .string("bezier"), "curves": .integer($0.curves.count),
                  "maxDeviation": .number($0.maxDeviation),
                ])
              ]
            } ?? []))
      }
      printJSON(.object(doc))
      return
    }

    var lines = ["\(p.id): status \(p.status.rawValue)\(p.status.isAuthoritative ? "" : ", not authoritative")"]
    lines.append(String(format: "spline residual: rms %.3f px, max %.3f px", c.residual.rms, c.residual.max))
    for s in c.segments {
      lines.append(
        String(
          format: "%@ %.2f to %.2f px, mean curvature %.4f /px", s.name, s.range.lowerBound, s.range.upperBound,
          s.meanCurvature))
    }
    for i in polygon.indices {
      lines.append(
        String(
          format:
            "offset %+.2f px: area %.1f px², deviation %.4f (polygon) %.4f (distance field), methods agree within %.4f px",
          distances[i], area(polygon[i].loops), polygon[i].maxDeviation, field[i].maxDeviation, agreement[i]))
    }
    if let ringShape {
      lines.append(
        String(format: "ring %.2f to %.2f px: area %.1f px²", ringShape.inner, ringShape.outer, area(ringShape.loops)))
    }
    if let union {
      lines.append(
        String(
          format: "smooth union, blend %.2f px: %d loop(s), area %.1f px², deviation %.4f px", blend, union.loops.count,
          area(union.loops), union.maxDeviation))
    }
    for r in rects {
      lines.append(
        String(
          format: "free %@ at %.2f px clearance: x %.3f, y %.3f, %.3f × %.3f px", r.side.rawValue, clearance, r.rect.x,
          r.rect.y, r.rect.width, r.rect.height))
    }
    for m in models {
      let v = m.model
      lines.append(
        String(
          format:
            "fit %@: left %.3f, right %.3f, depth %.3f, corner %.3f (n %.3f), shoulder %.3f; max deviation %.3f px",
          m.kind.rawValue, v.left, v.right, v.depth, v.cornerRadius, v.exponent, v.shoulderRadius, m.maxDeviation))
    }
    for m in holes {
      let fitted: String
      switch m.model {
      case .circle(let c, let r):
        fitted = String(
          format: "%@centre %.3f, %.3f, radius %.3f", m.kind == .stadium ? "no straight part, " : "", c.x, c.y, r)
      case .stadium(let c, let l, let r, let angle):
        fitted = String(
          format: "centre %.3f, %.3f, half length %.3f, radius %.3f, angle %.3f°", c.x, c.y, l, r, angle * 180 / .pi)
      }
      lines.append(String(format: "fit %@: %@; max deviation %.3f px", m.kind.rawValue, fitted, m.maxDeviation))
    }
    if let bezier {
      lines.append(
        String(format: "fit bezier: %d curves, max deviation %.3f px", bezier.curves.count, bezier.maxDeviation))
    }
    print(lines.joined(separator: "\n"))
  }

  func preview(
    _ c: NotchContour, _ offsets: [OffsetShape], _ ring: RingShape?, _ union: FieldShape?, _ rects: [FreeRectangle],
    _ bezier: BezierFit?
  ) throws -> String {
    let reach = max(16, (offsets.map(\.distance).max() ?? 0) + 16)
    let xs = c.curve.map(\.x)
    let top = c.isClosed ? max(0, c.verticalExtent.lowerBound - reach) : 0
    let view = Rect<PanelPixels>(
      x: xs.min()! - reach, y: top, width: xs.max()! - xs.min()! + 2 * reach, height: c.depth + reach - top)
    var layers: [SVGLayer] = []
    for r in rects where r.side == .left || r.side == .right || r.side == .above {
      layers.append(
        SVGLayer(
          DesignPath(loops: [
            [
              Point(x: r.rect.minX, y: r.rect.minY), Point(x: r.rect.maxX, y: r.rect.minY),
              Point(x: r.rect.maxX, y: r.rect.maxY), Point(x: r.rect.minX, y: r.rect.maxY),
            ]
          ]), fill: "#d8ecd8", label: "free-\(r.side.rawValue)"))
    }
    if let ring { layers.append(SVGLayer(ring.path, fill: "#f2c879", label: "ring")) }
    if let union { layers.append(SVGLayer(union.path, fill: "#9fc3e8", label: "smooth-union")) }
    layers.append(SVGLayer(try c.offset(0).path, fill: "#000000", label: "cut-out"))
    for o in offsets {
      layers.append(
        SVGLayer(
          o.path, stroke: o.distance < 0 ? "#e05050" : "#2060c0", strokeWidth: 0.3, label: "offset \(o.distance)"))
    }
    if let bezier { layers.append(SVGLayer(bezier.path, stroke: "#20a040", strokeWidth: 0.2, label: "bezier")) }
    let palette = ["#ff8c00", "#00b4c8", "#c040c0", "#80c000"]
    for (i, s) in c.segments.enumerated() {
      let pts = stride(from: s.range.lowerBound, through: s.range.upperBound, by: 0.25).map { c.point(at: $0) }
      layers.append(
        SVGLayer(
          DesignPath(elements: [.move(pts[0])] + pts.dropFirst().map { .line($0) }), stroke: palette[i % palette.count],
          strokeWidth: 0.8, label: s.name))
    }
    let doc = try svgDocument(layers: layers, viewBox: view, scale: 2, background: "#ffffff")
    let meta = String(
      decoding: try JSONValue.object([
        "profile": .string(c.profile.id), "digest": .string(c.profile.digest), "status": .string(c.status.rawValue),
      ]).canonicalCompact(), as: UTF8.self)
    return doc.replacingOccurrences(of: "<rect ", with: "<metadata>\(meta)</metadata>\n<rect ")
  }
}

/// The options of `models` and of its earlier name, `coverage`.
struct ModelsOptions: ParsableArguments {
  @Flag(help: "Print the table as Markdown: the text of docs/coverage.md.") var markdown = false
  @Flag(help: "Print JSON.") var json = false
  @Option(help: "A catalogue file; the published catalogue when omitted.") var catalogue: String?
  @Option(help: "A directory of profiles to count, besides the published ones. May be repeated.") var profiles:
    [String] = []
  @Option(help: "A directory of reported-geometry records to count. May be repeated.") var records: [String] = []
  @Argument(help: .hidden) var unexpected: [String] = []

  func run() throws {
    guard unexpected.isEmpty else {
      throw NotchedError(
        .usage,
        "models takes no argument, but got \(unexpected.joined(separator: " ")); for the covered fraction of a profile's pixels use: notched export PROFILE --format coverage"
      )
    }
    guard markdown != json else {
      throw NotchedError(.usage, "models needs exactly one of --markdown and --json")
    }
    let coverage = try Operations.modelCoverage(
      catalogue: catalogue, profileDirectories: profiles, recordDirectories: records)
    if json {
      printJSON(coverage.json)
    } else {
      FileHandle.standardOutput.write(Data(coverage.markdown.utf8))
    }
  }
}

struct Models: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "models",
    abstract:
      "Print which catalogued Mac models have profiles and records (not a coverage raster: see export --format coverage).",
    discussion: """
      Exactly one of --markdown and --json. The table has a row for every model in the catalogue, with the best \
      profile for it and the records held, counted by distinct record ids, OS builds, and modes, never devices. \
      Profiles and records that match no catalogue row are listed apart. The catalogue's expected kind and panel \
      size are documentary, from cited sources, and decide nothing about geometry. The catalogue is the published \
      one unless --catalogue names a file; --profiles adds to the published profiles; no record is published, so \
      --records names the folders to read. An invalid .json file in a folder is an error. The command takes no \
      profile: for the covered fraction of a profile's pixels, use export PROFILE --format coverage. `coverage` is the \
      earlier name of this command and still works for one release.
      """)

  @OptionGroup var options: ModelsOptions

  func run() throws { try options.run() }
}

/// `coverage`, the earlier name of `models`; hidden, and removed after one release.
struct Coverage: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "coverage", abstract: "The earlier name of models.", shouldDisplay: false)

  @OptionGroup var options: ModelsOptions

  func run() throws { try options.run() }
}

/// `notched mcp`: the geometry MCP server over standard input and output, as `notched-mcp` runs it.
struct Mcp: ParsableCommand {
  static let configuration = CommandConfiguration(
    commandName: "mcp",
    abstract: "Run the geometry MCP server over standard input and output (the same server as notched-mcp).",
    discussion: """
      One JSON-RPC message per line in, one response per line out; diagnostics go to standard error. It ends when its \
      input does. No tool captures the screen, so the server needs no Screen Recording permission. With --root, a \
      profile, image, or record path a tool call names must be inside one of those folders. `notched-mcp` stays as \
      an alias of this command.
      """)

  @Option(help: "A directory of profiles to search besides the published ones. May be repeated.") var profiles:
    [String] = []
  @OptionGroup var seeds: SeedOptions
  @Option(
    help:
      "A folder that a tool's profile, image, or record path must be inside, after .. and symbolic links are resolved; a path outside every --root is refused. May be repeated. Without it, any readable path."
  ) var root: [String] = []

  func run() throws {
    serveMCP(profileDirectories: profiles, seeds: try seeds.source(), roots: root.isEmpty ? nil : try PathRoots(root))
  }
}

extension Identify: JSONOutput {}
extension Doctor: JSONOutput {}
extension Show: JSONOutput {}
extension Validate: JSONOutput {}
extension Report: JSONOutput {}
extension Compare: JSONOutput {}
extension CompareProfiles: JSONOutput {}
extension Receive: JSONOutput {}
extension Contribute: JSONOutput {}
extension Target: JSONOutput {}
extension Reduce: JSONOutput {}
extension Export: JSONOutput {}
extension ReleaseAssetsCommand: JSONOutput {}
extension TransformPoints: JSONOutput {}
extension ValidateShape: JSONOutput {}
extension Design: JSONOutput {}
extension Models: JSONOutput { var json: Bool { options.json } }
extension Coverage: JSONOutput { var json: Bool { options.json } }
