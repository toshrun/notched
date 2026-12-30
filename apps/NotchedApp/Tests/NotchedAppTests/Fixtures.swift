import AppKit
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import NotchedMeasure
import NotchedProfiles
import Testing

@testable import NotchFit
@testable import NotchedApp

/// Mac17,2's built-in display, keyed as its published profile is. Its display id is one no screen has, so nothing is
/// read from the Mac the tests run on.
func display(
  mode: (Int, Int) = (3024, 1964), points: (Double, Double) = (1512, 982), notch: Bool = true,
  name: String = "Built-in Retina Display"
) -> DisplayFacts {
  let geometry = DisplayGeometry(
    panelWidth: 3024, panelHeight: 1964, framebufferWidth: mode.0, framebufferHeight: mode.1, pointWidth: points.0,
    pointHeight: points.1)
  return DisplayFacts(
    displayID: 0x7fff_ff01, isMain: true, isBuiltIn: true, name: name, key: macKey,
    fingerprint: Fingerprint(
      reportedNotch: notch ? Rect(x: 665, y: 0, width: 185, height: 32) : nil, scale: geometry.scale),
    geometry: geometry)
}

let macKey = ProfileKey(
  modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41052)

/// The one profile published for Mac17,2.
func publishedProfile() throws -> Profile { try #require(BundledProfiles.profile(for: macKey)) }

/// The published profile at `measured`, a rung above the `seed` it ships at, so a home screen with it tells the
/// profile's trust from a seed's. A copy, its id naming it measured rather than hand fit: the bundled profile is left
/// as it is.
func measuredProfile() throws -> Profile {
  var profile = try publishedProfile()
  profile.status = .measured
  profile.id = profile.id.replacingOccurrences(of: "-hand-fit-", with: "-measured-")
  return profile
}

/// A seed hand fit for Mac17,2 dated `date`, as NotchFit saves one.
func seed(_ date: String) throws -> Profile {
  let fit = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return try fit.profile(
    key: macKey, fingerprint: Fingerprint(reportedNotch: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2),
    date: date, contributor: "tester")
}

/// A hole fit for Mac17,2 dated `date`.
func holeSeed(_ date: String) throws -> Profile {
  try HoleFit.start(panelWidth: 3024, panelHeight: 1964, reportedDepth: 64).profile(
    key: macKey, fingerprint: Fingerprint(reportedNotch: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2),
    date: date, contributor: "tester")
}

/// The home screen for `verdict`, on macOS 26.2, from the given files and the screen corners macOS reports. `results`
/// is the Results row's count of saved files; nil counts the seed and hole fit given, the files Results would list.
func home(
  _ verdict: DisplayVerdict, published: [Profile] = [], seed: Profile? = nil, holeSeed: Profile? = nil,
  model: String = "Mac17,2", screenCorners: [ScreenCornerID: ScreenCornerOrigin]? = nil,
  measure: MeasureHistory = .none, results: Int? = nil
) -> HomeState {
  HomeState(
    verdict: verdict, model: model, catalogue: BundledCatalogue.catalogue, macOS: "macOS 26.2", published: published,
    seed: seed, holeSeed: holeSeed, screenCorners: screenCorners, measure: measure,
    results: results ?? [seed, holeSeed].compactMap { $0 }.count)
}

/// A screen whose four corners macOS reports square: Screen corners has nothing to fit on it.
let squareCorners: [ScreenCornerID: ScreenCornerOrigin] = Dictionary(
  uniqueKeysWithValues: ScreenCornerID.allCases.map { ($0, .square) })

/// A new empty folder of its own, removed when the test is done with it.
func temporaryFolder() throws -> URL {
  let url = FileManager.default.temporaryDirectory.appendingPathComponent("notched-app-tests-\(UUID().uuidString)")
  try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
  return url
}

/// The files in `folder`.
func files(in folder: URL) throws -> [String] {
  try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
}

/// A 16-inch built-in display at its default size, keyed `model`, with or without a reported rectangle: simulated
/// facts, as no such Mac has been tested.
func holeFacts(model: String, rectangle: Bool, scaled: Bool = false) -> DisplayFacts {
  let geometry = DisplayGeometry(
    panelWidth: 3472, panelHeight: 2266, framebufferWidth: scaled ? 3840 : 3472,
    framebufferHeight: scaled ? 2506 : 2266,
    pointWidth: scaled ? 1920 : 1736, pointHeight: scaled ? 1253 : 1133)
  return DisplayFacts(
    displayID: 0x7fff_ff02, isMain: true, isBuiltIn: true, name: "Built-in Liquid Retina XDR Display",
    key: ProfileKey(
      modelIdentifier: model, panelWidth: 3472, panelHeight: 2266, displayVendor: 1552, displayProduct: 1),
    fingerprint: Fingerprint(
      reportedNotch: rectangle ? Rect(x: 770, y: 0, width: 196, height: 32) : nil, scale: geometry.scale),
    geometry: geometry)
}
