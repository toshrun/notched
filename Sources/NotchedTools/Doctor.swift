// `notched doctor`: this Mac, the profile that applies to it, and what to do next, in plain words. One report type
// serves the text and the JSON, and it is built from a reported-geometry record, so it also runs on a record file
// anywhere. Matching a profile to a display is `Operations.matchingProfiles`, the code `identify` uses too.
import Foundation
import NotchedCore
import NotchedDesign
import NotchedProfiles

/// What a display's cut-out is and how far to trust the answer, from the profile that applies and the model catalogue.
/// One rule for `doctor` and `identify`, so the command line and the MCP server say the same.
public struct CutoutAnswer: Equatable, Sendable {
  /// The cut-out's kind; nil, written `unknown`, when macOS reports a rectangle, no profile matches, and a source
  /// describes a hole, so the kind of what macOS reports is unknown (see `statedKind`).
  public let kind: CutoutKind?
  /// A profile's status, `measured` for a model stated to have no cut-out, else `systemReported`.
  public let trust: String
  /// The catalogue's sources for a no-cut-out answer or for `statedKind`; empty otherwise.
  public let sources: [String]
  /// The kind a source states when it differs from what macOS reports and no profile settles it: a hole, where macOS
  /// reports a rectangle. Nil otherwise. Read from the catalogue to say so, never to shape an outline.
  public let statedKind: CutoutKind?
  /// Whether the display is the Mac's own. An external display never has a catalogue row to state its cut-out, so none
  /// is ever unknown.
  private let isBuiltIn: Bool
  /// Whether a profile matches or the catalogue states a cut-out for the model, so the cut-out is not unknown.
  private let isStated: Bool

  /// The answer for `key`. A display that reports a cut-out has the kind of its most trusted `profile`, or a
  /// `systemReported` notch. One that reports none has no cut-out: `measured` when a profile states none or the
  /// catalogue does for the model, `systemReported` otherwise.
  public init(
    key: ProfileKey, reportsCutout: Bool, profile: Profile?, catalogue: ModelCatalogue?, isBuiltIn: Bool = true
  ) {
    self.isBuiltIn = isBuiltIn
    isStated = profile != nil || catalogue?.statesCutout(for: key.modelIdentifier) == true
    let expected = catalogue?.model(key.modelIdentifier)?.expectedCutout
    let holeStated = profile == nil && isBuiltIn && reportsCutout && expected?.kind == .hole
    statedKind = holeStated ? .hole : nil
    if let profile, reportsCutout || profile.resolvedCutout.kind == .noCutout {
      kind = profile.resolvedCutout.kind
      trust = profile.resolvedCutout.kind == .noCutout ? "measured" : profile.status.rawValue
      sources = []
    } else if holeStated {
      kind = nil
      trust = "systemReported"
      sources = expected?.sources ?? []
    } else if reportsCutout {
      kind = .notch
      trust = "systemReported"
      sources = []
    } else if let sources = catalogue?.noCutoutSources(for: key.modelIdentifier) {
      kind = .noCutout
      trust = "measured"
      self.sources = sources
    } else {
      kind = .noCutout
      trust = "systemReported"
      sources = []
    }
  }

  /// The sources named in one line: `a`, `a and b`, `a, b and c`.
  var statedSourcesText: String {
    sources.count < 2 ? sources.joined() : sources.dropLast().joined(separator: ", ") + " and " + sources.last!
  }

  /// A model stated to have no cut-out: nothing to profile, so no profile is missing.
  public var isKnownNone: Bool { kind == .noCutout && trust == "measured" }

  /// A display with no cut-out, stated or unstated: there is no cut-out to profile, so no profile is missing. Not a
  /// display that reports none while a profile or the catalogue states a notch or hole for the model: that one
  /// needs a profile, and macOS gives no rectangle to fall back to.
  public var hasNothingToProfile: Bool { kind == .noCutout && (trust == "measured" || !isStated) }

  /// A display that reports no cut-out while the catalogue states one for the model, with no profile to give it.
  public var reportsNoneButStatesOne: Bool { kind == .noCutout && trust == "systemReported" && isStated }

  /// The Mac's own display reports no cut-out and nobody has stated one either way: no profile, no catalogue statement.
  /// Not the same as a missing profile, which a Mac with a known cut-out lacks, and never true of an external display.
  public var isUnknown: Bool { isBuiltIn && !isStated && kind == .noCutout && trust == "systemReported" }

  /// `{"kind", "trust", "sources", "unknown"}`, and `"statedKind"` when a source states a kind that macOS's rectangle
  /// leaves unknown. `kind` reads `unknown` then, and `sources` are the ones that state `statedKind`.
  public var json: JSONValue {
    var fields: [String: JSONValue] = [
      "kind": .string(kind?.rawValue ?? "unknown"), "trust": .string(trust),
      "sources": .array(sources.map(JSONValue.string)), "unknown": .bool(isUnknown),
    ]
    if let statedKind { fields["statedKind"] = .string(statedKind.rawValue) }
    return .object(fields)
  }
}

/// What `notched doctor` says about one display: where it is, which profile applies, and the one next step.
public struct DoctorReport: Equatable, Sendable {
  public let key: ProfileKey
  public let osVersion: String
  public let osBuild: String
  /// The rectangle macOS reports for the cut-out, in panel pixels; nil when it reports none.
  public let reportedRectangle: Rect<PanelPixels>?
  /// The most trusted profile for the display; nil when none matches.
  public let profile: Profile?
  /// The display's cut-out and how far to trust it.
  public let cutout: CutoutAnswer
  /// The top inset macOS reports, in points: the safe area under the top edge, 0 with no cut-out.
  public let safeAreaTop: Double
  /// The display outline macOS reports, or why it could not be read; nil when no read was tried (a record file, or a
  /// platform without macOS), which leaves the report as it was.
  public let outline: Result<ScreenOutline, OutlineFailure>?
  /// Why `profile` was used when it is a person's own seed: it answers before a published `seed`; nil otherwise.
  public let why: String?

  /// What the report says when `profile` is the person's own seed.
  public static let ownSeedWhy =
    "your own seed from the seeds folder, which answers before a published seed and yields only to a published measured profile"

  /// The exit status of a command line that reports a Mac with no matching profile; 0 when one matches, and for a
  /// display with no cut-out, which has no profile to find.
  public static let noProfileExitStatus: Int32 = ExitStatus.noProfile

  public init(
    record: ReportedGeometry, profiles: [Profile], catalogue: ModelCatalogue? = BundledCatalogue.catalogue,
    outline: Result<ScreenOutline, OutlineFailure>? = nil, seeds: [Profile] = []
  ) {
    self.outline = outline
    key = record.key
    osVersion = record.os.version
    osBuild = record.os.build
    reportedRectangle = record.cutoutRectangle
    let chosen = mostTrusted(profiles, for: record.key)
    profile = chosen
    why = chosen.flatMap { c in seeds.contains { $0.digest == c.digest } ? Self.ownSeedWhy : nil }
    cutout = CutoutAnswer(
      key: record.key, reportsCutout: record.cutoutRectangle != nil, profile: profile, catalogue: catalogue)
    safeAreaTop = record.safeAreaInsets.top
  }

  public var exitStatus: Int32 { noProfileFailure == nil ? ExitStatus.ok : Self.noProfileExitStatus }

  /// The failure the command line ends with: a Mac with a cut-out and no profile; nil otherwise.
  public var noProfileFailure: NotchedError? {
    profile == nil && !cutout.hasNothingToProfile
      ? NotchedError(.noProfile, "no profile published for \(key.modelIdentifier)") : nil
  }

  /// What the profile's status is good for, in plain words.
  public var goodFor: String {
    if cutout.isKnownNone {
      return "No cut-out: the top edge is plain, the safe area under it is 0, and nothing needs measuring."
    }
    if profile == nil && cutout.statedKind != nil {
      return
        "Cut-out kind unknown: macOS reports a rectangle, which is not the real shape; the outline is that rectangle and nothing here is measured."
    }
    if profile == nil && cutout.isUnknown {
      return
        "Cut-out unknown: macOS reports none and no profile or catalogue row states it; the outline is the plain top edge macOS reports."
    }
    guard let profile else {
      if cutout.reportsNoneButStatesOne {
        return
          "No cut-out reported: macOS reports none, but the catalogue states one for this model; no outline is known and nothing here is measured."
      }
      return
        "The outline falls back to the rectangle macOS reports, which has square corners and is not the real shape; nothing here is measured."
    }
    switch profile.status {
    case .reported:
      return "Only what macOS reports: a rectangle, never the real outline."
    case .seed:
      return
        "A hand fit or other starting point: good for drawing near the notch by eye, not for an exact outline, a mask, or a screenshot copy."
    case .measured:
      return "One measured session: good for outlines and masks within its stated error."
    case .corroborated:
      return "Two sessions or methods agree: good for outlines and masks within the stated error."
    case .validated:
      return "Corroborated, with the method's error confirmed against a known shape: the strongest status."
    }
  }

  /// The one next step.
  public var next: String {
    if cutout.isKnownNone { return "Nothing: place content from the top edge, with no special case." }
    if profile == nil && cutout.statedKind != nil {
      return
        "A source describes a hole (\(cutout.statedSourcesText)) and a hole fit is the next step: notched fit"
    }
    if profile == nil && cutout.isUnknown {
      return "Cut-out unknown: macOS reports none and the catalogue does not state it; nothing to profile."
    }
    guard let profile else {
      // Notched shows no fit card where macOS reports no cut-out, so `fit` is a dead end there
      if cutout.reportsNoneButStatesOne { return "Send what macOS reports: notched report --contribute" }
      return "Fit it by hand: notched fit"
    }
    switch profile.status {
    case .reported, .seed: return "Measure it properly: docs/measuring.md"
    case .measured, .corroborated, .validated:
      return "Use it: notched export \(profile.id) --format svg-path"
    }
  }

  /// The plain-words report, four lines, and a `Why:` line after `Profile:` when the profile is the person's own seed.
  public var text: String {
    let panel = "\(key.modelIdentifier), panel \(key.panelWidth)×\(key.panelHeight), macOS \(osVersion) (\(osBuild))"
    let profileLine =
      profile.map(Operations.profileLine)
      ?? (cutout.isKnownNone
        ? "none needed: no cut-out"
        : cutout.isUnknown ? "none needed: cut-out unknown" : "none published for \(key.modelIdentifier)")
    return
      (["This Mac: \(panel)"] + outlineLines + [
        "Profile: \(profileLine)"
      ] + (why.map { ["Why: \($0)"] } ?? []) + [
        "Good for: \(goodFor)",
        "Next: \(next)",
      ]).joined(separator: "\n")
  }

  /// The lines about the display outline: none when no read was tried. What macOS reports is `reported`, never
  /// measured, so the lines say where it came from and never raise the profile's status.
  var outlineLines: [String] {
    guard let outline else { return [] }
    switch outline {
    case .failure(let why):
      return ["Outline: not read (\(Self.reason(why))); the start values fall back to the reported rectangle"]
    case .success(let o):
      func one(_ piece: OutlinePiece) -> String {
        let name = piece.name.rawValue.replacingOccurrences(of: " corner", with: "")
        return "\(name) \(Self.shapeText(piece.shape))"
      }
      var lines = [
        "Outline: reported by macOS (bezelPath, build \(o.source.osBuild), scale \(Self.fixed(o.source.scale, 3))), "
          + "largest fit deviation \(Self.fixed(o.pieces.map(\.maxDeviation).max() ?? 0, 2)) px",
        "Screen corners: \([o.topLeft, o.topRight, o.bottomLeft, o.bottomRight].map(one).joined(separator: "; "))",
        "Notch: x \(Self.fixed(o.notchLeft, 1))...\(Self.fixed(o.notchRight, 1)) px, depth \(Self.fixed(o.notchDepth, 1)) px; "
          + [o.leftShoulder, o.rightShoulder, o.leftLowerCorner, o.rightLowerCorner].map(one).joined(separator: "; "),
      ]
      if let reportedRectangle {
        let d = o.notchOffset(from: reportedRectangle)
        lines.append(
          "Notch vs macOS areas: left \(Self.signed(d.left)) px, right \(Self.signed(d.right)) px")
      }
      return lines
    }
  }

  /// Why no outline was read, naming the selector macOS answers to; `OutlineFailure.description` leaves it out, so
  /// that no product an app links holds its name.
  static func reason(_ failure: OutlineFailure) -> String {
    switch failure {
    case .noPath: "the screen has no bezelPath"
    case .notBezierPath: "bezelPath is not an NSBezierPath"
    default: failure.description
    }
  }

  static func fixed(_ v: Double, _ places: Int) -> String { String(format: "%.\(places)f", v) }
  /// A signed offset to a tenth; one that rounds to nothing is `0.0`, never `-0.0`.
  static func signed(_ v: Double) -> String { (v * 10).rounded() == 0 ? "0.0" : String(format: "%+.1f", v) }
  static func shapeText(_ shape: OutlineShape) -> String {
    switch shape {
    case .square: "square"
    case .circular(let r): "circle R \(fixed(r, 1))"
    case .superellipse(let r, let n): "superellipse R \(fixed(r, 1)) n \(fixed(n, 1))"
    }
  }

  /// `{"read": true, "source", "pieces", "notch", "offsetFromReported"}` or `{"read": false, "reason"}`.
  var outlineJSON: JSONValue {
    switch outline {
    case nil: return .null
    case .failure(let why): return .object(["read": .bool(false), "reason": .string(Self.reason(why))])
    case .success(let o):
      func shape(_ s: OutlineShape) -> JSONValue {
        switch s {
        case .square: .object(["kind": .string("square")])
        case .circular(let r): .object(["kind": .string("circular"), "radius": .number(r)])
        case .superellipse(let r, let n):
          .object(["kind": .string("superellipse"), "radius": .number(r), "exponent": .number(n)])
        }
      }
      var pieces: [String: JSONValue] = [:]
      for piece in o.pieces {
        pieces[piece.name.key] = .object([
          "shape": shape(piece.shape), "maxDeviation": .number(piece.maxDeviation),
          "vertex": .object(["x": .number(piece.vertex.x), "y": .number(piece.vertex.y)]),
        ])
      }
      var out: [String: JSONValue] = [
        "read": .bool(true), "method": .string(ScreenOutline.method),
        "source": .object([
          "osBuild": .string(o.source.osBuild), "scale": .number((o.source.scale * 1000).rounded() / 1000),
        ]),
        "pieces": .object(pieces),
        "notch": .object([
          "left": .number(o.notchLeft), "right": .number(o.notchRight), "depth": .number(o.notchDepth),
        ]),
      ]
      if let reportedRectangle {
        let d = o.notchOffset(from: reportedRectangle)
        out["offsetFromReported"] = .object(["left": .number(d.left), "right": .number(d.right)])
      }
      return .object(out)
    }
  }

  /// `{"ok": true, "model", "panel", "os", "reportedRectangle", "cutout", "safeAreaTop", "profile", "goodFor", "next"}`,
  /// where `cutout` is `{"kind", "trust", "sources", "unknown"}` (`unknown` apart from a missing profile; `kind` is `unknown` and `statedKind` is added when a source states a hole and macOS reports a rectangle), and `"outline"` after `safeAreaTop` when a read of the display outline was tried.
  /// With no profile for a display with a cut-out, `"ok"` is false and `"error"` (`no-profile`) and `"message"` are added.
  public var json: JSONValue {
    func rect(_ r: Rect<PanelPixels>) -> JSONValue {
      .object(["x": .number(r.x), "y": .number(r.y), "width": .number(r.width), "height": .number(r.height)])
    }
    let profileJSON: JSONValue =
      profile.map {
        .object(["id": .string($0.id), "digest": .string($0.digest)].merging(Operations.status($0)) { a, _ in a })
      } ?? .null
    var fields: [String: JSONValue] = [
      "ok": .bool(true),
      "model": .string(key.modelIdentifier),
      "panel": .object(["width": .integer(key.panelWidth), "height": .integer(key.panelHeight)]),
      "os": .object(["version": .string(osVersion), "build": .string(osBuild)]),
      "reportedRectangle": reportedRectangle.map(rect) ?? .null,
      "cutout": cutout.json,
      "safeAreaTop": .number(safeAreaTop),
      "profile": profileJSON,
      "goodFor": .string(goodFor),
      "next": .string(next),
    ]
    if let why { fields["why"] = .string(why) }
    if outline != nil { fields["outline"] = outlineJSON }
    // the report stays whole; the failure's own keys say what the exit status says
    if let failure = noProfileFailure { fields.merge(failure.json.objectValue!) { _, new in new } }
    return .object(fields)
  }
}

extension Operations {
  /// The profiles of `profiles` for `key`, most trusted first: what `identify` lists under a display and `doctor`
  /// picks from.
  public static func matchingProfiles(for key: ProfileKey, in profiles: [Profile]) -> [Profile] {
    byTrust(profiles.filter { $0.key == key })
  }

  /// `profile ID: STATUS`, with `(not authoritative)` below `measured`: one profile on a line of `identify` and of
  /// `doctor`.
  public static func profileLine(_ p: Profile) -> String {
    "\(p.id): \(p.status.rawValue)\(p.status.isAuthoritative ? "" : " (not authoritative)")"
  }

  /// The catalogue in the file at `path`, else the published one; nil when the published copy is not valid.
  public static func catalogue(atPath path: String?) throws -> ModelCatalogue? {
    try path.map(loadModelCatalogue(atPath:)) ?? BundledCatalogue.catalogue
  }

  /// What `doctor` reads: the record file at `path` with no outline, since a record stands for another Mac; or, when
  /// `path` is nil, the outline macOS reports for the built-in display, read once, and that display's record holding
  /// it. Without a path, macOS only:
  /// elsewhere, or with no built-in display, a `display` error. Reads the display on the main actor, which the caller
  /// must be on.
  public static func doctorInput(record path: String?) throws
    -> (record: ReportedGeometry, outline: Result<ScreenOutline, OutlineFailure>?)
  {
    if let path { return (try loadRecord(path), nil) }
    return try MainActor.assumeIsolated {
      // read once: the record keeps the same outline the report prints
      let outline = builtInOutline()
      return (try reportedGeometryRecord(outline: outline), outline)
    }
  }

  /// The report for `record` against `profiles` (published ones and the folders').
  public static func doctor(
    record: ReportedGeometry, profiles: [Profile], catalogue: ModelCatalogue? = BundledCatalogue.catalogue,
    outline: Result<ScreenOutline, OutlineFailure>? = nil, seeds: [Profile] = []
  ) -> DoctorReport {
    // `profiles` already holds `seeds`, read once by the caller; they tell which profiles are the person's own
    DoctorReport(record: record, profiles: profiles, catalogue: catalogue, outline: outline, seeds: seeds)
  }
}
