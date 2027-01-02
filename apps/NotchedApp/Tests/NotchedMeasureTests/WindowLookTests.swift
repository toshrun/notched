// The Measure window's look (146.2, 146.3, 146.14): a neutral window, a neutral selection, text that reads on each,
// the accent only in the one violet button, nothing tinted, and stronger text under Increase Contrast.
import AppKit
import NotchedCore
import Rigging
import SwiftUI
import Testing

@testable import NotchFit
@testable import NotchedMeasure

/// A colour as sRGB components from 0 to 1, with its alpha.
private struct RGBA {
  var r, g, b, a: Double

  init(_ colour: Color) {
    let ns = NSColor(colour).usingColorSpace(.sRGB)!
    (r, g, b, a) = (ns.redComponent, ns.greenComponent, ns.blueComponent, ns.alphaComponent)
  }

  init(r: Double, g: Double, b: Double, a: Double = 1) { (self.r, self.g, self.b, self.a) = (r, g, b, a) }

  /// This colour laid over `below`, as the window draws it.
  func over(_ below: RGBA) -> RGBA {
    RGBA(r: r * a + below.r * (1 - a), g: g * a + below.g * (1 - a), b: b * a + below.b * (1 - a))
  }

  /// The WCAG relative luminance.
  var luminance: Double {
    func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
  }

  /// The WCAG contrast ratio of this colour on `other`.
  func contrast(on other: RGBA) -> Double {
    let (a, b) = (luminance, other.luminance)
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
  }

  var bytes: [Int] { [r, g, b].map { Int(($0 * 255).rounded()) } }
}

/// Collects what a view reports of its parts, read after it is drawn.
@MainActor private final class Parts {
  var frames: [WindowPart: CGRect] = [:]
}

@MainActor
@Suite(.serialized) struct WindowLookTests {
  /// The pixels of `image` as sRGB bytes, row by row from the top left, four to a pixel.
  private func pixels(_ image: CGImage) throws -> [UInt8] {
    var data = [UInt8](repeating: 0, count: image.width * image.height * 4)
    let context = try #require(
      CGContext(
        data: &data, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    return data
  }

  /// The bytes of the pixel at (x, y) points from the top left of a 2x image.
  private func pixel(_ data: [UInt8], width: Int, _ x: Double, _ y: Double) -> [Int] {
    let i = (Int(y * 2) * width + Int(x * 2)) * 4
    return (0..<3).map { Int(data[i + $0]) }
  }

  private func near(_ a: [Int], _ b: [Int], within tolerance: Int) -> Bool {
    zip(a, b).allSatisfy { abs($0 - $1) <= tolerance }
  }

  /// The window's content on `tab`, drawn at its own size, and the frames of its parts.
  private func drawn(_ model: AppModel, tab: MeasureWindowTab) throws -> (image: CGImage, parts: [WindowPart: CGRect]) {
    model.windowTab = tab
    let parts = Parts()
    let view = ContentView(model: model).onPreferenceChange(WindowParts.self) { frames in
      MainActor.assumeIsolated { parts.frames = frames }
    }
    let height = NSHostingView(rootView: ContentView(model: model)).fittingSize.height.rounded(.up)
    let image = try #require(try render(view, size: CGSize(width: tab.width, height: height)).cgImage)
    return (image, parts.frames)
  }

  /// Text on the window, on the row fill, and on the selection over the row fill, primary and secondary, in the
  /// colours the window draws them, is at least 4.5:1.
  @Test func textOnTheWindowRowsAndSelectionIsFourAndAHalfToOne() {
    let window = RGBA(Look.window)
    let rows = RGBA(Look.rowFill).over(window)
    let selection = RGBA(Look.selection).over(rows)
    let texts: [(String, Color)] = [
      ("primary", Palette.paper), ("secondary", Ink().secondary), ("the look's text", Look.text),
      ("the look's secondary", Look.secondary),
    ]
    for (ground, fill) in [("window", window), ("row fill", rows), ("selection", selection)] {
      for (name, colour) in texts {
        let ratio = RGBA(colour).over(fill).contrast(on: fill)
        #expect(ratio >= 4.5, "\(name) text on the \(ground) is \(ratio):1")
      }
    }
    // the library's selected fill would not do: the reason the selection is the button fill (146.3)
    let librarys = RGBA(Palette.selected).over(rows)
    #expect(RGBA(Ink().secondary).contrast(on: librarys) < 4.5)
  }

  /// On each tab, the window's corners are the neutral window colour, the tab showing and the selected session are
  /// neutral, every accent pixel lies inside one button, and the look tints nothing violet. The Report is drawn before
  /// its session is reduced, with Reduce its violet button, and with a report, whose value rows' dots take their
  /// part's colour.
  @Test func eachTabIsNeutralWithTheAccentOnlyInItsOneButton() async throws {
    let window = RGBA(NotchedColour.window).bytes
    let accent = RGBA(Look.accent).bytes
    #expect(accent == RGBA(Palette.accent).bytes, "one violet")
    // reduced off the main actor: the first read of `quick` takes a while in a debug build
    let report = try await Task.detached { try ReportFixture.quick.get() }.value
    try withTemporaryStorageRoot {
      let model = AppModel(notifications: NotificationCenter())
      ReportFixture.show(nil, in: model)
      model.inspected = try syntheticProfile()
      let passes: [(MeasureWindowTab, Bool)] = MeasureWindowTab.allCases.map { ($0, false) } + [(.report, true)]
      for (tab, reduced) in passes {
        if reduced { ReportFixture.show(report, in: model) }
        let (image, parts) = try drawn(model, tab: tab)
        let data = try pixels(image)
        let (w, h) = (Double(image.width) / 2, Double(image.height) / 2)
        #expect(w == tab.width, "\(tab) is drawn \(w) pt wide")
        for (x, y) in [(1.0, 1.0), (w - 2, 1), (1, h - 2), (w - 2, h - 2)] {
          let found = pixel(data, width: image.width, x, y)
          #expect(near(found, window, within: 1), "\(tab): the corner at \(x), \(y) is \(found), not \(window)")
        }
        let selected: CGRect = try #require(parts[.selectedTab], "\(tab): the tab showing reports its place")
        let fill = pixel(data, width: image.width, Double(selected.minX) + 6, Double(selected.midY))
        #expect(fill.max()! - fill.min()! <= 8, "\(tab): the tab showing is \(fill), not neutral")
        #expect(fill != window, "\(tab): the tab showing has a fill")
        if tab == .report {
          let row = try #require(parts[.selectedRow], "the selected session reports its place")
          let rowFill = pixel(data, width: image.width, Double(row.minX) + 4, Double(row.maxY) - 4)
          #expect(rowFill.max()! - rowFill.min()! <= 8, "the selected session is \(rowFill), not neutral")
          #expect(near(rowFill, fill, within: 2), "the selected session is the selected tab's fill: \(rowFill)")
          if reduced { #expect(parts.keys.contains(.dot("Centre")), "the report's rows are drawn") }
        }

        // TODO(#146 commit 6): today's Inspector draws its outline in the stage's outline violet, the accent's value;
        // its card draws the outline by part, and this check then covers it too
        guard tab != .inspector else { continue }
        // every accent pixel lies in the one violet button; a value row's dot is its part's colour, beside its word
        let button = parts[.primaryButton]?.insetBy(dx: -1, dy: -1)
        let dots = parts.compactMap { part, frame -> CGRect? in
          if case .dot = part { return frame.insetBy(dx: -1, dy: -1) }
          return nil
        }
        var outside: [CGPoint] = []
        for i in stride(from: 0, to: data.count, by: 4)
        where (0..<3).allSatisfy({ abs(Int(data[i + $0]) - accent[$0]) <= 6 }) {
          let at = CGPoint(x: Double((i / 4) % image.width) / 2, y: Double((i / 4) / image.width) / 2)
          if button?.contains(at) != true && !dots.contains(where: { $0.contains(at) }) { outside.append(at) }
        }
        #expect(
          outside.isEmpty,
          "\(tab): \(outside.count) accent pixels outside the one button, from \(outside.first ?? .zero)")
      }
    }
    // the look tints nothing: a fill in the tint is not the accent
    let probe = try #require(
      try render(Rectangle().fill(.tint).measureLook(), size: CGSize(width: 20, height: 20)).cgImage)
    let tint = pixel(try pixels(probe), width: probe.width, 10, 10)
    #expect(!near(tint, accent, within: 24), "the look tints controls violet: \(tint)")
  }

  /// Under Increase Contrast the tab bar's secondary text takes the primary text colour: the window's look lifts the
  /// ink.
  @Test func underIncreaseContrastSecondaryTextIsPrimary() throws {
    /// The brightest pixel of the tabs not showing, right of the one showing, as bytes.
    func brightest(_ contrast: ColorSchemeContrast?) throws -> [Int] {
      let parts = Parts()
      let bar = MeasureTabBar(tab: .constant(.measure)).padding(NotchCard.padding).coordinateSpace(name: windowSpace)
        .measureLook().environment(\.contrastSetting, contrast)
        .onPreferenceChange(WindowParts.self) { frames in MainActor.assumeIsolated { parts.frames = frames } }
      let image = try #require(try render(bar, size: CGSize(width: 300, height: 72)).cgImage)
      let data = try pixels(image)
      let selected = try #require(parts.frames[.selectedTab])
      var best = [0, 0, 0]
      for y in stride(from: selected.minY, to: selected.maxY, by: 0.5) {
        for x in stride(from: selected.maxX + 4, to: 280, by: 0.5) {
          let p = pixel(data, width: image.width, x, y)
          if p.reduce(0, +) > best.reduce(0, +) { best = p }
        }
      }
      return best
    }
    let normal = try brightest(nil)
    let increased = try brightest(.increased)
    let paper = RGBA(Palette.paper).bytes
    let secondary = RGBA(Palette.secondary).bytes
    #expect(near(normal, secondary, within: 12), "the tabs not showing are secondary text: \(normal)")
    #expect(near(increased, paper, within: 12), "under Increase Contrast they are primary text: \(increased)")
  }
}
