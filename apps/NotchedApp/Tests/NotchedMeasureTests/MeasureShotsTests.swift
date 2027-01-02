import AppKit
import ImageIO
import NotchFitCore
import NotchedCore
import NotchedMac
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import NotchedMeasure

/// The folder `NOTCHED_PR_SHOTS` names, where the pull request's pictures are written. Nothing is written when it is
/// not set.
private let prShots: URL? = ProcessInfo.processInfo.environment["NOTCHED_PR_SHOTS"].map {
  URL(fileURLWithPath: $0, isDirectory: true)
}

/// The approved drawings, docs/design/screens.
private let drawings = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  .appendingPathComponent("docs/design/screens", isDirectory: true)

/// A made-up MacBook Pro 14-inch (Mac17,2) at its panel's own size, so no picture shows this Mac's display.
enum MadeUpMac {
  static let key = ProfileKey(
    modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)
  static let handle = "mac17-2-k4f7"
  static let space = LinearDisplaySpace(screen: CGColorSpace(name: CGColorSpace.displayP3)!, name: "Color LCD")!

  /// Its facts at the size `framebuffer`, the panel's own unless given.
  static func facts(framebuffer: (Int, Int) = (3024, 1964)) -> DisplayFacts {
    DisplayFacts(
      displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in", key: key,
      fingerprint: Fingerprint(reportedNotch: Rect(x: 663.5, y: 0, width: 185, height: 32), scale: 2),
      geometry: DisplayGeometry(
        panelWidth: 3024, panelHeight: 1964, framebufferWidth: framebuffer.0, framebufferHeight: framebuffer.1,
        pointWidth: 1512, pointHeight: 982, globalOrigin: Point(x: 0, y: 0)))
  }

  /// A hand fit saved for it.
  static func handFit() throws -> Profile {
    let contour = ReportFixture.evenStart.map { ContourVertex(x: $0.x, y: $0.y, sigma: nil) }
    return try Profile(
      id: "hand-fit", key: key, fingerprint: Fingerprint(reportedNotch: nil, scale: 2), contour: contour,
      status: .seed, scope: .device,
      measurements: [Measurement(method: .handFit, version: "0.1.0", date: "2026-12-31", contributor: handle)]
    ).sealed()
  }
}

/// The Measure window as the app draws it for each drawing of Measure, beside the drawing, for the pull request.
@Suite(
  .enabled(if: prShots != nil && hasAScreen, "set NOTCHED_PR_SHOTS to write Measure beside its drawings"), .serialized)
@MainActor
struct MeasureShotsTests {
  /// A model of the made-up Mac at `framebuffer`, its handle the made-up one, with a hand fit saved unless `fitted` is
  /// false, its check landed unless `checking`.
  private func model(
    _ defaults: UserDefaults, framebuffer: (Int, Int) = (3024, 1964), fitted: Bool = true, checking: Bool = false
  ) async throws -> AppModel {
    if fitted { try Storage.saveSeed(try MadeUpMac.handFit()) }
    defaults.set(MadeUpMac.handle, forKey: "handle")
    let reading = BuiltInReading(
      facts: MadeUpMac.facts(framebuffer: framebuffer), screen: NSScreen.screens.first, space: MadeUpMac.space)
    // the caller's storage root
    let model = AppModel(
      defaults: defaults, readDisplay: { reading }, notifications: NotificationCenter(),
      checkMinimum: checking ? .seconds(3600) : .zero)
    if !checking { await model.checkTask?.value }
    await model.offerTask?.value
    return model
  }

  /// `view` in the window's look, 640pt wide and as high as it asks, drawn at 2x.
  private func still(_ view: some View) throws -> CGImage {
    let framed = view.frame(width: MeasureWindowTab.measure.width).fixedSize(horizontal: false, vertical: true)
    let size = NSHostingView(rootView: framed).fittingSize
    return try #require(try render(framed, size: CGSize(width: size.width, height: size.height.rounded(.up))).cgImage)
  }

  private func window(_ tab: MeasureTab) -> some View { inWindow(tab) }

  @Test func eachMeasureCardBesideItsDrawing() async throws {
    let folder = try #require(prShots)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try await withRootAndDefaults { defaults in
      let ready = try await model(defaults)
      // the tab as the window holds it: the tab bar is a system control that draws nothing offscreen
      try write(try still(window(MeasureTab(model: ready))), "measure-after.png", in: folder)
      try beside("measure", try still(window(MeasureTab(model: ready))), in: folder)
      try beside("measure-details", try still(window(MeasureTab(model: ready, details: .rows))), in: folder)
      try beside("measure-display-profile", try still(window(MeasureTab(model: ready, details: .facts))), in: folder)
      try beside("measure-more", try still(window(MeasureTab(model: ready, more: true))), in: folder)

      ready.activity = .betweenBlocks(next: 2)
      try beside("measure-probe-between-blocks", try still(window(MeasureTab(model: ready))), in: folder)
      ready.displayBack = true
      try beside("measure-display-back", try still(window(MeasureTab(model: ready))), in: folder)
      ready.displayBack = false
      ready.displayChange = .mode(from: "3024×1964 px", to: "3456×2234 px")
      try beside("measure-between-blocks", try still(window(MeasureTab(model: ready))), in: folder)
      ready.displayChange = nil
      ready.activity = .idle
      ready.close()
    }
    try await withRootAndDefaults { defaults in
      let unfitted = try await model(defaults, fitted: false)
      try beside("measure-measure", try still(window(MeasureTab(model: unfitted))), in: folder)
      unfitted.close()
    }
    try await withRootAndDefaults { defaults in
      let wrong = try await model(defaults, framebuffer: (3456, 2234))
      try beside("measure-display-changed", try still(window(MeasureTab(model: wrong))), in: folder)
      let checking = try await model(defaults, checking: true)
      // the two rows display-row-states draws: Checking, still as under Reduce Motion, then Wrong size
      let rows = VStack(spacing: 0) {
        window(MeasureTab(model: checking, details: .rows, reduceMotion: true))
        window(MeasureTab(model: wrong, details: .rows))
      }
      try beside("display-row-states", try still(rows), in: folder)
      wrong.close()
      checking.close()
    }
  }

  /// Runs `body` with defaults of its own, inside a storage root of its own.
  private func withRootAndDefaults(_ body: @MainActor (UserDefaults) async throws -> Void) async throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent("measure-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: dir) }
    try await Storage.$rootOverride.withValue(dir) { @MainActor in
      let suite = "NotchedMeasureTests.shots.\(UUID().uuidString)"
      let defaults = try #require(UserDefaults(suiteName: suite))
      defer { defaults.removePersistentDomain(forName: suite) }
      try await body(defaults)
    }
  }

  /// The drawing named `name` at the left and `still` at the right, one height, 32px apart and from the edges, on
  /// black, written as `<name>-beside-drawing.png`.
  private func beside(_ name: String, _ still: CGImage, in folder: URL) throws {
    let gap = 32
    let source = try #require(CGImageSourceCreateWithURL(drawings.appendingPathComponent("\(name).png") as CFURL, nil))
    let drawing = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    let height = max(drawing.height, still.height)
    let width = gap + drawing.width + gap + still.width + gap
    let context = try #require(
      CGContext(
        data: nil, width: width, height: height + 2 * gap, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.setFillColor(CGColor(gray: 0, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: width, height: height + 2 * gap))
    // both at their own size, 2x, their tops level
    context.draw(
      drawing, in: CGRect(x: gap, y: gap + height - drawing.height, width: drawing.width, height: drawing.height))
    context.draw(
      still,
      in: CGRect(x: gap + drawing.width + gap, y: gap + height - still.height, width: still.width, height: still.height)
    )
    try write(try #require(context.makeImage()), "\(name)-beside-drawing.png", in: folder)
  }

  private func write(_ image: CGImage, _ name: String, in folder: URL) throws {
    let url = folder.appendingPathComponent(name)
    let destination = try #require(
      CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(destination, image, nil)
    #expect(CGImageDestinationFinalize(destination), "\(name) is written")
  }
}
