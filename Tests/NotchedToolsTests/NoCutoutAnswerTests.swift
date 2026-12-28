import Foundation
import NotchedCore
import NotchedProfiles
import NotchedTools
import Testing

private let key = ProfileKey(
  modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)

private func catalogue(expected: CutoutKind?) -> ModelCatalogue {
  let source = ModelCatalogue.Source(
    id: "s1", publisher: "P", title: "T", dated: nil, read: "2026-12-01", supports: "x", url: "https://example.com")
  return ModelCatalogue(
    sources: [source],
    models: [
      ModelCatalogue.Model(
        modelIdentifier: "Test1,1", name: "One", identifierSources: ["s1"],
        expectedCutout: expected.map { .init(kind: $0, sources: ["s1"]) })
    ])
}

private func record(notch: Bool) throws -> ReportedGeometry {
  let top = 32.0
  let inputs = ReportedInputs(
    key: key, osVersion: "0.0", osBuild: "0A0", framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
    pointHeight: 982, backingScale: 2, refreshRate: 60, screenFrame: Rect(x: 0, y: 0, width: 1512, height: 982),
    visibleFrame: Rect(x: 0, y: 0, width: 1512, height: 982 - top),
    safeAreaInsets: ReportedGeometry.Insets(top: notch ? top : 0, left: 0, bottom: 0, right: 0),
    auxiliaryTopLeftArea: notch ? Rect(x: 0, y: 950, width: 664, height: top) : nil,
    auxiliaryTopRightArea: notch ? Rect(x: 848, y: 950, width: 664, height: top) : nil)
  return try ReportedGeometry(inputs, libraryVersion: "0.5.0")
}

/// A model the catalogue states has no cut-out is answered `none` / `measured` by `doctor`, with no profile missing;
/// every other no-cut-out display stays `systemReported`.
@Suite struct NoCutoutAnswerTests {
  @Test func aCataloguedNoCutoutModelIsNoneAndMeasuredWithExitZero() throws {
    let report = Operations.doctor(
      record: try record(notch: false), profiles: [], catalogue: catalogue(expected: .noCutout))
    #expect(report.cutout.kind == .noCutout && report.cutout.trust == "measured" && report.cutout.sources == ["s1"])
    #expect(report.exitStatus == 0)
    #expect(report.safeAreaTop == 0)
    #expect(report.json["cutout"]?["kind"] == .string("none") && report.json["cutout"]?["trust"] == .string("measured"))
    #expect(report.json["safeAreaTop"]?.doubleValue == 0)
    #expect(report.text.contains("Profile: none needed: no cut-out"))
  }

  @Test func anUnstatedNoCutoutDisplayIsSystemReportedExitsZeroAndAsksForNoProfile() throws {
    for expected in [nil] as [CutoutKind?] {
      let report = Operations.doctor(
        record: try record(notch: false), profiles: [], catalogue: catalogue(expected: expected))
      #expect(report.cutout.kind == .noCutout && report.cutout.trust == "systemReported")
      #expect(report.exitStatus == 0)
      #expect(!report.text.contains("Fit it by hand") && !report.goodFor.contains("not the real shape"))
      #expect(
        report.next == "Cut-out unknown: macOS reports none and the catalogue does not state it; nothing to profile.")
      #expect(report.cutout.isUnknown && report.json["cutout"]?["unknown"] == .bool(true))
      #expect(report.text.contains("Profile: none needed: cut-out unknown"))
    }
  }

  /// A model the catalogue states a notch or hole for, on a display macOS reports no cut-out for, with no profile: no
  /// rectangle is reported to fall back to, so the answer says no cut-out was reported, asks for a profile, and exits
  /// with the missing-profile status.
  @Test func aStatedCutoutMacOSDoesNotReportNeedsAProfile() throws {
    for expected in [CutoutKind.notch, .hole] {
      let report = Operations.doctor(
        record: try record(notch: false), profiles: [], catalogue: catalogue(expected: expected))
      #expect(report.exitStatus == DoctorReport.noProfileExitStatus)
      #expect(report.next == "Send what macOS reports: notched report --contribute")
      #expect(report.goodFor.hasPrefix("No cut-out reported"))
      #expect(!report.goodFor.contains("rectangle") && !report.text.contains("falls back"))
      #expect(!report.cutout.hasNothingToProfile && !report.cutout.isUnknown)
    }
  }

  @Test func aStatedNoCutoutOrAProfileKeepsNothingToProfile() throws {
    #expect(
      CutoutAnswer(key: key, reportsCutout: false, profile: nil, catalogue: catalogue(expected: .noCutout))
        .hasNothingToProfile)
    #expect(
      CutoutAnswer(key: key, reportsCutout: false, profile: nil, catalogue: catalogue(expected: nil))
        .hasNothingToProfile)
  }

  /// An external display has no catalogue row to state its cut-out, so its cut-out is never unknown.
  @Test func anExternalDisplayIsNeverUnknown() {
    for builtIn in [true, false] {
      let answer = CutoutAnswer(
        key: key, reportsCutout: false, profile: nil, catalogue: catalogue(expected: nil), isBuiltIn: builtIn)
      #expect(answer.isUnknown == builtIn && answer.json["unknown"] == .bool(builtIn))
      #expect(answer.kind == .noCutout && answer.trust == "systemReported")
    }
  }

  /// A built-in display that reports no cut-out is not unknown when the catalogue states one (a hole, a notch) or a
  /// profile matches: the answer is the display's "no profile", never "cut-out unknown".
  @Test func aStatedCutoutOrAProfileIsNeverUnknown() throws {
    for expected in [CutoutKind.hole, .notch, .noCutout] {
      let answer = CutoutAnswer(
        key: key, reportsCutout: false, profile: nil, catalogue: catalogue(expected: expected))
      #expect(!answer.isUnknown && answer.json["unknown"] == .bool(false))
      let report = Operations.doctor(
        record: try record(notch: false), profiles: [], catalogue: catalogue(expected: expected))
      #expect(report.json["cutout"]?["unknown"] == .bool(false))
      #expect(!report.text.contains("Cut-out unknown") && !report.goodFor.contains("Cut-out unknown"))
    }
    let matched = try loadProfile(atPath: seedVector)
    let withProfile = CutoutAnswer(
      key: matched.key, reportsCutout: false, profile: matched, catalogue: catalogue(expected: nil))
    #expect(!withProfile.isUnknown && withProfile.json["unknown"] == .bool(false))
  }

  /// A stated absence and a missing profile are both answered, but only the unrecorded cut-out is `unknown`.
  @Test func unknownIsApartFromNoProfileAndFromNone() throws {
    let stated = Operations.doctor(
      record: try record(notch: false), profiles: [], catalogue: catalogue(expected: .noCutout))
    #expect(!stated.cutout.isUnknown && stated.json["cutout"]?["unknown"] == .bool(false))
    let missing = Operations.doctor(record: try record(notch: true), profiles: [], catalogue: catalogue(expected: nil))
    #expect(!missing.cutout.isUnknown && missing.json["cutout"]?["unknown"] == .bool(false))
    #expect(missing.next.hasPrefix("Fit it by hand") && missing.exitStatus == 4)
  }

  @Test func theBundledCatalogueStatesTheM1AirHasNoCutout() throws {
    let m1Air = ProfileKey(
      modelIdentifier: "MacBookAir10,1", panelWidth: 2560, panelHeight: 1600, displayVendor: 1552, displayProduct: 41000
    )
    let inputs = ReportedInputs(
      key: m1Air, osVersion: "0.0", osBuild: "0A0", framebufferWidth: 2560, framebufferHeight: 1600, pointWidth: 1280,
      pointHeight: 800, backingScale: 2, refreshRate: 60, screenFrame: Rect(x: 0, y: 0, width: 1280, height: 800),
      visibleFrame: Rect(x: 0, y: 0, width: 1280, height: 775),
      safeAreaInsets: ReportedGeometry.Insets(top: 0, left: 0, bottom: 0, right: 0),
      auxiliaryTopLeftArea: nil, auxiliaryTopRightArea: nil)
    let report = Operations.doctor(
      record: try ReportedGeometry(inputs, libraryVersion: "0.5.0"), profiles: [], catalogue: BundledCatalogue.catalogue
    )
    #expect(report.cutout.kind == .noCutout && report.cutout.trust == "measured")
    #expect(!report.cutout.sources.isEmpty)
    #expect(report.exitStatus == 0)
  }

  /// A listed Mac whose display reports no cut-out (injected facts): one Air and one Pro, the answer is the stated
  /// notch with a missing profile, never "unknown".
  @Test func theBundledCatalogueStatesTheNotchOfAnAirAndAPro() throws {
    let macs: [(id: String, width: Int, height: Int)] = [("Mac14,2", 2560, 1664), ("Mac14,5", 3024, 1964)]
    for mac in macs {
      let key = ProfileKey(
        modelIdentifier: mac.id, panelWidth: mac.width, panelHeight: mac.height, displayVendor: 1552,
        displayProduct: 41000)
      let inputs = ReportedInputs(
        key: key, osVersion: "0.0", osBuild: "0A0", framebufferWidth: mac.width, framebufferHeight: mac.height,
        pointWidth: Double(mac.width / 2), pointHeight: Double(mac.height / 2), backingScale: 2, refreshRate: 60,
        screenFrame: Rect(x: 0, y: 0, width: Double(mac.width / 2), height: Double(mac.height / 2)),
        visibleFrame: Rect(x: 0, y: 0, width: Double(mac.width / 2), height: Double(mac.height / 2) - 32),
        safeAreaInsets: ReportedGeometry.Insets(top: 0, left: 0, bottom: 0, right: 0),
        auxiliaryTopLeftArea: nil, auxiliaryTopRightArea: nil)
      let report = Operations.doctor(
        record: try ReportedGeometry(inputs, libraryVersion: "0.5.0"), profiles: [],
        catalogue: BundledCatalogue.catalogue)
      #expect(!report.cutout.isUnknown, "\(mac.id)")
      #expect(report.json["cutout"]?["unknown"] == .bool(false), "\(mac.id)")
      #expect(!report.text.lowercased().contains("unknown"), "\(mac.id): \(report.text)")
      #expect(!report.goodFor.lowercased().contains("unknown") && !report.next.lowercased().contains("unknown"))
      #expect(report.exitStatus == DoctorReport.noProfileExitStatus, "\(mac.id)")
    }
  }

  @Test func aReportedCutoutIsNeverOverruledByTheCatalogue() throws {
    let report = Operations.doctor(
      record: try record(notch: true), profiles: [], catalogue: catalogue(expected: .noCutout))
    #expect(report.cutout.kind == .notch && report.cutout.trust == "systemReported")
    #expect(report.safeAreaTop == 32)
    #expect(report.exitStatus == DoctorReport.noProfileExitStatus)
  }

  /// `Mac17,10` as the bundled catalogue states it (a hole) with a rectangle macOS reports and no profile: the rectangle
  /// is kept, the kind is unknown, and one line names the source and the hole fit; nothing says notch.
  @Test func aHoleStatedMacWithAReportedRectangleHasAnUnknownKind() throws {
    let mac = ProfileKey(
      modelIdentifier: "Mac17,10", panelWidth: 3472, panelHeight: 2266, displayVendor: 1552, displayProduct: 41000)
    let top = 32.0
    let inputs = ReportedInputs(
      key: mac, osVersion: "0.0", osBuild: "0A0", framebufferWidth: 3472, framebufferHeight: 2266, pointWidth: 1736,
      pointHeight: 1133, backingScale: 2, refreshRate: 60, screenFrame: Rect(x: 0, y: 0, width: 1736, height: 1133),
      visibleFrame: Rect(x: 0, y: 0, width: 1736, height: 1133 - top),
      safeAreaInsets: ReportedGeometry.Insets(top: top, left: 0, bottom: 0, right: 0),
      auxiliaryTopLeftArea: Rect(x: 0, y: 1101, width: 776, height: top),
      auxiliaryTopRightArea: Rect(x: 960, y: 1101, width: 776, height: top))
    let report = Operations.doctor(
      record: try ReportedGeometry(inputs, libraryVersion: "0.5.0"), profiles: [], catalogue: BundledCatalogue.catalogue
    )
    #expect(report.reportedRectangle != nil && report.safeAreaTop == top)
    #expect(report.cutout.kind == nil && report.cutout.trust == "systemReported")
    #expect(report.cutout.statedKind == .hole && report.cutout.sources == ["sixcolors-review"])
    #expect(report.exitStatus == DoctorReport.noProfileExitStatus)
    #expect(
      report.next == "A source describes a hole (sixcolors-review) and a hole fit is the next step: notched fit")
    #expect(!report.text.lowercased().replacingOccurrences(of: "notched", with: "").contains("notch"), "\(report.text)")
    #expect(report.text.contains("Next: A source describes a hole (sixcolors-review)"))
    let cutout = try #require(report.json["cutout"])
    #expect(cutout["kind"] == .string("unknown") && cutout["trust"] == .string("systemReported"))
    #expect(cutout["statedKind"] == .string("hole") && cutout["sources"] == .array([.string("sixcolors-review")]))
    #expect(report.json["reportedRectangle"] != .null)
    // `identify` and `list_displays` share the answer
    #expect(
      CutoutAnswer(key: mac, reportsCutout: true, profile: nil, catalogue: BundledCatalogue.catalogue).json == cutout)
  }

  /// A source that states a notch, and a profile, answer as before: a notch, `systemReported` or the profile's status,
  /// with no `statedKind`.
  @Test func aNotchStatedMacOrAProfileReadsAsBefore() throws {
    let notchStated = Operations.doctor(
      record: try record(notch: true), profiles: [], catalogue: catalogue(expected: .notch))
    #expect(notchStated.cutout.kind == .notch && notchStated.cutout.trust == "systemReported")
    #expect(notchStated.cutout.statedKind == nil && notchStated.json["cutout"]?["statedKind"] == nil)
    #expect(notchStated.json["cutout"]?["kind"] == .string("notch"))
    #expect(notchStated.next == "Fit it by hand: notched fit")
    #expect(notchStated.goodFor.hasPrefix("The outline falls back to the rectangle macOS reports"))

    let matched = try loadProfile(atPath: seedVector)
    let withProfile = CutoutAnswer(
      key: matched.key, reportsCutout: true, profile: matched, catalogue: catalogue(expected: .hole))
    #expect(withProfile.kind == matched.resolvedCutout.kind && withProfile.trust == matched.status.rawValue)
    #expect(withProfile.statedKind == nil && withProfile.json["statedKind"] == nil)
    // a stated hole where macOS reports nothing is the "no cut-out reported" answer, not this one
    let noRectangle = Operations.doctor(
      record: try record(notch: false), profiles: [], catalogue: catalogue(expected: .hole))
    #expect(noRectangle.cutout.statedKind == nil && noRectangle.cutout.kind == .noCutout)
  }
}
