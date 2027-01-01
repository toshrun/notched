import Foundation
import NotchedCore
import NotchedTestSupport
import Testing

@Suite struct ProfileSchemaTests {
  @Test func embeddedSchemaMatchesTheFile() throws {
    let file = try String(contentsOf: packageRoot.appendingPathComponent("schema/profile.schema.json"), encoding: .utf8)
    #expect(profileSchemaText + "\n" == file, "run scripts/embed-schema.sh")
  }

  @Test func schemaLoadsWithSupportedKeywordsOnly() throws {
    _ = try JSONSchema(try JSONValue.parse(profileSchemaText))
  }

  /// A panel side is at most 16384 px, the largest raster `notched export` writes; one more is a schema violation.
  @Test(arguments: [("panelWidth", 16384, true), ("panelWidth", 16385, false), ("panelHeight", 16385, false)])
  func panelSideHasAMaximum(side: String, value: Int, valid: Bool) throws {
    let schema = try JSONSchema(try JSONValue.parse(profileSchemaText))
    guard case .object(var doc) = try JSONValue.parse(try syntheticProfile().fileBytes()),
      case .object(var key)? = doc["key"]
    else {
      Issue.record("a profile has a key object")
      return
    }
    key[side] = .integer(value)
    doc["key"] = .object(key)
    let violations = try schema.validate(.object(doc))
    #expect(violations.isEmpty == valid, "\(side) \(value): \(violations)")
    if !valid { #expect(violations.contains { $0.path.contains(side) }, "\(violations)") }
  }

  /// A vernier calibration's `configuration` has the shape of a probe id: 1 to 64 letters, digits, `-` and `_`. The
  /// schema refuses any other, and validation names it by the same cases.
  @Test(arguments: [
    ("V-bottom-1", true), ("M-corner-left-2", true), ("V0-side-left", true), (String(repeating: "a", count: 64), true),
    (String(repeating: "a", count: 65), false), ("V0-side left", false), ("a\"b", false), ("/Users/x", false),
  ])
  func configurationIsAProbeID(configuration: String, valid: Bool) throws {
    let schema = try JSONSchema(try JSONValue.parse(profileSchemaText))
    let p = try withObserver(try syntheticProfile(), configuration: configuration)
    let violations = try schema.validate(try JSONValue.parse(try p.fileBytes()))
    #expect(violations.isEmpty == valid, "\(configuration): \(violations)")
    // the observer is the one member refused; `oneOf` with null reports it there
    if !valid { #expect(violations.allSatisfy { $0.path == "/observer" }, "\(violations)") }
    let report = try validateProfile(bytes: try p.fileBytes())
    #expect(report.ok == valid, "\(report.problems)")
    let named = report.problems.filter { $0.hasPrefix("configuration-not-a-probe-id:") }
    #expect(named.count == (valid ? 0 : 1), "\(report.problems)")
    #expect(!named.contains { $0.contains(configuration) }, "the refusal repeats the value")
  }
}

@Suite struct ProfileTests {
  @Test(arguments: ProfileStatus.allCases)
  func sealedProfileValidates(_ status: ProfileStatus) throws {
    var p = try syntheticProfile(status: status)
    if status >= .corroborated {
      p.measurements.append(
        Measurement(method: .photometry, version: "0.0.0", date: "2026-11-04", contributor: "test"))
      if status == .validated { p.instrumentVerification = .artefact }
      p = try p.sealed()
    }
    let report = try validateProfile(bytes: try p.fileBytes())
    #expect(report.ok, "\(report.problems)")
    #expect(report.profile == p)
  }

  @Test func fileFormRoundTripsByteForByte() throws {
    let p = try syntheticProfile()
    let bytes = try p.fileBytes()
    let back = try Profile.decode(try JSONValue.parse(bytes))
    #expect(try back.fileBytes() == bytes)
    #expect(back == p)
  }

  @Test func digestCoversContentButNotItself() throws {
    let p = try syntheticProfile()
    #expect(p.digest.hasPrefix("sha256:") && p.digest.count == 71)
    var changed = p
    changed.contour[10].sigma = (changed.contour[10].sigma ?? 0) + 0.001
    #expect(try changed.computedDigest() != p.digest)
    var redigested = p
    redigested.digest = "sha256:" + String(repeating: "0", count: 64)
    #expect(try redigested.computedDigest() == p.digest)
  }

  @Test func digestMismatchIsReported() throws {
    var p = try syntheticProfile()
    p.id = "renamed"
    let report = try validateProfile(bytes: try p.fileBytes())
    #expect(report.problems.contains { $0.contains("digest") })
  }

  /// A number the canonical form cannot write must not let a wrong digest through.
  @Test func unwritableNumbersAreReportedNotSkipped() throws {
    let bytes = try Data(contentsOf: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json"))
    var doc = try #require(JSONValue.parse([UInt8](bytes)).objectValue)
    var fingerprint = try #require(doc["fingerprint"]?.objectValue)
    fingerprint["scale"] = .number(1e13)
    doc["fingerprint"] = .object(fingerprint)
    doc["digest"] = .string("sha256:" + String(repeating: "0", count: 64))
    let problems = try validateProfile(.object(doc)).problems
    #expect(!problems.isEmpty, "a profile whose digest cannot be checked validated")
    #expect(problems.contains { $0.contains("canonical") })
  }

  /// A vertex far beyond the panel is a problem to report, not a grid to allocate or an integer to overflow.
  @Test func unboundedVerticesAreReportedNotTrapped() throws {
    let bytes = try Data(contentsOf: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json"))
    var doc = try #require(JSONValue.parse([UInt8](bytes)).objectValue)
    var contour = try #require(doc["contour"]?.arrayValue)
    var vertex = try #require(contour[7].objectValue)
    vertex["x"] = .number(1e300)
    contour[7] = .object(vertex)
    doc["contour"] = .array(contour)
    let problems = try validateProfile(.object(doc)).problems
    #expect(problems.contains { $0.contains("outside") }, "\(problems)")
  }

  @Test func sealingRoundsToTheSerialisedPrecision() throws {
    var p = try syntheticProfile()
    p.contour[0].x += 0.00049
    let sealed = try p.sealed()
    #expect(sealed.contour[0].x == JSONValue.fixed(p.contour[0].x))
    #expect(try sealed.sealed() == sealed)
  }

  @Test func schemaViolationsAreReported() throws {
    var doc = try syntheticProfile().json.objectValue!
    doc["status"] = .string("approximate")
    doc["extra"] = .integer(1)
    let report = try validateProfile(.object(doc))
    #expect(!report.ok && report.profile == nil)
    #expect(report.problems.contains { $0.hasPrefix("/status") } && report.problems.contains { $0.hasPrefix("/extra") })
  }

  @Test func contourRulesAreChecked() throws {
    let base = try syntheticProfile()
    func problems(_ edit: (inout Profile) -> Void) throws -> [String] {
      var p = base
      edit(&p)
      return semanticProblems(try p.sealed())
    }
    #expect(try problems { $0.contour.remove(at: 5) }.contains { $0.contains("apart") })
    #expect(try problems { $0.contour.reverse() }.contains { $0.contains("clockwise") })
    #expect(try problems { $0.contour[3].y = -1 }.contains { $0.contains("outside") })
    #expect(
      try problems {
        let n = $0.contour.count
        $0.contour.swapAt(n / 4, n / 4 + 1)
      }.contains { $0.contains("cross") || $0.contains("apart") })
  }

  @Test func authoritativeStatusNeedsErrorsMeasurementsAndEvidence() throws {
    var p = try syntheticProfile(status: .measured)
    p.error = ProfileError()
    p.evidenceDigest = nil
    p.measurements = [Measurement(method: .probe, version: "0.0.0", date: "2026-11-03", contributor: "test")]
    let problems = semanticProblems(try p.sealed())
    #expect(problems.contains { $0.contains("needs a measurement by a camera or observer method") })
    #expect(problems.contains { $0.contains("contourMax95") })
    #expect(problems.contains { $0.contains("evidenceDigest") })
  }
}

/// The markers `validate` checks for `corroborated` and `validated`.
@Suite struct StatusEvidenceTests {
  private func corroborated(_ entries: [(MeasurementMethod, String)], status: ProfileStatus = .corroborated) throws
    -> [String]
  {
    var p = try syntheticProfile(status: status)
    p.measurements = entries.map { Measurement(method: $0.0, version: "0.0.0", date: $0.1, contributor: "test") }
    if status == .validated { p.instrumentVerification = .artefact }
    return try validateProfile(bytes: try p.sealed().fileBytes()).problems
  }

  @Test func validatedNeedsAnArtefactCheck() throws {
    var p = try syntheticProfile(status: .validated)
    p.measurements.append(
      Measurement(method: .photometry, version: "0.0.0", date: "2026-11-04", contributor: "test"))
    p.instrumentVerification = .none
    let refused = try validateProfile(bytes: try p.sealed().fileBytes()).problems
    #expect(refused.contains { $0.hasPrefix("validated-needs-artefact:") }, "\(refused)")
    p.instrumentVerification = .artefact
    let accepted = try validateProfile(bytes: try p.sealed().fileBytes())
    #expect(accepted.ok, "\(accepted.problems)")
  }

  @Test(arguments: [
    ([(MeasurementMethod.edgeIntegration, "2026-11-03"), (.edgeIntegration, "2026-11-03")], false),
    ([(.edgeIntegration, "2026-11-03"), (.edgeIntegration, "2026-11-04")], true),
    ([(.edgeIntegration, "2026-11-03"), (.photometry, "2026-11-03")], true),
    ([(.edgeIntegration, "2026-11-03"), (.rowMask, "2026-11-04")], false),
  ])
  func cameraCorroborationNeedsIndependentSessions(entries: [(MeasurementMethod, String)], accepted: Bool) throws {
    let problems = try corroborated(entries)
    #expect(
      problems.contains { $0.hasPrefix("corroborated-camera-independence:") } == !accepted, "\(problems)")
    #expect(problems.isEmpty == accepted, "\(problems)")
  }
}

/// A profile's listed measured coverage in its derived rasters.
@Suite struct MeasuredCoverageTests {
  private func withCoverage() throws -> (plain: Profile, measured: Profile) {
    let plain = try syntheticProfile()
    var measured = plain
    measured.coverage = [
      CoveragePixel(x: 1500, y: 63, value: 0.25, sigma: 0.05), CoveragePixel(x: 1500, y: 64, value: 0.5, sigma: 0.05),
    ]
    return (plain, try measured.sealed())
  }

  @Test func listedValuesReplaceTheContoursAtTheNativeMode() throws {
    let (plain, measured) = try withCoverage()
    let mode = DisplayMode(width: 3024, height: 1964)
    let base = try coverageRaster(plain, mode: mode)
    #expect(base.value(x: 1500, y: 63) == 1 && base.value(x: 1500, y: 64) == 0)
    let r = try coverageRaster(measured, mode: mode)
    #expect(r.value(x: 1500, y: 63) == 0.25)
    #expect(r.value(x: 1500, y: 64) == 0.5)
    #expect(r.bounds.maxY == base.bounds.maxY + 1)
    for y in r.bounds.y..<r.bounds.maxY {
      for x in r.bounds.x..<r.bounds.maxX where !(x == 1500 && (y == 63 || y == 64)) {
        #expect(r.value(x: x, y: y) == base.value(x: x, y: y), "(\(x), \(y))")
      }
    }
    #expect(r.derivation.parameters["measuredPixels"] == .integer(2))
  }

  @Test func theCorrectionIsSpreadOverTheListedPixelInAResampledMode() throws {
    let (plain, measured) = try withCoverage()
    let mode = DisplayMode(width: 1512, height: 982)
    let base = try coverageRaster(plain, mode: mode)
    #expect(base.value(x: 750, y: 31) == 1 && base.value(x: 750, y: 32) == 0)
    let r = try coverageRaster(measured, mode: mode)
    #expect(abs(r.value(x: 750, y: 31) - 0.8125) < 1e-9)
    #expect(abs(r.value(x: 750, y: 32) - 0.125) < 1e-9)
    #expect(r.value(x: 749, y: 31) == base.value(x: 749, y: 31))
  }

  @Test func aProfileWithoutCoverageKeepsItsDerivationRecord() throws {
    let (plain, _) = try withCoverage()
    let r = try coverageRaster(plain, mode: DisplayMode(width: 3024, height: 1964))
    #expect(r.derivation.parameters["measuredPixels"] == nil)
  }

  @Test func rowSpansDescribeTheContourAlone() throws {
    let (plain, measured) = try withCoverage()
    #expect(try rowSpans(measured).rows == rowSpans(plain).rows)
  }
}

@Suite struct AuthorityTests {
  @Test(arguments: [ProfileStatus.reported, .seed])
  func reportedAndSeedAreNeverAuthoritative(_ status: ProfileStatus) throws {
    let p = try syntheticProfile(status: status)
    #expect(!status.isAuthoritative)
    switch authoritative(p) {
    case .success: Issue.record("\(status) was accepted as authoritative")
    case .failure(let e):
      #expect(e.code == .profile)
      #expect(e.message.contains(status.rawValue))
    }
  }

  /// A seed passes only when the caller allows it, keeps its status, and a reported profile never passes.
  @Test func aSeedPassesOnlyByName() throws {
    let seed = try syntheticProfile(status: .seed)
    #expect(try authoritative(seed, allowSeed: true).get().status == .seed)
    if case .success = authoritative(seed, allowSeed: false) { Issue.record("a seed passed without allowSeed") }
    let reported = try syntheticProfile(status: .reported)
    if case .success = authoritative(reported, allowSeed: true) { Issue.record("a reported profile passed") }
  }

  @Test(arguments: [ProfileStatus.measured, .corroborated, .validated])
  func measuredAndAboveAreAuthoritative(_ status: ProfileStatus) throws {
    let p = try syntheticProfile(status: status)
    #expect(try authoritative(p).get().status == status)
  }

  @Test func statusOrder() {
    #expect(ProfileStatus.allCases == [.reported, .seed, .measured, .corroborated, .validated])
    #expect(ProfileStatus.seed < .measured && ProfileStatus.validated > .corroborated)
  }
}

@Suite struct DerivedTests {
  @Test func everyArtefactCarriesAMatchingDerivation() throws {
    let p = try syntheticProfile()
    let raster = try coverageRaster(p, mode: DisplayMode(width: 3024, height: 1964))
    let spans = try rowSpans(p)
    let svg = try svgPath(p)
    for d in [raster.derivation, spans.derivation, svg.derivation] {
      #expect(d.matches(p))
      #expect(d.profileDigest == p.digest && d.libraryVersion == Notched.version)
    }
    #expect(raster.derivation.operation == "coverage-raster/1")
    #expect(raster.derivation.parameters["framebufferWidth"] == .integer(3024))
  }

  @Test func derivingFromAnUnsealedProfileIsRefused() throws {
    var p = try syntheticProfile()
    p.contour[0].x += 1
    #expect(throws: NotchedError.self) { try coverageRaster(p, mode: DisplayMode(width: 3024, height: 1964)) }
  }

  @Test func derivingNeverChangesTheProfile() throws {
    let p = try syntheticProfile()
    let before = try p.fileBytes()
    _ = try coverageRaster(p, mode: DisplayMode(width: 1800, height: 1169))
    _ = try rowSpans(p)
    _ = try svgPath(p)
    #expect(try p.fileBytes() == before)
  }

  /// The staircase contour of a row mask rasterises to exactly the mask's own coverage, at the panel's size and, by
  /// area, at every other size.
  @Test func staircaseRasterMatchesRowMaskCoverage() throws {
    let mask = cornerTruth(exponent: 4, radius: 18, height: 64, shiftRight: 0.3, left: 1300, right: 1700)
      .withPartialLastRow(0.4)
    let polygon = try mask.staircase()
    let box = maskBounds(mask)!
    let raster = rasterize(polygon, bounds: box)
    let expected = maskAlpha(mask, bounds: box)
    let worst = zip(raster, expected).map { abs($0 * 255 - Double($1)) }.max()!
    #expect(worst <= 0.5 + 1e-6, "worst \(worst) of 255")
    // Row-mask area resampling spreads a partial row's coverage over the whole row's height, so compare scaled modes
    // on whole rows only; partialRowIsTheTopOfTheRow pins the geometric reading
    let whole = RowMask(
      model: mask.model, panelWidth: mask.panelWidth, panelHeight: mask.panelHeight,
      rows: mask.rows.map { Array($0.prefix(2)) },
      source: "", updated: "")
    let wholePolygon = try whole.staircase()
    for (w, h) in [(3456, 2234), (1800, 1169), (1512, 982)] {
      let fm = try #require(framebufferMask(whole, width: w, height: h))
      let polygon = wholePolygon
      let scaled = polygon.map { Point<FramebufferPixels>(x: $0.x * Double(w) / 3024, y: $0.y * Double(h) / 1964) }
      let r = rasterize(scaled, bounds: fm.bounds)
      let diff = zip(r, fm.alpha).map { abs($0 * 255 - Double($1)) }.max()!
      #expect(diff <= 0.5 + 1e-6, "\(w)×\(h): worst \(diff) of 255")
    }
  }

  /// A row covered 0.4 is covered over its top 0.4 of the height: a framebuffer pixel spanning only the row's lower
  /// part sees none of it.
  @Test func partialRowIsTheTopOfTheRow() throws {
    let mask = RowMask(
      model: "Test1,1", panelWidth: 40, panelHeight: 30, rows: [[10, 30], [10, 30, 0.4]], source: "", updated: "")
    let polygon = try mask.staircase().map { Point<FramebufferPixels>(x: $0.x * 2, y: $0.y * 2) }
    let r = rasterize(polygon, bounds: PixelRect(x: 20, y: 0, width: 1, height: 4))
    #expect(r.map { ($0 * 1000).rounded() / 1000 } == [1, 1, 0.8, 0])
  }

  @Test func rowSpansRecoverTheRowMask() throws {
    let mask = cornerTruth(exponent: 4, radius: 18, height: 64, left: 1300, right: 1700).withPartialLastRow(0.4)
    var p = try syntheticProfile()
    p.contour = try mask.staircase().map { ContourVertex(x: $0.x, y: $0.y, sigma: 0) }
    let spans = try rowSpans(try p.sealed())
    #expect(spans.rows.count == mask.rows.count)
    for (s, m) in zip(spans.rows, mask.rows) {
      #expect(abs(s.left - JSONValue.fixed(m[0])) < 1e-6 && abs(s.right - JSONValue.fixed(m[1])) < 1e-6, "row \(s.row)")
      #expect(abs(s.rowCoverage - (m.count > 2 ? m[2] : 1)) < 1e-6)
    }
  }

  @Test func svgPathUsesFixedPrecision() throws {
    let svg = try svgPath(try syntheticProfile())
    #expect(svg.pathData.hasPrefix("M 1328.000 0.000 L"))
    #expect(svg.pathData.hasSuffix(" Z"))
    #expect(svg.document.contains(#"viewBox="0 0 3024 1964""#))
  }
}

extension RowMask {
  func withPartialLastRow(_ part: Double) -> RowMask {
    var m = self
    m.rows[m.rows.count - 1] = Array(m.rows[m.rows.count - 1].prefix(2)) + [part]
    return m
  }
}

@Suite struct HandFitSchemaTests {
  /// A hand-fit seed: every sigma null, no error figures, one hand-fit measurement.
  private func handFit(status: ProfileStatus = .seed, schema: String = Profile.schemaVersion) throws -> Profile {
    var p = try syntheticProfile()
    p.schema = schema
    p.status = status
    p.contour = p.contour.map { ContourVertex(x: $0.x, y: $0.y, sigma: nil) }
    p.measurements = [Measurement(method: .handFit, version: "0.1.0", date: "2026-11-07", contributor: "test")]
    return try p.sealed()
  }

  @Test func handFitSeedValidatesUnderThisSchema() throws {
    let p = try handFit()
    #expect(p.schema == "0.3")
    let report = try validateProfile(bytes: try p.fileBytes())
    #expect(report.ok, "\(report.problems)")
    #expect(report.profile == p)
    #expect(report.profile?.contour.allSatisfy { $0.sigma == nil } == true)
    #expect(report.profile?.error == ProfileError())
  }

  @Test func nullSigmaIsWrittenAsNull() throws {
    let text = String(decoding: try handFit().fileBytes(), as: UTF8.self)
    #expect(text.contains(#"{"sigma": null, "x": 1328.000, "y": 0.250}"#))
  }

  @Test(arguments: [ProfileStatus.measured, .corroborated, .validated])
  func handFitIsRefusedAboveSeed(_ status: ProfileStatus) throws {
    let report = try validateProfile(bytes: try handFit(status: status).fileBytes())
    #expect(!report.ok)
    #expect(report.problems.contains { $0.contains("camera or observer method") }, "\(report.problems)")
  }

  /// A camera method does not excuse a vertex without a sigma at measured or above.
  @Test func measuredNeedsEverySigma() throws {
    var p = try handFit(status: .measured)
    p.measurements.append(Measurement(method: .photometry, version: "0.1.0", date: "2026-11-07", contributor: "test"))
    p.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
    p.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
    let report = try validateProfile(bytes: try p.sealed().fileBytes())
    #expect(report.problems.contains { $0.contains("sigma at every contour vertex") }, "\(report.problems)")
  }

  @Test func schemaTwoHasNoHandFitAndNoNullSigma() throws {
    let report = try validateProfile(bytes: try handFit(schema: "0.2").fileBytes())
    #expect(report.problems.contains { $0.contains("no hand-fit method") }, "\(report.problems)")
    #expect(report.problems.contains { $0.contains("sigma at every contour vertex") }, "\(report.problems)")
  }

  /// The frozen 0.2 vector keeps validating, and keeps its own bytes and digest.
  @Test func schemaTwoProfileStillValidates() throws {
    let bytes = [UInt8](
      try Data(contentsOf: packageRoot.appendingPathComponent("vectors/schema-0.2/profile-synthetic-seed.json")))
    let report = try validateProfile(bytes: bytes)
    #expect(report.ok, "\(report.problems)")
    let p = try #require(report.profile)
    #expect(p.schema == "0.2")
    #expect(p.digest == "sha256:887d6da1d358827f514823ee900e946fdddfd168569eeb1468e2d7fd98dba966")
    #expect(try p.fileBytes() == bytes)
  }
}

@Suite struct CutoutPanelSchemaTests {
  private func problems(_ p: Profile) throws -> [String] { semanticProblems(try p.sealed()) }

  /// The document of `p` with `edit` applied, for schema checks (the digest is not recomputed).
  private func report(_ p: Profile, _ edit: (inout [String: JSONValue]) -> Void) throws -> ProfileReport {
    var doc = try #require(p.json.objectValue)
    edit(&doc)
    return try validateProfile(.object(doc))
  }

  private func named(_ problems: [String], _ name: String) -> Bool { problems.contains { $0.hasPrefix(name + ":") } }

  /// Profiles written before schema 0.4 keep their bytes and digests, and read as a notch on the top edge.
  @Test(arguments: [
    ("vectors/profile-synthetic-seed.json", "sha256:a63d90a90cc9ebc738fda7e2eaa775cc054dc1e6bdce3d063dfebfb37947fae7"),
    (
      "vectors/schema-0.2/profile-synthetic-seed.json",
      "sha256:887d6da1d358827f514823ee900e946fdddfd168569eeb1468e2d7fd98dba966"
    ),
    (
      "Sources/NotchedProfiles/Profiles/Mac17,2-3024x1964-hand-fit-2026-11-07.json",
      "sha256:918ee227f52b712b134eaf2068759fe2e27347c20a4c086152ee7c104ec67813"
    ),
  ])
  func oldProfilesKeepBytesAndDigests(path: String, digest: String) throws {
    let stored = [UInt8](try Data(contentsOf: packageRoot.appendingPathComponent(path)))
    let report = try validateProfile(bytes: stored)
    #expect(report.ok, "\(report.problems)")
    let p = try #require(report.profile)
    #expect(try p.fileBytes() == stored)
    #expect(p.digest == digest)
    #expect(try p.computedDigest() == digest)
    #expect(p.cutout == nil && p.panel == nil)
    #expect(p.resolvedCutout == .notch(.topEdge))
  }

  @Test func absentCutoutResolvesToATopEdgeNotchAndIsNeverFilledIn() throws {
    let p = try syntheticProfile()
    #expect(p.cutout == nil && p.resolvedCutout.kind == .notch && p.resolvedCutout.attachment == .topEdge)
    let back = try Profile.decode(try JSONValue.parse(try p.fileBytes()))
    #expect(back.cutout == nil && back.panel == nil)
  }

  @Test func noneWithContourIsRefusedByName() throws {
    var p = try syntheticNoneProfile()
    p.contour = try syntheticHoleProfile().contour
    let found = try problems(p)
    #expect(named(found, "cutout-none-has-contour"), "\(found)")
    // refused by the report too, once written and read back
    let r = try validateProfile(bytes: try p.sealed().fileBytes())
    #expect(r.profile != nil && named(r.problems, "cutout-none-has-contour"), "\(r.problems)")
  }

  @Test func noneWithCoverageIsRefusedByName() throws {
    var p = try syntheticNoneProfile()
    p.coverage = [CoveragePixel(x: 1, y: 1, value: 0.5, sigma: 0.1)]
    #expect(named(try problems(p), "cutout-none-has-contour"))
  }

  /// A profile is physical geometry: kind none is refused whatever else it states, and the well-formed vector fails
  /// on that problem alone.
  @Test func noneIsRefusedByName() throws {
    var p = try syntheticNoneProfile()
    let found = try problems(p)
    #expect(found.count == 1 && found[0].hasPrefix("cutout-none-refused: "), "\(found)")
    p.status = .seed
    #expect(named(try problems(p), "cutout-none-refused"))
    #expect(!(try validateProfile(bytes: try syntheticNoneProfile().fileBytes()).ok))
  }

  @Test func noneMustBeReported() throws {
    var p = try syntheticNoneProfile()
    p.status = .seed
    #expect(named(try problems(p), "cutout-none-not-reported"))
  }

  @Test func noneEvidenceIsReportedOnly() throws {
    let base = try syntheticNoneProfile()
    var probe = base
    probe.measurements = [Measurement(method: .probe, version: "0.0.0", date: "2026-11-03", contributor: "test")]
    #expect(named(try problems(probe), "cutout-none-evidence"))
    var mixed = base
    mixed.measurements.append(Measurement(method: .probe, version: "0.0.0", date: "2026-11-03", contributor: "test"))
    #expect(named(try problems(mixed), "cutout-none-evidence"))
    var empty = base
    empty.measurements = []
    #expect(named(try problems(empty), "cutout-none-evidence"))
    var parallax = base
    parallax.parallax = Parallax(d: 1, sigma: 0.1)
    #expect(named(try problems(parallax), "cutout-none-evidence"))
    var observer = base
    observer.observer = ObserverSummary(
      handle: "test", vernier: [], matching: MatchingCalibration(offset: 0, gain: 1, maxBias: 0), width: nil,
      centre: nil, canCorroborate: false)
    #expect(named(try problems(observer), "cutout-none-evidence"))
  }

  /// A document of a notch or hole with no `contour` key is refused by the schema and the missing contour is named
  /// first: nothing traps.
  @Test func missingContourIsNamed() throws {
    let bytes = try Data(contentsOf: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json"))
    var doc = try #require(JSONValue.parse([UInt8](bytes)).objectValue)
    doc["contour"] = nil
    doc["digest"] = nil
    // the digest a writer that left the key out would compute
    doc["digest"] = .string(SHA256.hash(try JSONValue.object(doc).canonicalCompact()).prefixed)
    let r = try validateProfile(.object(doc))
    // the schema states it too, and the named problem comes before the schema's
    #expect(r.profile == nil && !r.ok)
    let namedAt = r.problems.firstIndex { $0.hasPrefix("contour-missing:") }
    let schemaAt = r.problems.firstIndex { $0.hasPrefix("/") }
    #expect(namedAt != nil && schemaAt != nil && namedAt! < schemaAt!, "\(r.problems)")
    var hole = try syntheticHoleProfile()
    hole.contour = []
    let found = try problems(hole)
    #expect(named(found, "contour-missing") && !named(found, "cutout-attachment-mismatch"), "\(found)")
  }

  @Test(arguments: ["0.2", "0.3"])
  func newBlocksNeedSchema04(_ schema: String) throws {
    var p = try syntheticHoleProfile()
    p.schema = schema
    let found = try problems(p)
    #expect(named(found, "cutout-needs-schema-0.4") && named(found, "panel-needs-schema-0.4"), "\(found)")
    p.panel = nil
    #expect(!named(try problems(p), "panel-needs-schema-0.4"))
    var plain = try syntheticProfile()
    plain.schema = schema
    #expect(try problems(plain).isEmpty)
    #expect(try problems(try syntheticHoleProfile()) == [])
  }

  /// The schema itself refuses `cutout` or `panel` in a 0.2 or 0.3 document, and a missing contour unless the kind is
  /// none; the named problems still come first.
  @Test(arguments: ["0.2", "0.3"])
  func schemaStatesTheSchema04Rules(_ schema: String) throws {
    let hole = try syntheticHoleProfile()
    let r = try report(hole) { $0["schema"] = .string(schema) }
    #expect(r.profile == nil && r.problems.contains { $0.hasPrefix("/:") }, "\(r.problems)")
    #expect(
      named(r.problems, "cutout-needs-schema-0.4") && named(r.problems, "panel-needs-schema-0.4"), "\(r.problems)")
    let onlyPanel = try report(hole) {
      $0["schema"] = .string(schema)
      $0["cutout"] = nil
    }
    #expect(onlyPanel.problems.contains { $0.hasPrefix("/:") } && named(onlyPanel.problems, "panel-needs-schema-0.4"))
    let noContour = try report(hole) { $0["contour"] = nil }
    #expect(noContour.profile == nil && !noContour.ok, "\(noContour.problems)")
    // a none profile needs no contour for the schema, and is refused by name; a document without cutout needs one
    let refusedNone = try report(try syntheticNoneProfile()) { _ in }
    #expect(refusedNone.profile != nil && refusedNone.problems.count == 1)
    #expect(named(refusedNone.problems, "cutout-none-refused"))
    #expect(try report(try syntheticProfile()) { $0["contour"] = nil }.profile == nil)
  }

  @Test func initDefaultsTheSchemaToTheNewestItNeeds() throws {
    let hole = try syntheticHoleProfile()
    func make(cutout: Cutout?, panel: PanelConstruction?, schema: String? = nil) -> Profile {
      if let schema {
        return Profile(
          schema: schema, id: "x", key: hole.key, fingerprint: hole.fingerprint, contour: hole.contour, status: .seed,
          scope: .model, cutout: cutout, panel: panel)
      }
      return Profile(
        id: "x", key: hole.key, fingerprint: hole.fingerprint, contour: hole.contour, status: .seed, scope: .model,
        cutout: cutout, panel: panel)
    }
    #expect(make(cutout: nil, panel: nil).schema == Profile.schemaVersion)
    #expect(make(cutout: .hole(.interior), panel: nil).schema == Profile.cutoutSchemaVersion)
    #expect(make(cutout: nil, panel: hole.panel).schema == Profile.cutoutSchemaVersion)
    #expect(make(cutout: .hole(.interior), panel: nil, schema: "0.3").schema == "0.3")
  }

  @Test func handFitValidatesAtSchema04() throws {
    var p = try syntheticProfile()
    p.schema = "0.4"
    p.contour = p.contour.map { ContourVertex(x: $0.x, y: $0.y, sigma: nil) }
    p.measurements = [Measurement(method: .handFit, version: "0.1.0", date: "2026-11-07", contributor: "test")]
    let r = try validateProfile(bytes: try p.sealed().fileBytes())
    #expect(r.ok, "\(r.problems)")
  }

  @Test func attachmentAgreesWithContour() throws {
    var hole = try syntheticHoleProfile()
    #expect(try problems(hole) == [])
    hole.cutout = .hole(.topEdge)
    #expect(named(try problems(hole), "cutout-attachment-mismatch"))
    // without a cutout block, nothing is checked against the default
    hole.cutout = nil
    hole.panel = nil
    hole.schema = "0.3"
    #expect(!named(try problems(hole), "cutout-attachment-mismatch"))
    var notch = try syntheticProfile()
    notch.schema = "0.4"
    notch.cutout = .notch(.topEdge)
    #expect(try problems(notch) == [])
    notch.cutout = .notch(.interior)
    #expect(named(try problems(notch), "cutout-attachment-mismatch"))
    var onBorder = try syntheticHoleProfile()
    onBorder.contour = try syntheticProfile().contour
    #expect(named(try problems(onBorder), "cutout-attachment-mismatch"))
  }

  @Test func schemaRefusesMalformedBlocks() throws {
    let hole = try syntheticHoleProfile()
    let none = try syntheticNoneProfile()
    let digest = SHA256.hash(Array("photo".utf8)).prefixed
    func layout(_ fields: [String: JSONValue]) -> JSONValue {
      .object(["technology": .string("lcd"), "subpixelLayout": .object(fields)])
    }
    let cases: [(String, Profile, String, JSONValue)] = [
      ("none with attachment", none, "cutout", .object(["kind": .string("none"), "attachment": .string("top-edge")])),
      ("notch without attachment", hole, "cutout", .object(["kind": .string("notch")])),
      ("hole with unknown attachment", hole, "cutout", .object(["kind": .string("hole"), "attachment": .string("x")])),
      (
        "photo without digest", hole, "panel",
        layout(["name": .string("rgb-stripe"), "verification": .string("photo")])
      ),
      (
        "none with digest", hole, "panel",
        layout(["name": .string("rgb-stripe"), "verification": .string("none"), "photoDigest": .string(digest)])
      ),
      ("technology qled", hole, "panel", .object(["technology": .string("qled")])),
      ("bad name", hole, "panel", layout(["name": .string("RGB Stripe"), "verification": .string("none")])),
      ("panel without technology", hole, "panel", .object([:])),
    ]
    for (label, p, key, value) in cases {
      let r = try report(p) { $0[key] = value }
      #expect(r.profile == nil && r.problems.contains { $0.hasPrefix("/" + key) }, "\(label): \(r.problems)")
    }
    // without a schema pass, decoding names the same faults as a profile error
    // (the name's pattern is the schema's rule alone)
    for (label, p, key, value) in cases where label != "bad name" {
      var doc = try #require(p.json.objectValue)
      doc[key] = value
      #expect(throws: NotchedError.self, "\(label)") { try Profile.decode(.object(doc)) }
    }
    // a well-formed block passes
    let ok = try report(hole) {
      $0["panel"] = layout(["name": .string("rgb-stripe"), "verification": .string("none")])
    }
    #expect(ok.profile != nil && !ok.problems.contains { $0.hasPrefix("/panel") })
    #expect(try validateProfile(none.json).problems.filter { $0.hasPrefix("/") } == [])
  }

  // MARK: schema 0.5: panel corners and a notchless panel

  @Test func syntheticSchema05ProfilesAreValid() throws {
    for p in [try syntheticCornersProfile(), try syntheticNoneProfile05()] {
      let r = try validateProfile(bytes: try p.fileBytes())
      #expect(r.problems == [] && r.profile == p && p.schema == "0.5", "\(p.id): \(r.problems)")
    }
    #expect(Profile.supportedSchemaVersions == ["0.2", "0.3", "0.4", "0.5", "0.6", "0.7"])
  }

  // MARK: schema 0.6: the display outline macOS reports

  @Test func aBezelPathProfileIsValidInSchema06() throws {
    let p = try proBezelPathProfile()
    let r = try validateProfile(bytes: try p.fileBytes())
    #expect(r.problems == [] && r.profile == p && p.schema == "0.6", "\(r.problems)")
    // the build and the scale survive the file
    let bezel = try #require(r.profile?.measurements.first { $0.method == .macosBezelPath })
    #expect(bezel.osBuild == "26C62" && bezel.scale == 1)
  }

  /// `macos-bezel-path` is what macOS reports: it never makes a profile more than a seed, even beside a camera method
  /// that could.
  @Test func aBezelPathMeasurementNeverRaisesStatus() throws {
    var p = try proBezelPathProfile()
    p.status = .measured
    p.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
    let found = try problems(p)
    #expect(found.contains { $0.contains("needs a measurement by a camera or observer method") }, "\(found)")
    #expect(!MeasurementMethod.macosBezelPath.isReduction && !MeasurementMethod.macosBezelPath.isObserver)
  }

  /// A profile whose only measurement is `macos-bezel-path` stays `reported`; a hand fit beside it makes the seed.
  @Test func aBezelPathMeasurementAloneStaysReported() throws {
    var p = try proBezelPathProfile()
    let bezel = try #require(p.measurements.last)
    p.measurements = [bezel]
    let seed = try problems(p)
    #expect(named(seed, "bezel-path-alone-is-reported"), "\(seed)")
    p.status = .reported
    let reported = try problems(p)
    #expect(!named(reported, "bezel-path-alone-is-reported"), "\(reported)")
    #expect(try problems(try proBezelPathProfile()) == [])
  }

  /// A schema 0.5 document with the method is refused by name; the same measurement without it is not a measurement.
  @Test func aBezelPathMeasurementNeedsSchema06() throws {
    for schema in ["0.3", "0.4", "0.5"] {
      var p = try proBezelPathProfile()
      p.schema = schema
      #expect(named(try problems(p), "bezel-path-needs-schema-0.6"), "\(schema)")
      let r = try validateProfile(try p.sealed().json)
      #expect(r.profile == nil && named(r.problems, "bezel-path-needs-schema-0.6"), "\(schema): \(r.problems)")
    }
    #expect(try problems(try proBezelPathProfile()) == [])
  }

  /// osBuild and scale go with the method and with no other: the schema refuses a bezel measurement without either, and
  /// any other method with one.
  @Test func osBuildAndScaleGoWithTheMethodAlone() throws {
    let p = try proBezelPathProfile()
    func edited(_ edit: (inout [String: JSONValue]) -> Void) throws -> ProfileReport {
      try report(p) { doc in
        var ms = doc["measurements"]!.arrayValue!
        var bezel = ms[1].objectValue!
        edit(&bezel)
        ms[1] = .object(bezel)
        doc["measurements"] = .array(ms)
      }
    }
    #expect(try edited { _ in }.problems.filter { $0.hasPrefix("/") } == [])
    for missing in ["osBuild", "scale"] {
      let r = try edited { $0[missing] = nil }
      #expect(r.profile == nil && r.problems.contains { $0.hasPrefix("/") }, "no \(missing): \(r.problems)")
    }
    let badBuild = try edited { $0["osBuild"] = .string("26.5") }
    #expect(badBuild.profile == nil, "an osBuild that is not kern.osversion")
    let badScale = try edited { $0["scale"] = .number(0) }
    #expect(badScale.profile == nil, "a scale of 0")
    // a hand-fit measurement with an osBuild
    let stray = try report(p) { doc in
      var ms = doc["measurements"]!.arrayValue!
      var hand = ms[0].objectValue!
      hand["osBuild"] = .string("25F80")
      ms[0] = .object(hand)
      doc["measurements"] = .array(ms)
    }
    #expect(stray.profile == nil, "osBuild on a hand-fit measurement: \(stray.problems)")
  }

  // MARK: schema 0.6: the fit of each piece of the outline

  /// The profile's document with `edit` applied to the `macos-bezel-path` measurement.
  private func editedBezel(_ p: Profile, _ edit: (inout [String: JSONValue]) -> Void) throws -> ProfileReport {
    try report(p) { doc in
      var ms = doc["measurements"]!.arrayValue!
      var bezel = ms[1].objectValue!
      edit(&bezel)
      ms[1] = .object(bezel)
      doc["measurements"] = .array(ms)
    }
  }

  /// The document with `edit` applied to one piece of the measurement's `fits`.
  private func editedFit(_ p: Profile, _ piece: String, _ edit: (inout [String: JSONValue]) -> Void) throws
    -> ProfileReport
  {
    try editedBezel(p) { bezel in
      var fits = bezel["fits"]!.objectValue!
      var one = fits[piece]!.objectValue!
      edit(&one)
      fits[piece] = .object(one)
      bezel["fits"] = .object(fits)
    }
  }

  /// The fits survive the file: the eight pieces, each curve kind, radius, exponent and deviation as stored.
  @Test func theFitsOfTheOutlineRoundTrip() throws {
    let p = try proBezelPathProfile()
    let fits = try #require(p.measurements.first { $0.method == .macosBezelPath }?.fits)
    #expect(
      fits.named.map(\.name) == [
        "topLeft", "topRight", "bottomLeft", "bottomRight", "leftShoulder", "rightShoulder", "leftLowerNotchCorner",
        "rightLowerNotchCorner",
      ])
    #expect(fits.bottomLeft == BezelPieceFit(curve: .square, radius: 0, deviation: 0))
    guard case .superellipse(let n) = fits.topLeft.curve else {
      Issue.record("the top left corner is \(fits.topLeft.curve)")
      return
    }
    #expect(n > 2 && n <= 8 && fits.topLeft.radius > 0 && fits.topLeft.deviation >= 0)
    let bytes = try p.fileBytes()
    let r = try validateProfile(bytes: bytes)
    #expect(r.problems == [] && r.profile == p, "\(r.problems)")
    #expect(try r.profile?.fileBytes() == bytes)
    // the document names each piece and its curve
    let doc = try #require(p.json["measurements"]?.arrayValue?[1]["fits"])
    #expect(doc["topLeft"]?["curve"] == .string("superellipse") && doc["bottomRight"]?["curve"] == .string("square"))
    #expect(doc["topLeft"]?["exponent"]?.doubleValue == n && doc["topLeft"]?["deviation"]?.doubleValue != nil)
    #expect(doc["bottomRight"]?["radius"] == nil && doc["bottomRight"]?["exponent"] == nil)
  }

  /// A circular piece and a square corner of a different kind round-trip as well.
  @Test func everyCurveKindRoundTrips() throws {
    var p = try proBezelPathProfile()
    var fits = try #require(p.measurements[1].fits)
    fits.leftShoulder = BezelPieceFit(curve: .circular, radius: 10.125, deviation: 0.209)
    fits.bottomRight = BezelPieceFit(curve: .superellipse(exponent: 8), radius: 3, deviation: 0)
    p.measurements[1].fits = fits
    p = try p.sealed()
    let r = try validateProfile(bytes: try p.fileBytes())
    #expect(r.problems == [] && r.profile == p, "\(r.problems)")
    let profile = try #require(r.profile)
    let back = try #require(profile.measurements[1].fits)
    #expect(back.leftShoulder.curve == .circular && back.leftShoulder.radius == 10.125)
    #expect(back.bottomRight.curve == .superellipse(exponent: 8))
  }

  /// The fits go with the method and with no other: required for `macos-bezel-path`, refused on anything else.
  @Test func theFitsGoWithTheMethodAlone() throws {
    let p = try proBezelPathProfile()
    // document: absent, or on a hand-fit
    let absent = try editedBezel(p) { $0["fits"] = nil }
    #expect(absent.profile == nil && absent.problems.contains { $0.hasPrefix("/") }, "\(absent.problems)")
    let stray = try report(p) { doc in
      var ms = doc["measurements"]!.arrayValue!
      var hand = ms[0].objectValue!
      hand["fits"] = ms[1]["fits"]
      ms[0] = .object(hand)
      doc["measurements"] = .array(ms)
    }
    #expect(stray.profile == nil && stray.problems.contains { $0.hasPrefix("/") }, "\(stray.problems)")
    // in memory
    var missing = p
    missing.measurements[1].fits = nil
    #expect(named(try problems(missing), "bezel-path-fits-missing"))
    var onHandFit = p
    onHandFit.measurements[0].fits = p.measurements[1].fits
    #expect(named(try problems(onHandFit), "fits-need-bezel-path"))
    #expect(try problems(p) == [])
  }

  /// A deviation below 0 or not finite, a radius that is not above 0, an exponent outside 2 < n <= 8, or a square piece
  /// with a radius: refused in a document by the schema and in memory by name.
  @Test func anInvalidFitIsRefused() throws {
    let p = try proBezelPathProfile()
    // in memory
    func broken(_ edit: (inout BezelPieceFit) -> Void) throws -> [String] {
      var q = p
      var fits = try #require(q.measurements[1].fits)
      edit(&fits.topLeft)
      q.measurements[1].fits = fits
      return semanticProblems(q)
    }
    for deviation in [-0.001, .nan, .infinity, -.infinity] {
      let found = try broken { $0.deviation = deviation }
      #expect(named(found, "bezel-path-fit-invalid"), "deviation \(deviation): \(found)")
    }
    for radius in [0.0, -1, .nan, .infinity] {
      #expect(named(try broken { $0.radius = radius }, "bezel-path-fit-invalid"), "radius \(radius)")
    }
    for exponent in [2.0, 1.5, 8.001, .nan, .infinity] {
      #expect(
        named(try broken { $0.curve = .superellipse(exponent: exponent) }, "bezel-path-fit-invalid"),
        "exponent \(exponent)")
    }
    #expect(named(try broken { $0 = BezelPieceFit(curve: .square, radius: 5, deviation: 0) }, "bezel-path-fit-invalid"))
    #expect(try broken { $0.deviation = 0 }.filter { $0.hasPrefix("bezel-path-fit-invalid") } == [])
    // in a document
    func refused(_ report: ProfileReport, _ what: String) {
      #expect(report.profile == nil && report.problems.contains { $0.hasPrefix("/") }, "\(what): \(report.problems)")
    }
    refused(try editedFit(p, "topLeft") { $0["deviation"] = .number(-0.1) }, "negative deviation")
    refused(try editedFit(p, "topLeft") { $0["deviation"] = nil }, "no deviation")
    refused(try editedFit(p, "topLeft") { $0["radius"] = .number(0) }, "radius 0")
    refused(try editedFit(p, "topLeft") { $0["exponent"] = .number(2) }, "exponent 2")
    refused(try editedFit(p, "topLeft") { $0["exponent"] = .number(8.5) }, "exponent 8.5")
    refused(try editedFit(p, "topLeft") { $0["curve"] = .string("ellipse") }, "unknown curve")
    refused(try editedFit(p, "topLeft") { $0["radiusY"] = .number(5) }, "unknown key")
    refused(try editedFit(p, "bottomLeft") { $0["radius"] = .number(5) }, "square with a radius")
    refused(
      try editedFit(p, "leftShoulder") {
        $0 = ["curve": .string("circular"), "radius": .number(9), "deviation": .number(0.1), "exponent": .number(3)]
      }, "circular with an exponent")
    refused(
      try editedBezel(p) { bezel in
        var fits = bezel["fits"]!.objectValue!
        fits["rightShoulder"] = nil
        bezel["fits"] = .object(fits)
      }, "a piece missing")
    let untouched = try editedFit(p, "topLeft") { _ in }
    #expect(untouched.problems.filter { $0.hasPrefix("/") } == [])
  }

  @Test func initChoosesSchema06ForABezelPathMeasurement() throws {
    #expect(try proBezelPathProfile().schema == Profile.bezelPathSchemaVersion)
    #expect(try syntheticProfile().schema == "0.3")
  }

  /// A cut-out of kind none is valid in schema 0.5 and refused in 0.4 by name, and nothing else changes between them.
  @Test func noneIsValidInSchema05AndRefusedInSchema04() throws {
    let valid = try syntheticNoneProfile05()
    #expect(try problems(valid) == [])
    var old = valid
    old.schema = "0.4"
    old.panel?.corners = nil
    let found = try problems(old)
    #expect(found.count == 1 && found[0].hasPrefix("cutout-none-refused: "), "\(found)")
    // the 0.5 shape rules still hold
    var withContour = valid
    withContour.contour = [ContourVertex(x: 1, y: 1, sigma: 0.25)]
    #expect(named(try problems(withContour), "cutout-none-has-contour"))
    var measured = valid
    measured.status = .seed
    #expect(named(try problems(measured), "cutout-none-not-reported"))
  }

  @Test func cornersNeedSchema05() throws {
    for schema in ["0.2", "0.3", "0.4"] {
      var p = try syntheticCornersProfile()
      p.schema = schema
      #expect(named(try problems(p), "corners-need-schema-0.5"), "\(schema)")
      let r = try report(p) { _ in }
      #expect(r.profile == nil && r.problems.contains { $0.hasPrefix("/:") }, "\(schema): \(r.problems)")
      #expect(named(r.problems, "corners-need-schema-0.5"), "\(schema): \(r.problems)")
    }
    // a panel and a cut-out without corners stay valid in 0.4 and 0.5
    for schema in ["0.4", "0.5"] {
      var hole = try syntheticHoleProfile()
      hole.schema = schema
      #expect(try problems(hole) == [], "\(schema)")
    }
    #expect(try syntheticCornersProfile().schema == Profile.cornersSchemaVersion)
  }

  @Test func initDefaultsToSchema05ForCornersAndNone() throws {
    let hole = try syntheticHoleProfile()
    let corners = try #require(try syntheticCornersProfile().panel?.corners)
    let p = Profile(
      id: "x", key: hole.key, fingerprint: hole.fingerprint, contour: hole.contour, status: .seed, scope: .model,
      panel: PanelConstruction(technology: .oled, corners: corners))
    #expect(p.schema == "0.5")
    #expect(try syntheticNoneProfile05().schema == "0.5")
  }

  /// A corner object the schema refuses, with the problem at the corner's path.
  @Test func schemaRefusesBadCorners() throws {
    func corner(_ curve: String, radius: Double? = 10, exponent: Double? = nil) -> JSONValue {
      var o: [String: JSONValue] = ["curve": .string(curve)]
      if let radius { o["radius"] = .number(radius) }
      if let exponent { o["exponent"] = .number(exponent) }
      return .object(o)
    }
    let cases: [(String, JSONValue)] = [
      ("unknown curve", corner("squircle")),
      ("circular with exponent", corner("circular", exponent: 4)),
      ("superellipse without exponent", corner("superellipse")),
      ("exponent 2", corner("superellipse", exponent: 2)),
      ("exponent above 8", corner("superellipse", exponent: 8.5)),
      ("zero radius", corner("circular", radius: 0)),
      ("negative radius", corner("circular", radius: -3)),
      ("no radius", corner("circular", radius: nil)),
    ]
    for (label, bad) in cases {
      let r = try report(try syntheticCornersProfile()) {
        var panel = $0["panel"]!.objectValue!
        var corners = panel["corners"]!.objectValue!
        corners["topLeft"] = bad
        panel["corners"] = .object(corners)
        $0["panel"] = .object(panel)
      }
      #expect(
        r.profile == nil && r.problems.contains { $0.hasPrefix("/panel/corners/topLeft") }, "\(label): \(r.problems)")
    }
    // the boundary exponents and a small radius are fine
    for ok in [corner("superellipse", exponent: 8), corner("superellipse", radius: 0.5, exponent: 2.001)] {
      let r = try report(try syntheticCornersProfile()) {
        var panel = $0["panel"]!.objectValue!
        var corners = panel["corners"]!.objectValue!
        corners["topLeft"] = ok
        panel["corners"] = .object(corners)
        $0["panel"] = .object(panel)
      }
      #expect(!r.problems.contains { $0.hasPrefix("/panel") }, "\(r.problems)")
    }
  }

  @Test func schemaRefusesIncompleteOrExtraCorners() throws {
    func edit(_ change: @escaping (inout [String: JSONValue]) -> Void) throws -> ProfileReport {
      try report(try syntheticCornersProfile()) {
        var panel = $0["panel"]!.objectValue!
        var corners = panel["corners"]!.objectValue!
        change(&corners)
        panel["corners"] = .object(corners)
        $0["panel"] = .object(panel)
      }
    }
    // schema 0.5 states all four; leaving one out needs schema 0.7
    let missing = try edit { $0["bottomRight"] = nil }
    #expect(
      missing.profile == nil && named(missing.problems, "unmeasured-corner-needs-schema-0.7"), "\(missing.problems)")
    let extra = try edit { $0["middle"] = .object(["curve": .string("circular"), "radius": .number(5)]) }
    #expect(extra.profile == nil && !extra.ok)
    let empty = try edit { $0 = [:] }
    #expect(empty.profile == nil && !empty.ok)
  }

  @Test func cornerRadiusTooLarge() throws {
    func found(_ edit: (inout PanelCorners) -> Void) throws -> [String] {
      var p = try syntheticCornersProfile()
      edit(&p.panel!.corners!)
      return try problems(p)
    }
    // a 3024 × 1964 panel: half the height is 982
    #expect(try found { $0.topLeft = .circular(radius: 982) } == [])
    #expect(named(try found { $0.topLeft = .circular(radius: 983) }, "corner-radius-too-large"))
    #expect(named(try found { $0.bottomRight = .superellipse(radius: 1500, exponent: 3) }, "corner-radius-too-large"))
    // two corners on the left edge together longer than the edge
    let sum = try found {
      $0.topLeft = .circular(radius: 982)
      $0.bottomLeft = .circular(radius: 982)
    }
    #expect(sum == [])
    #expect(try problems(try syntheticCornersProfile()) == [])
  }

  // MARK: schema 0.7: square and unmeasured corners, a panel without technology

  /// The square-corners profile's document with the corners edited, validated.
  private func squareCornersReport(_ change: @escaping (inout [String: JSONValue]) -> Void) throws -> ProfileReport {
    try report(try syntheticSquareCornersProfile()) {
      var panel = $0["panel"]!.objectValue!
      var corners = panel["corners"]!.objectValue!
      change(&corners)
      panel["corners"] = .object(corners)
      $0["panel"] = .object(panel)
    }
  }

  /// A square corner with a radius, a radiusY or an exponent is refused by one name, ahead of the schema's violation.
  @Test func aSquareCornerWithARadiusIsRefusedByName() throws {
    for (label, extra) in [
      ("radius", ["radius": JSONValue.number(5)]), ("radiusY", ["radiusY": .number(5)]),
      ("exponent", ["exponent": .number(4)]),
    ] {
      let r = try squareCornersReport {
        $0["bottomLeft"] = .object(["curve": .string("square")].merging(extra) { $1 })
      }
      #expect(r.profile == nil, "\(label)")
      #expect(
        r.problems.first == "square-corner-has-radius: corner bottomLeft is square and has a radius or exponent",
        "\(label): \(r.problems)")
      #expect(r.problems.contains { $0.hasPrefix("/panel/corners/bottomLeft") }, "\(label): \(r.problems)")
    }
    // a bare square corner is fine
    #expect(try squareCornersReport { $0["bottomLeft"] = .object(["curve": .string("square")]) }.problems == [])
    // in memory, where no schema runs, the same name
    var p = try syntheticSquareCornersProfile()
    p.panel?.corners?.bottomLeft = PanelCorner(curve: .square, radius: 5)
    #expect(named(semanticProblems(p), "square-corner-has-radius"))
  }

  /// A corner whose curve is not circular, superellipse or square, or that has no curve, is refused by name.
  @Test func aCornerOfUnknownCurveIsRefusedByName() throws {
    let squircle = try squareCornersReport {
      $0["topLeft"] = .object(["curve": .string("squircle"), "radius": .number(40)])
    }
    #expect(squircle.profile == nil)
    #expect(
      squircle.problems.first
        == "corner-curve-unknown: corner topLeft has curve squircle, not circular, superellipse or square",
      "\(squircle.problems)")
    let missing = try squareCornersReport { $0["topRight"] = .object(["radius": .number(40)]) }
    #expect(missing.profile == nil)
    #expect(
      missing.problems.first
        == "corner-curve-unknown: corner topRight has curve missing, not circular, superellipse or square",
      "\(missing.problems)")
    // a corner that is not an object, or a curve that is not a string, is not reported as a missing curve
    let notObject = try squareCornersReport { $0["topRight"] = .string("square") }
    #expect(notObject.profile == nil)
    #expect(
      notObject.problems.first == "corner-curve-unknown: corner topRight is not an object, so it has no curve",
      "\(notObject.problems)")
    let notString = try squareCornersReport { $0["topRight"] = .object(["curve": .number(4), "radius": .number(40)]) }
    #expect(notString.profile == nil)
    #expect(
      notString.problems.first
        == "corner-curve-unknown: corner topRight has a curve that is not a string, not circular, superellipse or square",
      "\(notString.problems)")
  }

  /// A `corners` object that states no corner is refused by name, by the decoder, and in memory.
  @Test func cornersWithNoCornerAreRefusedByName() throws {
    let r = try squareCornersReport { $0 = [:] }
    #expect(r.profile == nil)
    #expect(
      r.problems.first
        == "corners-empty: panel.corners states no corner; leave out the block, or state at least one corner",
      "\(r.problems)")
    var doc = try #require(try syntheticSquareCornersProfile().json.objectValue)
    doc["panel"] = .object(["technology": .string("oled"), "corners": .object([:])])
    #expect(throws: NotchedError.self) { try Profile.decode(.object(doc)) }
    var p = try syntheticSquareCornersProfile()
    p.panel?.corners = PanelCorners()
    #expect(named(semanticProblems(p), "corners-empty"))
    #expect(throws: NotchedError.self) { try p.sealed() }
  }

  /// A panel that states neither technology nor corners is refused by the decoder as by the schema, so a
  /// `PanelConstruction()` built in memory is never written.
  @Test func anEmptyPanelIsRefused() throws {
    var doc = try #require(try syntheticSquareCornersProfile().json.objectValue)
    doc["panel"] = .object([:])
    #expect(throws: NotchedError.self) { try Profile.decode(.object(doc)) }
    #expect(try validateProfile(.object(doc)).problems.contains { $0.hasPrefix("/panel") })
    var p = try syntheticSquareCornersProfile()
    p.panel = PanelConstruction()
    #expect(throws: NotchedError.self) { try p.sealed() }
  }

  /// What only schema 0.7 allows, in a profile written as 0.5 or 0.6: each named, and the same profile as 0.7 valid.
  @Test func cornerKindsNeedSchema07() throws {
    var open = try syntheticCornersProfile()
    open.panel?.corners?.bottomRight = nil
    let openNames = try validateProfile(open.json).problems
    #expect(openNames.first?.hasPrefix("unmeasured-corner-needs-schema-0.7: ") == true, "\(openNames)")
    var square = try syntheticCornersProfile()
    square.schema = "0.6"
    square.panel?.corners?.topLeft = .square
    let squareNames = try validateProfile(square.json).problems
    #expect(squareNames.first?.hasPrefix("square-corner-needs-schema-0.7: ") == true, "\(squareNames)")
    var bare = try syntheticCornersProfile()
    bare.panel?.technology = nil
    let bareNames = try validateProfile(bare.json).problems
    #expect(bareNames.first?.hasPrefix("panel-without-technology-needs-schema-0.7: ") == true, "\(bareNames)")
    for var p in [open, square, bare] {
      p.schema = Profile.cornerKindsSchemaVersion
      #expect(try validateProfile(bytes: try p.sealed().fileBytes()).problems == [], "\(p.panel as Any)")
    }
    // a profile built without a schema takes 0.7 only when it uses something new
    #expect(try syntheticCornersProfile().schema == "0.5")
    #expect(try syntheticSquareCornersProfile().schema == "0.7")
  }

  /// A profile built without a schema takes 0.7 for each thing only 0.7 allows, alone, and ahead of 0.6 for a
  /// bezel-path measurement; four round corners with technology keep their older schema.
  @Test func initTakesSchema07ForEachCornerKindAlone() throws {
    let base = try syntheticCornersProfile()
    let round = try #require(base.panel?.corners)
    func make(_ technology: PanelTechnology?, _ corners: PanelCorners, _ method: MeasurementMethod = .handFit)
      -> Profile
    {
      Profile(
        id: "x", key: base.key, fingerprint: base.fingerprint, contour: base.contour, status: .seed, scope: .model,
        measurements: [Measurement(method: method, version: "0.0.0", date: "2026-12-27", contributor: "test")],
        panel: PanelConstruction(technology: technology, corners: corners))
    }
    var threeRound = round
    threeRound.bottomRight = nil
    var oneSquare = round
    oneSquare.topLeft = .square
    #expect(make(nil, round).schema == "0.7", "four round corners, no technology")
    #expect(make(.oled, threeRound).schema == "0.7", "three round corners, one left out")
    #expect(make(.oled, oneSquare).schema == "0.7", "one square corner")
    #expect(make(.oled, oneSquare, .macosBezelPath).schema == "0.7", "a bezel-path measurement and a square corner")
    // controls: four round corners with technology stay at 0.5, or 0.6 with a bezel-path measurement
    #expect(make(.oled, round).schema == "0.5")
    #expect(make(.oled, round, .macosBezelPath).schema == "0.6")
  }

  // MARK: radiusY: a superellipse corner stretched along the side edge

  @Test func radiusYRoundTripsAndIsWrittenOnlyWhenStated() throws {
    let plain = try syntheticCornersProfile()
    #expect(plain.panel?.corners?.bottomLeft?.radiusY == nil)
    #expect(plain.json["panel"]?["corners"]?["bottomLeft"]?["radiusY"] == nil)
    var stretched = plain
    stretched.panel?.corners?.bottomLeft = .superellipse(radius: 80, radiusY: 64, exponent: 4)
    stretched = try stretched.sealed()
    let back = try Profile.decode(try JSONValue.parse(try stretched.fileBytes()))
    #expect(back == stretched)
    #expect(back.panel?.corners?.bottomLeft?.radiusY == 64 && back.panel?.corners?.bottomLeft?.verticalRadius == 64)
    #expect(try back.fileBytes() == stretched.fileBytes())
    #expect(stretched.json["panel"]?["corners"]?["bottomLeft"]?["radiusY"] == .number(64))
    #expect(try problems(stretched) == [])
    #expect(try validateProfile(bytes: try stretched.fileBytes()).profile == stretched)
    #expect(stretched.digest != plain.digest)
    // absent means equal to radius, and a profile written before radiusY reads unchanged
    #expect(plain.panel?.corners?.bottomLeft?.verticalRadius == 56)
    #expect(try validateProfile(bytes: try plain.fileBytes()).profile == plain)
  }

  @Test func schemaRefusesBadRadiusY() throws {
    func bad(_ corner: [String: JSONValue]) throws -> [String] {
      try report(try syntheticCornersProfile()) {
        var panel = $0["panel"]!.objectValue!
        var corners = panel["corners"]!.objectValue!
        corners["topLeft"] = .object(corner)
        panel["corners"] = .object(corners)
        $0["panel"] = .object(panel)
      }.problems
    }
    let se: [String: JSONValue] = ["curve": .string("superellipse"), "radius": .number(10), "exponent": .number(4)]
    for (label, y) in [("zero", 0.0), ("negative", -2.0)] {
      var o = se
      o["radiusY"] = .number(y)
      #expect(try bad(o).contains { $0.hasPrefix("/panel/corners/topLeft") }, "\(label)")
    }
    var circular: [String: JSONValue] = ["curve": .string("circular"), "radius": .number(10), "radiusY": .number(8)]
    #expect(try bad(circular).contains { $0.hasPrefix("/panel/corners/topLeft") })
    circular["radiusY"] = nil
    #expect(!(try bad(circular)).contains { $0.hasPrefix("/panel") })
    var ok = se
    ok["radiusY"] = .number(0.5)
    #expect(!(try bad(ok)).contains { $0.hasPrefix("/panel") })
  }

  @Test func aCircularCornerIgnoresRadiusYAndTheDecoderNamesBadOnes() throws {
    let circle = PanelCorner(curve: .circular, radius: 40, radiusY: 20)
    let base = try syntheticCornersProfile()
    func decode(_ o: [String: JSONValue]) throws -> String? {
      var doc = try #require(base.json.objectValue)
      var panel = try #require(doc["panel"]?.objectValue)
      var corners = try #require(panel["corners"]?.objectValue)
      corners["topLeft"] = .object(o)
      panel["corners"] = .object(corners)
      doc["panel"] = .object(panel)
      do {
        _ = try Profile.decode(.object(doc))
        return nil
      } catch { return "\(error)" }
    }
    let circular: [String: JSONValue] = ["curve": .string("circular"), "radius": .number(10)]
    #expect(
      try decode(circular.merging(["radiusY": .number(5)]) { $1 })?.contains("circular and has a radiusY") == true)
    #expect(try decode(circular.merging(["radiusY": .null]) { $1 }) == nil)
    let se: [String: JSONValue] = ["curve": .string("superellipse"), "radius": .number(10), "exponent": .number(4)]
    #expect(try decode(se.merging(["radiusY": .string("x")]) { $1 })?.contains("not a number") == true)
    #expect(try decode(se.merging(["radiusY": .null]) { $1 }) == nil)
  }

  @Test func radiusYIsCheckedAgainstTheSideEdge() throws {
    func found(_ edit: (inout PanelCorners) -> Void) throws -> [String] {
      var p = try syntheticCornersProfile()
      edit(&p.panel!.corners!)
      return try problems(p)
    }
    // a 3024 × 1964 panel: half the height is 982, half the width 1512; radius runs along the top and bottom edges
    #expect(try found { $0.topLeft = .superellipse(radius: 1512, radiusY: 982, exponent: 4) } == [])
    #expect(
      named(try found { $0.topLeft = .superellipse(radius: 100, radiusY: 983, exponent: 4) }, "corner-radius-too-large")
    )
    #expect(
      named(try found { $0.topLeft = .superellipse(radius: 1513, radiusY: 10, exponent: 4) }, "corner-radius-too-large")
    )
    // the left edge sums radiusY, the top edge sums radius
    let left = try found {
      $0.topLeft = .superellipse(radius: 10, radiusY: 982, exponent: 4)
      $0.bottomLeft = .superellipse(radius: 10, radiusY: 983, exponent: 4)
    }
    #expect(left.contains { $0.contains("left edge") })
    #expect(
      try found {
        $0.topLeft = .superellipse(radius: 1512, radiusY: 10, exponent: 4)
        $0.topRight = .superellipse(radius: 1512, radiusY: 10, exponent: 4)
      } == [])
  }

  @Test func cornersRoundTripThroughTheCodec() throws {
    let p = try syntheticCornersProfile()
    let back = try Profile.decode(try JSONValue.parse(try p.fileBytes()))
    #expect(back == p && back.panel?.corners == p.panel?.corners)
    #expect(try back.fileBytes() == p.fileBytes())
    let json = try #require(p.json["panel"]?["corners"])
    #expect(json["topLeft"] == .object(["curve": .string("circular"), "radius": .number(40)]))
    #expect(json["bottomLeft"]?["exponent"] == .number(4))
    // corners change the digest
    var plain = p
    plain.panel?.corners = nil
    #expect(try plain.computedDigest() != p.computedDigest())
    var bare = try syntheticHoleProfile()
    bare.panel = PanelConstruction(technology: .oled)
    #expect(bare.json["panel"]?["corners"] == nil)
  }

  @Test func panelDescriptionFileReadsCorners() throws {
    let corners = try #require(try syntheticCornersProfile().panel?.corners)
    let file = try #require(try syntheticCornersProfile().json["panel"])
    let decoded = try PanelConstruction.decodeFile(try file.canonicalPretty())
    #expect(decoded.corners == corners && decoded.technology == PanelTechnology.oled)
    var bad = try #require(file.objectValue)
    bad["corners"] = .object(["topLeft": .object(["curve": .string("circular"), "radius": .number(5)])])
    #expect(throws: NotchedError.self) { try PanelConstruction.decodeFile(try JSONValue.object(bad).canonicalPretty()) }
  }

  @Test func schemaAcceptsEverySupportedVersionAndRefusesOthers() throws {
    let plain = try syntheticProfile()
    for v in ["0.2", "0.3", "0.4", "0.5", "0.6", "0.7"] {
      let r = try report(plain) { $0["schema"] = .string(v) }
      #expect(!r.problems.contains { $0.hasPrefix("/schema") }, "\(v): \(r.problems)")
    }
    let bad = try report(plain) { $0["schema"] = .string("0.8") }
    #expect(bad.problems.contains { $0.hasPrefix("/schema") })
  }

  @Test func encoderOmitsAbsentBlocks() throws {
    let plain = try #require(try syntheticProfile().json.objectValue)
    #expect(plain["cutout"] == nil && plain["panel"] == nil && plain["contour"] != nil)
    let none = try #require(try syntheticNoneProfile().json.objectValue)
    #expect(none["contour"] == nil, "a none cut-out writes no contour")
    #expect(none["cutout"] == .object(["kind": .string("none")]))
    let photo = try #require(none["panel"]?["subpixelLayout"]?.objectValue)
    #expect(photo["photoDigest"] != nil && photo["verification"] == .string("photo"))
    let hole = try #require(try syntheticHoleProfile().json.objectValue)
    #expect(hole["contour"] != nil)
    let bare = try #require(hole["panel"]?["subpixelLayout"]?.objectValue)
    #expect(bare["photoDigest"] == nil && bare["verification"] == .string("none"))
    var noLayout = try syntheticHoleProfile()
    noLayout.panel = PanelConstruction(technology: .miniLEDLCD)
    #expect(noLayout.json["panel"] == .object(["technology": .string("mini-led-lcd")]))
    // an empty contour on a notch is still written, so the reader reports it by name
    var empty = try syntheticProfile()
    empty.contour = []
    #expect(empty.json["contour"] == .array([]))
  }

  @Test func blocksRoundTripThroughTheCodec() throws {
    for p in [try syntheticHoleProfile(), try syntheticNoneProfile()] {
      let back = try Profile.decode(try JSONValue.parse(try p.fileBytes()))
      #expect(back == p)
      #expect(try back.fileBytes() == p.fileBytes())
    }
  }

  /// No derivation or description of a profile with no contour traps; each says why.
  @Test func noneProfileNeverTraps() throws {
    let p = try syntheticNoneProfile()
    func refused(_ what: String, _ body: () throws -> Void) {
      do {
        try body()
        Issue.record("\(what) did not throw")
      } catch let e as NotchedError {
        #expect(e.code == .profile && e.message.contains("cutout kind none"), "\(what): \(e)")
      } catch {
        Issue.record("\(what): \(error)")
      }
    }
    refused("coverageRaster") { _ = try coverageRaster(p, mode: DisplayMode(width: 3024, height: 1964)) }
    refused("svgPath") { _ = try svgPath(p) }
    refused("rowSpans") { _ = try rowSpans(p) }
    refused("requireContour") { try requireContour(p) }
    var empty = try syntheticProfile()
    empty.contour = []
    #expect(throws: NotchedError.self) { try requireContour(try empty.sealed()) }
  }

  /// A sample plan of an empty or too short contour throws a named error instead of trapping.
  @Test func samplePlanRefusesAnEmptyContour() {
    for contour in [[], [Point<PanelPixels>(x: 1, y: 1)]] {
      do {
        _ = try samplePlan(contour: contour, panelWidth: 3024, panelHeight: 1964)
        Issue.record("\(contour.count) vertices did not throw")
      } catch let e as NotchedError {
        #expect(e.code == .profile && e.message.contains("closed outline"), "\(e)")
      } catch {
        Issue.record("\(error)")
      }
    }
    #expect(resampleClosed([Point<PanelPixels>](), spacing: 0.2).isEmpty)
  }

  /// Only a notch seeds a session; a hole and a none profile are refused with the kind named.
  @Test func onlyANotchSeedsASession() throws {
    try requireNotchSeed(try syntheticProfile())
    for (p, kind) in [(try syntheticNoneProfile(), "none"), (try syntheticHoleProfile(), "hole")] {
      do {
        try requireNotchSeed(p)
        Issue.record("\(kind) seed was accepted")
      } catch let e as NotchedError {
        #expect(e.code == .profile && e.message.contains("cutout kind \(kind)"), "\(e)")
      } catch {
        Issue.record("\(error)")
      }
    }
  }

  /// `.none` on an optional cut-out means nil only: the members are `noCutout` and `noOpening`, and the raw value stays
  /// `none`.
  @Test func noCutoutIsNotSpelledNone() throws {
    let p = try syntheticNoneProfile()
    #expect(p.cutout == Cutout.noOpening && p.cutout != nil)
    #expect(p.cutout?.kind == CutoutKind.noCutout)
    #expect(CutoutKind.noCutout.rawValue == "none")
    #expect(CutoutKind(rawValue: "none") == .noCutout)
    let text = String(decoding: try p.fileBytes(), as: UTF8.self).filter { !$0.isWhitespace }
    #expect(text.contains("\"kind\":\"none\""), "bytes keep the raw value none")
  }

  /// A schema-invalid document with a negative coverage index gets a report, not a trap.
  @Test func negativeCoverageInASchemaInvalidDocumentIsReported() throws {
    var p = try syntheticProfile()
    p.coverage = [CoveragePixel(x: 0, y: -4_611_686_018_427_387_904, value: 0.5, sigma: 0.1)]
    let r = try validateProfile(bytes: try p.sealed().fileBytes())
    #expect(r.profile == nil && !r.problems.isEmpty, "\(r.problems)")
    #expect(!r.problems.contains { $0.contains("lies outside the panel") }, "only the schema's problems: \(r.problems)")
    // the semantic rules refuse the index by themselves
    let found = semanticProblems(try p.sealed())
    #expect(found.contains { $0.contains("lies outside the panel") }, "\(found)")
  }
}

@Suite struct ObserverLayoutRuleTests {
  private func resealed(_ profile: Profile, status: ProfileStatus) throws -> Profile {
    var p = profile
    p.status = status
    p.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
    return try p.sealed()
  }

  @Test func observerProfileAboveSeedNeedsVerifiedLayout() throws {
    let log = try ObserverRig.log(seed: 41, simulated: false)
    let seed = try #require(try reduceObserverLogs([log]).profile)
    let overclaimed = try resealed(seed, status: .measured)
    let problems = try validateProfile(bytes: try overclaimed.fileBytes()).problems
    #expect(problems.contains { $0.hasPrefix("observer-layout-unverified") }, "\(problems)")
    let measured = try #require(try reduceObserverLogs([log], panel: SubpixelLayoutCapTests.verified).profile)
    #expect(measured.status == .measured)
    #expect(try validateProfile(bytes: try measured.fileBytes()).problems == [])
    let unverifiedPanel = SubpixelLayoutCapTests.panel("rgb-stripe", verification: .none)
    var weak = measured
    weak.panel = unverifiedPanel
    #expect(
      try validateProfile(bytes: try weak.sealed().fileBytes()).problems.contains {
        $0.hasPrefix("observer-layout-unverified")
      })
    // a photo-verified layout that is neither rgb-stripe nor bgr-stripe does not lift the rule either
    for name in ["pentile", "uniform"] {
      var other = measured
      other.panel = SubpixelLayoutCapTests.panel(name, verification: .photo(digest: SubpixelLayoutCapTests.photo))
      #expect(
        try validateProfile(bytes: try other.sealed().fileBytes()).problems.contains {
          $0.hasPrefix("observer-layout-unverified")
        }, "\(name)")
    }
    var bgr = measured
    bgr.panel = SubpixelLayoutCapTests.panel("bgr-stripe", verification: .photo(digest: SubpixelLayoutCapTests.photo))
    #expect(try validateProfile(bytes: try bgr.sealed().fileBytes()).problems == [])
    let camera = try syntheticProfile(status: .measured)
    #expect(try validateProfile(bytes: try camera.fileBytes()).problems == [])
  }
}
