import Foundation
import NotchFitCore
import NotchedCore
import NotchedDesign
import NotchedTestSupport
import NotchedTools
import Testing

private let key = ProfileKey(
  modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)

private func record() throws -> ReportedGeometry {
  let top = 32.0
  let inputs = ReportedInputs(
    key: key, osVersion: "0.0", osBuild: "0A0", framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
    pointHeight: 982, backingScale: 2, refreshRate: 60, screenFrame: Rect(x: 0, y: 0, width: 1512, height: 982),
    visibleFrame: Rect(x: 0, y: 0, width: 1512, height: 982 - top),
    safeAreaInsets: ReportedGeometry.Insets(top: top, left: 0, bottom: 0, right: 0),
    auxiliaryTopLeftArea: Rect(x: 0, y: 950, width: 663.5, height: top),
    auxiliaryTopRightArea: Rect(x: 848.5, y: 950, width: 663.5, height: top))
  return try ReportedGeometry(inputs, libraryVersion: "0.5.0")
}

private func outline() throws -> Result<ScreenOutline, OutlineFailure> {
  ScreenOutline.read(
    elements: BezelPathFixture.elements, frame: BezelPathFixture.frame, panelScale: BezelPathFixture.panelScale,
    osBuild: BezelPathFixture.osBuild)
}

/// `doctor` prints the display outline macOS reports, in text and JSON, and never lets it change the status.
@Suite struct DoctorOutlineTests {
  @Test func theTextNamesTheSourceTheCornersTheNotchAndItsOffsetFromTheAreas() throws {
    let report = Operations.doctor(record: try record(), profiles: [], outline: try outline())
    let lines = report.text.split(separator: "\n").map(String.init)
    #expect(lines.count == 8, "\(report.text)")
    #expect(lines[1].hasPrefix("Outline: reported by macOS (bezelPath, build 26C62, scale 1.000)"), "\(lines[1])")
    #expect(lines[2].hasPrefix("Screen corners: top left superellipse R 7"), "\(lines[2])")
    #expect(lines[2].contains("bottom left square; bottom right square"))
    #expect(lines[3].hasPrefix("Notch: x 13"), "\(lines[3])")
    // the areas give 663.5...848.5 pt, 1327...1697 px, and the path says the same
    #expect(lines[4] == "Notch vs macOS areas: left 0.0 px, right 0.0 px", "\(lines[4])")
    #expect(lines[5].hasPrefix("Profile: none published"))
  }

  @Test func theJSONCarriesTheSamePiecesAndNeverChangesTheAnswer() throws {
    let report = Operations.doctor(record: try record(), profiles: [], outline: try outline())
    let json = try #require(report.json["outline"])
    #expect(json["read"] == .bool(true) && json["method"] == .string("macos-bezel-path"))
    #expect(json["source"]?["osBuild"] == .string("26C62") && json["source"]?["scale"]?.doubleValue == 1)
    #expect(json["pieces"]?.objectValue?.count == 8)
    #expect(json["pieces"]?["bottomLeft"]?["shape"]?["kind"] == .string("square"))
    #expect(json["pieces"]?["topLeft"]?["shape"]?["kind"] == .string("superellipse"))
    #expect(abs(json["offsetFromReported"]?["left"]?.doubleValue ?? 9) < 0.05)
    #expect(abs(json["offsetFromReported"]?["right"]?.doubleValue ?? 9) < 0.05)
    // reported geometry never raises trust: the cut-out answer and the exit status are what they were
    let plain = Operations.doctor(record: try record(), profiles: [])
    #expect(report.cutout == plain.cutout && report.exitStatus == plain.exitStatus)
  }

  /// The fit NotchFit saves in the profile is the one `doctor` prints: the same curve, radius, exponent and deviation of
  /// each of the eight pieces, to the thousandth the file keeps.
  @Test func theProfileStoresWhatDoctorPrints() throws {
    let read = try outline()
    let o = try read.get()
    let report = Operations.doctor(record: try record(), profiles: [], outline: read)
    let pieces = try #require(report.json["outline"]?["pieces"])
    let profile = try HandFit.start(outline: o, panelWidth: 3024, panelHeight: 1964).profile(
      key: key, fingerprint: Fingerprint(reportedNotch: Rect(x: 663.5, y: 0, width: 185, height: 32), scale: 2),
      date: "2026-12-21", contributor: "tester", outline: o.source)
    let stored = try #require(profile.measurements.first { $0.method == .macosBezelPath }?.fits)
    #expect(stored.named.count == 8)
    for (name, fit) in stored.named {
      let printed = try #require(pieces[name], "\(name)")
      let shape = try #require(printed["shape"], "\(name)")
      #expect(abs(fit.deviation - (printed["maxDeviation"]?.doubleValue ?? 99)) <= 0.0005 + 1e-9, "\(name) deviation")
      switch fit.curve {
      case .square: #expect(shape["kind"] == .string("square"), "\(name)")
      case .circular:
        #expect(shape["kind"] == .string("circular"), "\(name)")
        #expect(abs(fit.radius - (shape["radius"]?.doubleValue ?? 99)) <= 0.0005 + 1e-9, "\(name) radius")
      case .superellipse(let n):
        #expect(shape["kind"] == .string("superellipse"), "\(name)")
        #expect(abs(fit.radius - (shape["radius"]?.doubleValue ?? 99)) <= 0.0005 + 1e-9, "\(name) radius")
        #expect(abs(n - (shape["exponent"]?.doubleValue ?? 99)) <= 0.0005 + 1e-9, "\(name) exponent")
      }
    }
    // and what the text says of the corners and the largest deviation is what the file holds
    let largest = stored.named.map(\.fit.deviation).max() ?? 0
    #expect(report.text.contains("largest fit deviation \(String(format: "%.2f", largest)) px"), "\(report.text)")
    #expect(
      report.text.contains("top left superellipse R \(String(format: "%.1f", stored.topLeft.radius))"), "\(report.text)"
    )
    // reading the file back gives the same fits
    let back = try validateProfile(bytes: try profile.fileBytes())
    #expect(back.problems == [] && back.profile?.measurements[1].fits == stored)
  }

  @Test func aFailedReadIsNamedAndTheRestOfTheReportStands() throws {
    let report = Operations.doctor(record: try record(), profiles: [], outline: .failure(.noPath))
    #expect(report.text.contains("Outline: not read (the screen has no bezelPath)"))
    #expect(report.json["outline"]?["read"] == .bool(false))
    #expect(report.json["outline"]?["reason"] == .string("the screen has no bezelPath"))
  }

  /// No read tried (a record file): the report is exactly the four lines and the keys it always had.
  @Test func withoutAReadTheReportIsUnchanged() throws {
    let report = Operations.doctor(record: try record(), profiles: [])
    #expect(report.text.split(separator: "\n").count == 4)
    #expect(report.json["outline"] == nil)
  }
}
