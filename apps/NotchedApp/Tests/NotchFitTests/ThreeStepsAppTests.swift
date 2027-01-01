import AppKit
import Foundation
import NotchFitCore
import NotchedCore
import NotchedDesign
import NotchedMac
import Testing

@testable import NotchFit

// The fit run by `AppController` on a temporary seeds folder: where it starts (decision 253.11), the three Returns that
// write the seed on a panel whose bottom screen corners are square (253.2) or with no outline (253.46), what is saved of
// values filled in (253.47), and F on Save (253.22). Every read is the
// test's own: the seed and published fits through `reading`, the outline through `readOutline`, Finder through
// `reveal`.

private let key = ProfileKey(
  modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41052)

private let fingerprint = Fingerprint(reportedNotch: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)

/// The display with `key`, at its default size, with the 185 × 32 pt notch at x 665 reported. Its display id is one no
/// screen has, so nothing is read from the Mac the tests run on.
private func display(_ key: ProfileKey = key) -> DisplayFacts {
  let geometry = DisplayGeometry(
    panelWidth: key.panelWidth, panelHeight: key.panelHeight, framebufferWidth: key.panelWidth,
    framebufferHeight: key.panelHeight, pointWidth: Double(key.panelWidth) / 2,
    pointHeight: Double(key.panelHeight) / 2)
  return DisplayFacts(
    displayID: 0x7fff_ff01, isMain: true, isBuiltIn: true, name: "Built-in Retina Display", key: key,
    fingerprint: Fingerprint(reportedNotch: Rect(x: 665, y: 0, width: 185, height: 32), scale: geometry.scale),
    geometry: geometry)
}

/// A mirrored fit on the panel of `key` with circular lower corners of `corner` px and shoulders of `shoulder` px.
private func fit(
  _ key: ProfileKey = key, halfWidth: Double, depth: Double, corner: Double, shoulder: Double, exponent: Double = 2
) -> HandFit {
  var f = HandFit(panelWidth: key.panelWidth, panelHeight: key.panelHeight, halfWidth: halfWidth, depth: depth)
  f.setCircularCorner(corner)
  f.setShoulder(shoulder)
  f.setExponent(exponent)
  return f
}

/// A hand fit profile of `fit` for `key`, dated `date`, as a published profile or a saved seed is: a synthetic one.
private func profile(of fit: HandFit, key: ProfileKey = key, date: String) throws -> Profile {
  try fit.profile(
    key: key, fingerprint: Fingerprint(reportedNotch: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2),
    date: date, contributor: "someone")
}

/// A synthetic outline of the 1512 × 982 pt display as macOS reports it, y up: top screen corners round, bottom ones
/// square (as `proLikeOutline` gives them), and a 185 × 32 pt notch at x 663.5 with round shoulders and lower corners.
/// Each round piece is one cubic quarter circle. Read once: the read takes seconds in a debug build.
private let squareBottomOutline = Result { try readSquareBottomOutline() }

private func readSquareBottomOutline() throws -> ScreenOutline {
  let k = 0.5523
  let (w, h, left, right, bottom) = (1512.0, 982.0, 663.5, 848.5, 950.0)
  let (top, shoulder, lower) = (12.0, 7.0, 11.0)
  func p(_ x: Double, _ y: Double) -> BezelPoint { BezelPoint(x: x, y: y) }
  func curve(_ c1: BezelPoint, _ c2: BezelPoint, _ end: BezelPoint) -> BezelPathElement {
    .curve(control1: c1, control2: c2, end: end)
  }
  let elements: [BezelPathElement] = [
    .move(p(0, 0)),
    .line(p(0, h - top)),
    curve(p(0, h - top + k * top), p(top - k * top, h), p(top, h)),
    .line(p(left - shoulder, h)),
    curve(p(left - shoulder + k * shoulder, h), p(left, h - shoulder + k * shoulder), p(left, h - shoulder)),
    .line(p(left, bottom + lower)),
    curve(p(left, bottom + lower - k * lower), p(left + lower - k * lower, bottom), p(left + lower, bottom)),
    .line(p(right - lower, bottom)),
    curve(p(right - lower + k * lower, bottom), p(right, bottom + lower - k * lower), p(right, bottom + lower)),
    .line(p(right, h - shoulder)),
    curve(p(right, h - shoulder + k * shoulder), p(right + shoulder - k * shoulder, h), p(right + shoulder, h)),
    .line(p(w - top, h)),
    curve(p(w - top + k * top, h), p(w, h - top + k * top), p(w, h - top)),
    .line(p(w, 0)),
    .close,
  ]
  return try ScreenOutline.read(elements: elements, frame: (w, h), panelScale: 2, osBuild: "26C62").get()
}

private func keyEvent(code: UInt16, characters: String) throws -> NSEvent {
  try #require(
    NSEvent.keyEvent(
      with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
      characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
}

/// Every URL Finder was asked to show.
@MainActor private final class Finder {
  var revealed: [URL] = []
}

/// The fit run as the app runs it, windows made and never shown, on a seeds folder of its own holding `seed`, if any:
/// `fits` is what reading each profile, by id, gives; `outline` what macOS reports.
@MainActor private final class Run {
  let folder: URL
  let controller: AppController
  let finder = Finder()
  var revealed: [URL] { finder.revealed }

  init(seed: Profile? = nil, published: [Profile] = [], fits: [String: HandFit], outline: ScreenOutline? = nil) throws {
    _ = NSApplication.shared
    folder = FileManager.default.temporaryDirectory.appendingPathComponent("notchfit-tests-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    if let seed { try saveSeed(seed, in: folder) }
    let finder = finder
    controller = AppController(
      seeds: folder, handle: { _ in "someone" }, showsWindows: false, reading: { (fits[$0.id], false) },
      published: published, readOutline: { _ in outline }, reveal: { finder.revealed.append($0) },
      notifications: NotificationCenter())
  }

  deinit { try? FileManager.default.removeItem(at: folder) }

  var fit: FitWindowController { get throws { try #require(controller.fit, "the fit is open") } }
  var session: FitSession { get throws { try fit.model.session } }
  var files: [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()) ?? [] }

  func press(code: UInt16, _ characters: String) throws {
    #expect(try fit.handle(try keyEvent(code: code, characters: characters)))
  }
}

/// Where a fit can start, each on a panel whose bottom screen corners are square, or, for the reported box, with no
/// outline from macOS.
enum ThreeStepsStart: String, CaseIterable, Sendable {
  /// The seed saved before, which states its screen corners; a published profile and an outline are there too.
  case savedFit
  /// The published profile for the display; the outline is there too, and gives the screen corners.
  case publishedProfile
  /// The outline macOS reports; only another panel's profile is published.
  case outline
  /// The box macOS reports, with the nearest panel's lower corners, shoulders and corner shape: no outline is read and
  /// only another panel's profile is published, so both screen corner pairs open typical.
  case reportedBox
}

@Suite(.serialized) struct ThreeStepsAppTests {
  private static let savedFit = fit(halfWidth: 184, depth: 64, corner: 20, shoulder: 8)
  private static let publishedFit = fit(halfWidth: 190, depth: 66, corner: 26, shoulder: 12)
  /// Another panel's fit, published for a panel nothing else is.
  private static let otherKey = ProfileKey(
    modelIdentifier: "Mac99,1", panelWidth: 2880, panelHeight: 1864, displayVendor: 1, displayProduct: 1)
  private static let otherFit = fit(otherKey, halfWidth: 180, depth: 62, corner: 30, shoulder: 14, exponent: 3)

  /// The run for `start`, the seed saved first when it starts from one.
  @MainActor private func run(from start: ThreeStepsStart) throws -> (run: Run, published: Profile) {
    let published = try profile(of: Self.publishedFit, date: "2026-11-01")
    let other = try profile(of: Self.otherFit, key: Self.otherKey, date: "2026-11-01")
    var fits = [published.id: Self.publishedFit, other.id: Self.otherFit]
    var seed: Profile?
    if start == .savedFit {
      // saved as a fit on this panel saves it: top corners confirmed round, bottom ones square
      var s = FitSession(
        reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: Self.savedFit, replacesSeed: false,
        screenOutline: proLikeOutline)
      #expect((0..<3).map { _ in s.press(.lock) } == [.none, .none, .save])
      let saved = try s.profile(key: key, fingerprint: fingerprint, date: "2026-12-01", contributor: "someone")
      fits[saved.id] = Self.savedFit
      seed = saved
    }
    let alone = start == .outline || start == .reportedBox
    let run = try Run(
      seed: seed, published: alone ? [other] : [published, other], fits: fits,
      outline: start == .reportedBox ? nil : try squareBottomOutline.get())
    return (run, published)
  }

  /// The second Return leaves the folder as it was, and the third writes the seed: a new file, or, over a saved fit,
  /// the replacement, which keeps the saved one as the previous file. Values another profile filled in and nobody
  /// reached are saved as filled in (`filledFitVersion`).
  @Test(arguments: ThreeStepsStart.allCases)
  @MainActor func threeReturnsWriteTheSeed(from start: ThreeStepsStart) throws {
    let (run, published) = try run(from: start)
    run.controller.start(display: display(), at: .box)
    let session = try run.session
    switch start {
    case .savedFit:
      #expect(session.startedFromSeed && session.fit == Self.savedFit)
    case .publishedProfile:
      #expect(session.publishedStart == published.id && session.fit == Self.publishedFit)
      #expect(!session.startedFromSeed && !session.startedFromOutline)
    case .outline:
      #expect(session.publishedStart == nil && session.startedFromOutline)
      #expect(session.fit.halfWidth == 185 && session.fit.depth == 64)
    case .reportedBox:
      #expect(session.publishedStart == nil && !session.startedFromOutline && !session.hasScreenOutline)
      #expect(session.fit.halfWidth == 185 && session.fit.cornerX == Self.otherFit.cornerX)
    }
    let written = start == .savedFit ? previousURL(of: seedURL(key, in: run.folder)) : seedURL(key, in: run.folder)
    let before = run.files
    try run.press(code: 36, "\r")
    try run.press(code: 36, "\r")
    #expect(try run.session.stage == .review)
    #expect(run.files == before, "the second Return writes nothing")
    #expect(!FileManager.default.fileExists(atPath: written.path))
    try run.press(code: 36, "\r")
    #expect(FileManager.default.fileExists(atPath: written.path), "the third Return writes the seed")
    #expect(run.controller.fit == nil, "the fit closes once saved")
    let version = existingSeed(key, in: run.folder)?.measurements.first { $0.method == .handFit }?.version
    let expected =
      switch start {
      case .savedFit: notchFitVersion
      case .publishedProfile, .reportedBox: filledFitVersion
      case .outline: outlineFitVersion
      }
    #expect(version == expected)
  }

  /// A seed saved filled in reopens with its lower corners, shoulders and corner shape still filled in, and saved
  /// again untouched keeps its mark; reached with A, they save as fitted (decision 253.47).
  @Test @MainActor func aSavedFilledInFitReopensFilledIn() throws {
    var first = FitSession(
      reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: Self.savedFit, replacesSeed: false,
      filledFrom: .nearestPanel("other"), screenOutline: proLikeOutline)
    #expect((0..<3).map { _ in first.press(.lock) } == [.none, .none, .save])
    let seed = try first.profile(key: key, fingerprint: fingerprint, date: "2026-12-01", contributor: "someone")
    for reach in [false, true] {
      let run = try Run(seed: seed, fits: [seed.id: Self.savedFit])
      run.controller.start(display: display(), at: .box)
      #expect(try run.session.filledFrom == .savedFit && run.session.filledParts == [.corners, .shoulders, .detail])
      if reach { for _ in 0..<3 { try run.press(code: 0, "a") } }
      for _ in 0..<3 { try run.press(code: 36, "\r") }
      let version = existingSeed(key, in: run.folder)?.measurements.first { $0.method == .handFit }?.version
      #expect(version == (reach ? notchFitVersion : filledFitVersion))
    }
  }

  /// With nothing saved, nothing published for the display and no outline, the box macOS reports starts the fit with
  /// the lower corners, shoulders and corner shape of the published profile of the panel nearest in width plus height,
  /// not the one nearest in width alone. With no outline both screen corner pairs open typical and nobody moves them, so
  /// the third Return leaves both out and writes the seed (253.46), its parts saved as filled in (253.47).
  @Test @MainActor func theBoxTakesCornersAndShouldersFromTheNearestPublishedPanel() throws {
    // nearer in width (24 px) but farther in width plus height (24 + 464 px)
    let wideKey = ProfileKey(
      modelIdentifier: "Mac98,1", panelWidth: 3000, panelHeight: 1500, displayVendor: 1, displayProduct: 2)
    let wideFit = fit(wideKey, halfWidth: 170, depth: 60, corner: 16, shoulder: 5, exponent: 2.5)
    let wide = try profile(of: wideFit, key: wideKey, date: "2026-11-01")
    // 144 + 100 px away
    let near = try profile(of: Self.otherFit, key: Self.otherKey, date: "2026-11-01")
    let run = try Run(published: [wide, near], fits: [wide.id: wideFit, near.id: Self.otherFit])
    run.controller.start(display: display(), at: .box)
    let f = try run.session.fit
    #expect(f.halfWidth == 185 && f.depth == 64, "the box macOS reports")
    #expect(f.cornerX == 30 && f.shoulder == 14 && f.exponent == 3, "the nearest panel's corners, shoulders and shape")
    #expect(try run.session.publishedStart == nil && !run.session.startedFromOutline)
    for _ in 0..<2 { try run.press(code: 36, "\r") }
    let details = try #require(try run.session.saveCard?.details)
    #expect(details.first == "Started from the box macOS reports.")
    #expect(details.contains { $0.hasPrefix("Filled in from \(near.id), the published profile of the nearest panel") })
    #expect(run.files.isEmpty)
    try run.press(code: 36, "\r")
    #expect(run.files == [seedFileName(key)])
    let saved = try #require(existingSeed(key, in: run.folder))
    #expect(saved.measurements.first { $0.method == .handFit }?.version == filledFitVersion)
    #expect(saved.panel == nil, "both typical pairs are left out")
  }

  /// With nothing published at all, the box starts with today's corners and shoulders.
  @Test @MainActor func withNothingPublishedTheBoxStartsAsItAlwaysHas() throws {
    let run = try Run(fits: [:])
    run.controller.start(display: display(), at: .box)
    let start = HandFit.start(
      panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
    #expect(try run.session.fit == start)
  }

  /// F on Save shows the saved seed in Finder when there is one, else the seeds folder, and writes nothing.
  @Test(arguments: [ThreeStepsStart.savedFit, .publishedProfile])
  @MainActor func fOnSaveShowsTheFileInFinderAndWritesNothing(from start: ThreeStepsStart) throws {
    let (run, _) = try run(from: start)
    run.controller.start(display: display(), at: .box)
    try run.press(code: 3, "f")
    #expect(run.revealed.isEmpty, "F acts on Save only")
    try run.press(code: 36, "\r")
    try run.press(code: 36, "\r")
    #expect(try run.session.stage == .review)
    let before = run.files
    try run.press(code: 3, "f")
    #expect(run.revealed == [start == .savedFit ? seedURL(key, in: run.folder) : run.folder])
    #expect(run.files == before, "nothing is written")
    #expect(run.controller.fit != nil, "the fit stays open")
  }
}
