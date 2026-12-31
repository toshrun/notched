import AppKit
import CoreGraphics
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import SwiftUI
import Testing

@testable import NotchFit

/// Mac17,2's built-in display at its default size: 3024 × 1964 px, 1512 × 982 pt, a 185 × 32 pt notch at x 665.
private func display(
  mode: (Int, Int) = (3024, 1964), points: (Double, Double) = (1512, 982), notch: Bool = true, builtIn: Bool = true
) -> DisplayFacts {
  let geometry = DisplayGeometry(
    panelWidth: 3024, panelHeight: 1964, framebufferWidth: mode.0, framebufferHeight: mode.1, pointWidth: points.0,
    pointHeight: points.1)
  return DisplayFacts(
    displayID: 1, isMain: true, isBuiltIn: builtIn, name: "Built-in Retina Display",
    key: ProfileKey(
      modelIdentifier: "Mac17,2", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41052),
    fingerprint: Fingerprint(
      reportedNotch: notch ? Rect(x: 665, y: 0, width: 185, height: 32) : nil, scale: geometry.scale),
    geometry: geometry)
}

private func session(replaces: Bool = false, unread: Bool = false) -> FitSession {
  let start = HandFit.start(
    panelWidth: 3024, panelHeight: 1964, reported: Rect(x: 665, y: 0, width: 185, height: 32), scale: 2)
  return FitSession(
    reported: Rect(x: 1330, y: 0, width: 370, height: 64), start: start, replacesSeed: replaces, seedUnread: unread)
}

@Suite struct DisplayVerdictTests {
  @Test func theDefaultSizeWithANotchIsReady() {
    let d = display()
    #expect(DisplayVerdict(displays: [d]) == .ready(d))
  }

  @Test func noBuiltInDisplayIsALidClosed() {
    #expect(DisplayVerdict(displays: []) == .noBuiltInDisplay)
    #expect(DisplayVerdict(displays: [display(builtIn: false)]) == .noBuiltInDisplay)
  }

  @Test func noReportedNotchIsRefused() {
    let d = display(notch: false)
    #expect(DisplayVerdict(displays: [d]) == .noNotch(d))
  }

  @Test func aScaledModeIsRefused() {
    let d = display(mode: (3600, 2338), points: (1800, 1169))
    #expect(DisplayVerdict(displays: [d]) == .scaled(d))
    // a mirrored built-in display at another size is a framebuffer that is not the panel's
    let mirrored = display(mode: (1920, 1080), points: (1920, 1080))
    #expect(DisplayVerdict(displays: [mirrored]) == .scaled(mirrored))
  }

  @Test func theBuiltInDisplayIsFittedWhateverElseIsMain() {
    let external = display(builtIn: false)
    let built = display()
    #expect(DisplayVerdict(displays: [external, built]) == .ready(built))
  }
}

@Suite struct LayoutTests {
  private let layout = FitLayout(geometry: display().geometry)

  @Test func theWindowIsCentredOnThePanelsCentreLine() {
    #expect(layout.widthPixels == 1080 && layout.originX == 972)
    #expect(Double(layout.originX) + Double(layout.widthPixels) / 2 == 1512)
    let frame = layout.frame
    #expect(frame.width == 540 && frame.height == 940 && frame.midX == 756)
    #expect(frame.maxY == 982, "its top edge is the display's")
  }

  @Test func windowPointsMapToPanelPixels() {
    // the window's top-left in AppKit points is (0, 940); a point 100 pt in and 30 pt down
    let p = layout.panelPoint(fromWindow: CGPoint(x: 100, y: 940 - 30))
    #expect(p == Point(x: 972 + 200, y: 60))
    #expect(layout.windowPoint(fromPanel: p) == CGPoint(x: 100, y: 30))
    // the centre line is the window's middle
    #expect(layout.panelPoint(fromWindow: CGPoint(x: 270, y: 940)).x == 1512)
  }

  @Test func theHUDStartsTenPointsUnderTheApron() {
    let start = session().fit
    // depth 64 px and the apron's 24 pt = 48 px: 56 pt, then 10 pt
    #expect(layout.hudTop(for: start) == 66)
  }

  @Test func theBandHoldsTheApronAndAFittedNotch() {
    #expect(layout.bandPixels == 200)
    let fit = HandFit(panelWidth: 3024, panelHeight: 1964, halfWidth: 185, depth: 64)
    #expect(Double(layout.bandPixels) >= fit.depth + layout.apronPixels)
    #expect(layout.apronPixels == 48)
  }
}

/// The views rendered offscreen at the screen's scale, so a broken layout shows in a test.
@Suite struct RenderTests {
  @MainActor
  func render<V: View>(_ view: V) throws -> CGImage {
    let renderer = ImageRenderer(content: view.padding(20))
    renderer.scale = 2
    return try #require(renderer.cgImage)
  }

  /// The pixel at (x, y) as RGBA.
  func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> [Int] {
    let w = image.width
    var data = [UInt8](repeating: 0, count: w * image.height * 4)
    let ctx = try #require(
      CGContext(
        data: &data, width: w, height: image.height, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: image.height))
    let i = (y * w + x) * 4
    return data[i..<i + 4].map(Int.init)
  }

  /// How many pixels are close to `colour`, for finding text and chips.
  func count(_ image: CGImage, near colour: [Int], tolerance: Int = 24) throws -> Int {
    let w = image.width
    var data = [UInt8](repeating: 0, count: w * image.height * 4)
    let ctx = try #require(
      CGContext(
        data: &data, width: w, height: image.height, bitsPerComponent: 8, bytesPerRow: w * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    ctx.draw(image, in: CGRect(x: 0, y: 0, width: w, height: image.height))
    var n = 0
    for i in stride(from: 0, to: data.count, by: 4) {
      if (0..<3).allSatisfy({ abs(Int(data[i + $0]) - colour[$0]) <= tolerance }) && data[i + 3] > 200 { n += 1 }
    }
    return n
  }

  /// The library's violet, as the pictures hold it.
  static let accent = [0xb5, 0xa6, 0xf2]
  /// The fit line's yellow, `NotchedColour.fitLine`, as the pictures hold it.
  static let fitLine = [0xff, 0xe5, 0x00]
  /// The library's HUD text, as the pictures hold it.
  static let paper = [0xf7, 0xf5, 0xff]
  /// How close a pixel is to the accent to count as it. Secondary text (#c9c3e3) fading into black comes within 24 of
  /// the accent, and 8 keeps it out, so a count of accent pixels counts fills and accent text only.
  static let accentTolerance = 8

  /// How many pixels of `image` in `columns` are the accent.
  func accent(in image: CGImage, columns: Range<Int>) throws -> Int {
    let part = try #require(
      image.cropping(to: CGRect(x: columns.lowerBound, y: 0, width: columns.count, height: image.height)))
    return try count(part, near: Self.accent, tolerance: Self.accentTolerance)
  }

  /// How many pixels of `image` in `columns` are the fit line's yellow.
  func fitLine(in image: CGImage, columns: Range<Int>) throws -> Int {
    let part = try #require(
      image.cropping(to: CGRect(x: columns.lowerBound, y: 0, width: columns.count, height: image.height)))
    return try count(part, near: Self.fitLine, tolerance: Self.accentTolerance)
  }

  /// Steps a session to `stage` with a few edits, as a person would: A through the parts of the Notch step, a nudge
  /// on the lower corners and the shoulders, then Return, a nudge on each screen corner pair so Return confirms it.
  func staged(_ stage: Stage, unread: Bool = false) -> FitSession {
    var s = session(replaces: true, unread: unread)
    _ = s.press(.left)
    for _ in 0..<2 where s.stage != stage {
      _ = s.press(.adjust)
      _ = s.press(.right, shift: true)
    }
    if stage == .detail { _ = s.press(.adjust) }
    if s.stage == stage { return s }
    _ = s.press(.lock)
    for _ in 0..<4 where s.stage != stage {
      if s.stage == .screenCorners { _ = s.press(.right) }
      _ = s.press(.lock)
    }
    return s
  }

  /// The Box stage with an unread seed has the longest detail line, so it is checked too.
  @Test(arguments: [(Stage.box, false), (.corners, false), (.shoulders, false), (.detail, false), (.box, true)])
  @MainActor func theHUDFitsItsCardAndTheWindow(_ stage: Stage, unread: Bool) throws {
    let s = staged(stage, unread: unread)
    #expect(s.hud.detail.contains("could not be rebuilt") == unread, "\(s.hud.detail)")
    let image = try render(HUDCard(hud: s.hud))
    // 380 pt wide at 2×, plus the 20 pt of padding each side
    #expect(image.width == Int((HUDCard.width + 40) * 2))
    let height = Double(image.height) / 2 - 40
    // 420 pt of rows plus the buttons row (38 pt): 420 leaves the tallest card 6 pt, and another macOS may wrap a line
    #expect(height > 150 && height < 470, "\(stage) card is \(height) pt tall")
    let layout = FitLayout(geometry: display().geometry)
    #expect(layout.hudTop(for: s.fit) + height <= FitLayout.height)
    // the dark card fills its middle, and the padding around it is clear
    let mid = try pixel(image, 56, image.height / 2)
    #expect(mid[3] > 200 && mid[0] < 80, "card fill \(mid)")
    #expect(try pixel(image, 4, 4)[3] == 0)
    // the value is drawn in the fit line's yellow, in the card's right half and nowhere in its left, with no accent
    let left = 0..<(image.width / 2)
    let right = (image.width / 2)..<image.width
    var noValue = s.hud
    // a space keeps the line's height, so nothing else moves
    noValue.value = " "
    let valueless = try render(HUDCard(hud: noValue))
    #expect(try fitLine(in: image, columns: right) - fitLine(in: valueless, columns: right) > 100, "the value")
    #expect(try fitLine(in: image, columns: left) == fitLine(in: valueless, columns: left))
    #expect(try accent(in: image, columns: right) == accent(in: valueless, columns: right), "no accent in the value")
    // the selected chip is filled with the accent, in the card's left half and nowhere in its right
    var noSelection = s.hud
    for i in noSelection.chips.indices { noSelection.chips[i].selected = false }
    let unselected = try render(HUDCard(hud: noSelection))
    #expect(try accent(in: image, columns: left) - accent(in: unselected, columns: left) > 100, "the selected chip")
    #expect(try accent(in: image, columns: right) == accent(in: unselected, columns: right))
    try snapshot(image, "notchfit-hud-\(stage)\(unread ? "-unread" : "").png")
  }

  @Test @MainActor func theQuitCardFitsAndDrawsItsThreeButtons() throws {
    let image = try render(QuitCard())
    #expect(image.width == Int((QuitCard.width + 40) * 2))
    // the question, the note and the buttons, a row each: 112 pt, and about 25 pt less without the question or the note
    let height = Double(image.height) / 2 - 40
    #expect(height > 100, "the card is \(height) pt tall: its question or its note is not drawn")
    #expect(height < 160, "the card is \(height) pt tall")
    // the primary button, Keep fitting, is drawn in violet
    #expect(try count(image, near: Self.accent, tolerance: Self.accentTolerance) > 500)
    try snapshot(image, "notchfit-quit-card.png")
  }

  /// Every step name is drawn in full: the strip's natural width, with every title at its own width, fits the HUD. A
  /// notch fit's strip is its three steps; a hole fit's its three stages.
  @Test(arguments: [FitKind.notch, .hole])
  @MainActor func everyStageTabFitsTheHUDWidth(_ kind: FitKind) {
    let titles = kind == .notch ? FitStep.allCases.map(\.title) : Stage.sequence(for: .hole).map(\.title)
    for (at, current) in titles.enumerated() {
      let steps = titles.enumerated().map {
        StageStep(number: $0 + 1, title: $1, state: $0 < at ? .done : ($0 == at ? .current : .upcoming))
      }
      let host = NSHostingView(rootView: StageStrip(stages: steps).fixedSize())
      #expect(host.fittingSize.width <= HUDCard.width - 32, "\(kind) at \(current): \(host.fittingSize.width) pt")
    }
  }

  @Test @MainActor func theReviewCardFitsTheWindow() throws {
    let s = staged(.review)
    let context = ReviewContext(
      display: "Built-in Retina Display · Mac17,2 · 1512 × 982 pt (default size)",
      seedPath: "~/Library/Application Support/Notched/seeds/Mac17,2-3024x1964.json",
      previousName: "Mac17,2-3024x1964.previous.json")
    let image = try render(ReviewCard(session: s, context: context))
    #expect(image.width == Int((ReviewCard.width + 40) * 2))
    let height = Double(image.height) / 2 - 40
    let layout = FitLayout(geometry: display().geometry)
    #expect(height > 300, "\(height) pt: rows and preview are drawn")
    #expect(layout.hudTop(for: s.fit) + height <= FitLayout.height, "the card is \(height) pt tall")
    #expect(ReviewCard.width <= FitLayout.width)
    try snapshot(image, "notchfit-review.png")
  }

  @Test @MainActor func theOutlinePreviewDrawsTheDotsAtOnePointEightTimes() throws {
    var s = session()
    _ = s.press(.left)
    let image = try render(OutlinePreview(fit: s.fit))
    #expect(abs(image.width - Int((2 * 184 * 0.9 + 12 + 40) * 2)) <= 1)
    #expect(try count(image, near: [0xff, 0xe5, 0x00], tolerance: 4) > 200)
    #expect(try count(image, near: [0x55, 0x55, 0x5c], tolerance: 4) > 5000)
  }

  @Test(arguments: [EdgeCase.noNotch, .noBuiltInDisplay, .scaled])
  @MainActor func theEdgeCaseCardsFit(_ edge: EdgeCase) throws {
    let image = try render(EdgeCaseCard(edge: edge))
    #expect(image.width == Int((EdgeCaseCard.width + 40) * 2))
    #expect(Double(image.height) / 2 < 400)
    #expect(try count(image, near: Self.accent, tolerance: Self.accentTolerance) > 50, "a primary button is drawn")
    try snapshot(image, "notchfit-card-\(edge.tag.replacingOccurrences(of: " ", with: "-")).png")
  }

  @Test @MainActor func theToastIsTheSavedCard() throws {
    let toast = SavedToast(model: "Mac17,2", width: 368, depth: 64)
    #expect(toast.detail == "Mac17,2 · hand fit · 368 × 64 px")
    let image = try render(ToastCard(toast: toast))
    #expect(image.width == Int((ToastCard.width + 40) * 2))
    try snapshot(image, "notchfit-toast.png")
  }

  @Test @MainActor func thePictureHasOneImagePixelPerPanelPixel() throws {
    let layout = FitLayout(geometry: display().geometry)
    var s = session()
    _ = s.press(.left)
    let band = layout.bandRect
    let rgba = s.fit.raster(window: band, apronDistance: layout.apronPixels)
    let image = try #require(makeImage(rgba: rgba, width: band.width, height: band.height))
    #expect(image.width == 1080 && image.height == 200)
    // the dot beside the side's top: panel column 1327, row 10
    let dot = try pixel(image, 1327 - band.x, 10)
    #expect(dot == [0xff, 0xe5, 0x00, 255])
    #expect(try pixel(image, 1512 - band.x, 30) == [0x55, 0x55, 0x5c, 255])
    #expect(try pixel(image, 1327 - band.x, 11) == [0xff, 0xe5, 0x00, 255], "every pixel along the side")
  }
}

/// Where an edge card's window puts the card on the display: the window made and placed by the app's own code, never
/// shown, and the card found in what it draws.
@Suite struct EdgeCardWindowTests {
  /// Mac17,2's built-in display at its default size, and its frame below a 38 pt menu bar.
  private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
  private let visible = CGRect(x: 0, y: 0, width: 1512, height: 982 - 38)

  /// The card hangs centred on the display, its drawn top 12 pt under the menu bar, as frames 05 and 06 hang it: the
  /// card's top at y 36 under a menu bar 24 pt high, centred on the frame.
  @Test(arguments: [EdgeCase.noNotch, .noBuiltInDisplay, .scaled])
  @MainActor func theCardHangsTwelvePointsUnderTheMenuBar(_ edge: EdgeCase) throws {
    let window = CardWindow.edge(EdgeCaseCard(edge: edge), screen: screen, visible: visible)
    let view = try #require(window.contentView)
    let rep = try draw(view)
    let scale = Double(rep.pixelsHigh) / Double(view.bounds.height)
    // whether the pixel at (x, y) from the top left is opaque: the card's black, its ring or its content
    func opaque(_ x: Int, _ y: Int) -> Bool { (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.99 }
    let top = try #require((0..<rep.pixelsHigh).first { opaque(rep.pixelsWide / 2, $0) }, "the card is drawn")
    let left = try #require((0..<rep.pixelsWide).first { opaque($0, rep.pixelsHigh / 2) })
    let right = try #require((0..<rep.pixelsWide).last { opaque($0, rep.pixelsHigh / 2) })
    let gap = visible.maxY - (window.frame.maxY - Double(top) / scale)
    #expect(abs(gap - 12) <= 0.5, "the card's top is \(gap) pt under the menu bar, not 12")
    let middle = window.frame.minX + Double(left + right + 1) / 2 / scale
    #expect(abs(middle - screen.midX) <= 0.5, "the card is centred at \(middle) pt, not the display's \(screen.midX)")
  }
}
