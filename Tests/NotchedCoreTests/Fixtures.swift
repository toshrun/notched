import Foundation
import NotchFitCore
import NotchedCore
import NotchedDesign
import NotchedTestSupport

/// A synthetic profile: a 368×64 px notch with round lower corners of radius 20 at the top of a 3024×1964 panel.
/// Not a measurement of any device.
func syntheticProfile(status: ProfileStatus = .seed, id: String = "synthetic-test") throws -> Profile {
  let mask = circleCornerMask(
    model: "Test1,1", panelWidth: 3024, panelHeight: 1964, rect: rect(1328, 0, 368, 64), radius: 20)
  let contour = try mask.staircase().map { ContourVertex(x: $0.x, y: $0.y, sigma: 0.25) }
  let authoritative = status.isAuthoritative
  return try Profile(
    id: id,
    key: ProfileKey(
      modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227),
    fingerprint: Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2),
    contour: contour, status: status, scope: .model,
    error: authoritative ? ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3) : ProfileError(),
    measurements: [
      Measurement(
        method: authoritative ? .edgeIntegration : .rowMask, version: "0.0.0", date: "2026-11-03", contributor: "test")
    ],
    evidenceDigest: authoritative ? SHA256.hash(Array("evidence".utf8)).prefixed : nil
  ).sealed()
}

/// A synthetic hole: a circle of radius 12 px centred at (1512, 40) on a 3024×1964 panel, clockwise, about 0.2 px
/// between vertices, in schema 0.4 with a stated panel construction. Not a measurement of any device.
func syntheticHoleProfile(id: String = "synthetic-hole") throws -> Profile {
  let count = 384
  let contour = (0..<count).map { i -> ContourVertex in
    let t = 2 * Double.pi * Double(i) / Double(count)
    return ContourVertex(x: 1512 + 12 * cos(t), y: 40 + 12 * sin(t), sigma: 0.25)
  }
  return try Profile(
    schema: Profile.cutoutSchemaVersion, id: id,
    key: ProfileKey(
      modelIdentifier: "Test2,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41228),
    fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
    contour: contour, status: .seed, scope: .model,
    measurements: [Measurement(method: .probe, version: "0.0.0", date: "2026-11-03", contributor: "test")],
    cutout: .hole(.interior),
    panel: PanelConstruction(
      technology: .oled, subpixelLayout: PanelSubpixelLayout(name: "rgb-stripe", verification: .none))
  ).sealed()
}

/// A synthetic display with no cut-out: no contour, one `reported` measurement, a panel whose layout was checked
/// against a photo (the digest of a made-up string, no photo exists). Not a measurement of any device.
func syntheticNoneProfile(id: String = "synthetic-none") throws -> Profile {
  try Profile(
    schema: Profile.cutoutSchemaVersion, id: id,
    key: ProfileKey(
      modelIdentifier: "Test3,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41229),
    fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
    contour: [], status: .reported, scope: .model,
    measurements: [Measurement(method: .reported, version: "0.0.0", date: "2026-11-03", contributor: "test")],
    cutout: Cutout.noOpening,
    panel: PanelConstruction(
      technology: .lcd,
      subpixelLayout: PanelSubpixelLayout(
        name: "rgb-stripe", verification: .photo(digest: SHA256.hash(Array("synthetic photo".utf8)).prefixed)))
  ).sealed()
}

/// A synthetic notch seed in schema 0.5 with four hand-fit corners: a circular pair on top (radius 40 px) and a
/// superellipse pair below (radius 56 px, exponent 4). Not a measurement of any device.
func syntheticCornersProfile(id: String = "synthetic-corners") throws -> Profile {
  let notch = try syntheticProfile()
  return try Profile(
    id: id,
    key: ProfileKey(
      modelIdentifier: "Test4,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41230),
    fingerprint: notch.fingerprint, contour: notch.contour, status: .seed, scope: .model,
    measurements: [Measurement(method: .handFit, version: "0.0.0", date: "2026-11-03", contributor: "test")],
    panel: PanelConstruction(
      technology: .oled, subpixelLayout: PanelSubpixelLayout(name: "rgb-stripe", verification: .none),
      corners: PanelCorners(
        topLeft: .circular(radius: 40), topRight: .circular(radius: 40),
        bottomLeft: .superellipse(radius: 56, exponent: 4), bottomRight: .superellipse(radius: 56, exponent: 4)))
  ).sealed()
}

/// A synthetic notchless display in schema 0.5: no contour, one `reported` measurement, four circular corners of
/// radius 40 px. Not a measurement of any device.
func syntheticNoneProfile05(id: String = "synthetic-none") throws -> Profile {
  try Profile(
    id: id,
    key: ProfileKey(
      modelIdentifier: "Test3,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41229),
    fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
    contour: [], status: .reported, scope: .model,
    measurements: [Measurement(method: .reported, version: "0.0.0", date: "2026-11-03", contributor: "test")],
    cutout: Cutout.noOpening,
    panel: PanelConstruction(
      technology: .lcd,
      corners: PanelCorners(
        topLeft: .circular(radius: 40), topRight: .circular(radius: 40), bottomLeft: .circular(radius: 40),
        bottomRight: .circular(radius: 40)))
  ).sealed()
}

/// A synthetic notch seed in schema 0.7: the notch of the top-level seed, a `hand-fit` measurement, circular top
/// corners of radius 40 px and square bottom corners, as macOS reports a MacBook's, and a panel with no technology, as
/// a hand fit of the corners does not know it. Not a measurement of any device.
func syntheticSquareCornersProfile(id: String = "synthetic-square-corners") throws -> Profile {
  let notch = try syntheticProfile()
  return try Profile(
    id: id,
    key: ProfileKey(
      modelIdentifier: "Test7,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41233),
    fingerprint: notch.fingerprint, contour: notch.contour, status: .seed, scope: .model,
    measurements: [Measurement(method: .handFit, version: "0.0.0", date: "2026-12-26", contributor: "test")],
    panel: PanelConstruction(
      corners: PanelCorners(
        topLeft: .circular(radius: 40), topRight: .circular(radius: 40), bottomLeft: .square, bottomRight: .square))
  ).sealed()
}

/// A synthetic notch seed in schema 0.7 with one corner of each state: circular top corners of radius 40 px, a square
/// bottom-left corner, and the bottom-right corner left out, as nobody measured it; no panel technology. Not a
/// measurement of any device.
func syntheticOpenCornersProfile(id: String = "synthetic-open-corners") throws -> Profile {
  let notch = try syntheticProfile()
  return try Profile(
    id: id,
    key: ProfileKey(
      modelIdentifier: "Test8,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41234),
    fingerprint: notch.fingerprint, contour: notch.contour, status: .seed, scope: .model,
    measurements: [Measurement(method: .handFit, version: "0.0.0", date: "2026-12-26", contributor: "test")],
    panel: PanelConstruction(
      corners: PanelCorners(topLeft: .circular(radius: 40), topRight: .circular(radius: 40), bottomLeft: .square))
  ).sealed()
}

/// The package's root directory.
let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// A circle of radius `radius` about (`cx`, `cy`), clockwise on the panel, about 0.2 px between vertices.
private func circleContour(cx: Double, cy: Double, radius: Double) -> [ContourVertex] {
  let count = Int((2 * Double.pi * radius / 0.2).rounded())
  return (0..<count).map { i in
    let t = 2 * Double.pi * Double(i) / Double(count)
    return ContourVertex(x: cx + radius * cos(t), y: cy + radius * sin(t), sigma: 0.25)
  }
}

/// A horizontal stadium touching the top edge, clockwise on the panel from the left end of its top side, about 0.2 px
/// between vertices: half length `halfLength`, radius `radius`, centre (`cx`, `radius`), so its top side lies on y = 0.
func topEdgeStadiumContour(cx: Double, halfLength: Double, radius: Double) -> [ContourVertex] {
  let cy = radius
  let straight = Int((2 * halfLength / 0.2).rounded())
  let arc = Int((Double.pi * radius / 0.2).rounded())
  var out: [ContourVertex] = []
  for i in 0..<straight {
    out.append(ContourVertex(x: cx - halfLength + 2 * halfLength * Double(i) / Double(straight), y: 0, sigma: 0.25))
  }
  for i in 0..<arc {
    let t = -Double.pi / 2 + Double.pi * Double(i) / Double(arc)
    out.append(ContourVertex(x: cx + halfLength + radius * cos(t), y: cy + radius * sin(t), sigma: 0.25))
  }
  for i in 0..<straight {
    out.append(
      ContourVertex(x: cx + halfLength - 2 * halfLength * Double(i) / Double(straight), y: 2 * radius, sigma: 0.25))
  }
  for i in 0..<arc {
    let t = Double.pi / 2 + Double.pi * Double(i) / Double(arc)
    out.append(ContourVertex(x: cx - halfLength + radius * cos(t), y: cy + radius * sin(t), sigma: 0.25))
  }
  return out
}

/// A synthetic island-style cut-out in schema 0.5: a stadium 100 px long between its round ends and 36 px tall, centred
/// on x = 1512 with its top side on the panel's top edge: kind `hole`, attachment `top-edge`. Not a measurement of any
/// device.
func syntheticIslandProfile(id: String = "synthetic-island") throws -> Profile {
  try Profile(
    schema: Profile.cornersSchemaVersion, id: id,
    key: ProfileKey(
      modelIdentifier: "Test5,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41231),
    fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
    contour: topEdgeStadiumContour(cx: 1512, halfLength: 50, radius: 18), status: .seed, scope: .model,
    measurements: [Measurement(method: .probe, version: "0.0.0", date: "2026-11-03", contributor: "test")],
    cutout: .hole(.topEdge),
    panel: PanelConstruction(
      technology: .oled, subpixelLayout: PanelSubpixelLayout(name: "rgb-stripe", verification: .none))
  ).sealed()
}

/// A synthetic hole-punch cut-out in schema 0.5: a circle of radius 14 px centred at (1480, 36), inside the panel:
/// kind `hole`, attachment `interior`. Not a measurement of any device.
func syntheticHolePunchProfile(id: String = "synthetic-hole-punch") throws -> Profile {
  try Profile(
    schema: Profile.cornersSchemaVersion, id: id,
    key: ProfileKey(
      modelIdentifier: "Test6,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41232),
    fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
    contour: circleContour(cx: 1480, cy: 36, radius: 14), status: .seed, scope: .model,
    measurements: [Measurement(method: .probe, version: "0.0.0", date: "2026-11-03", contributor: "test")],
    cutout: .hole(.interior),
    panel: PanelConstruction(
      technology: .oled, subpixelLayout: PanelSubpixelLayout(name: "rgb-stripe", verification: .none))
  ).sealed()
}

/// A Mac17,2's seed in schema 0.6, as NotchFit saves it when it starts from the display outline: Apple's real
/// `bezelPath` (Mac17,2, macOS 27.3 build 26C62; BezelPathFixture) read, fitted, and the fit started from it. It carries
/// a `hand-fit` and a `macos-bezel-path` measurement, and the fit of each piece of the path. The display's vendor and
/// product ids are placeholders.
func proBezelPathProfile() throws -> Profile {
  let outline = try ScreenOutline.read(
    elements: BezelPathFixture.elements, frame: BezelPathFixture.frame, panelScale: BezelPathFixture.panelScale,
    osBuild: BezelPathFixture.osBuild
  ).get()
  let fit = HandFit.start(outline: outline, panelWidth: 3024, panelHeight: 1964)
  return try fit.profile(
    key: ProfileKey(
      modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41230),
    fingerprint: Fingerprint(reportedNotch: Rect(x: 663.5, y: 0, width: 185, height: 32), scale: 2),
    date: "2026-12-21", contributor: "vector", outline: outline.source)
}
