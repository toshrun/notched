import AppKit
import ImageIO
import NotchedCore
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import NotchedMeasure

/// The folder `NOTCHMEASURE_SNAPSHOTS` names, where the tabs are saved to look at. The test does nothing otherwise.
private let snapshotFolder: URL? = ProcessInfo.processInfo.environment["NOTCHMEASURE_SNAPSHOTS"].map {
  URL(fileURLWithPath: $0, isDirectory: true)
}

/// `view` drawn by AppKit at 2x into a bitmap, in a window that is never shown.
@MainActor private func render<V: View>(_ view: V, size: CGSize) throws -> NSBitmapImageRep {
  _ = NSApplication.shared
  let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
  host.frame = CGRect(origin: .zero, size: size)
  let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
  window.contentView = host
  host.layoutSubtreeIfNeeded()
  let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
  host.cacheDisplay(in: host.bounds, to: rep)
  return rep
}

/// The synthetic seed, for the inspector with a profile open.
private func syntheticProfile(_ path: String = "vectors/profile-synthetic-seed.json") throws -> Profile {
  let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()
  let bytes = try Data(contentsOf: root.appendingPathComponent(path))
  return try #require(try validateProfile(bytes: [UInt8](bytes)).profile)
}

/// The three tabs with the look, the inspector with `profile` open.
@MainActor private func tabs(_ model: AppModel, inspecting profile: Profile) -> [(String, AnyView)] {
  model.inspected = profile
  return [
    ("measure", AnyView(MeasureTab(model: model).measureLook())),
    ("report", AnyView(ReportTab(model: model).measureLook())),
    ("inspector", AnyView(InspectorTab(model: model).measureLook())),
  ]
}

/// The look as pixels and as windows: docs/design/rules.md R1.
@Suite(.serialized) struct LookRenderTests {
  private static let tabSize = CGSize(width: 760, height: 620)

  /// A colour's sRGB bytes.
  private func bytes(_ colour: NSColor) throws -> [Int] {
    let c = try #require(colour.usingColorSpace(.sRGB))
    return [c.redComponent, c.greenComponent, c.blueComponent].map { Int(($0 * 255).rounded()) }
  }

  /// The pixel of `image` at (x, y) from the top left, as sRGB bytes.
  private func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> [Int] {
    var data = [UInt8](repeating: 0, count: 4)
    let context = try #require(
      CGContext(
        data: &data, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
    // the context's origin is its bottom left: place the image so that (x, y) falls on its one pixel
    context.draw(
      image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
    return data.prefix(3).map(Int.init)
  }

  /// Every tab's background is the library's window colour, which is not full black: read at the corners, clear of
  /// the tab's content.
  @Test @MainActor func aTabsBackgroundIsTheLibrarysWindowColourAndNotFullBlack() throws {
    let window = try bytes(NSColor(Look.window))
    #expect(window != [0, 0, 0], "the library's window colour is not full black")
    try withTemporaryStorageRoot {
      for (name, view) in tabs(AppModel(), inspecting: try syntheticProfile()) {
        let image = try #require(try render(view, size: Self.tabSize).cgImage)
        for (x, y) in [(image.width - 3, 2), (2, image.height - 3), (image.width - 3, image.height - 3)] {
          let pixel = try self.pixel(image, x, y)
          #expect(pixel != [0, 0, 0], "the \(name) tab is full black at \(x), \(y)")
          #expect(
            zip(pixel, window).allSatisfy { abs($0 - $1) <= 1 },
            "the \(name) tab is \(pixel) at \(x), \(y), not the window colour \(window)")
        }
      }
    }
  }

  /// Whether `window` draws its title bar, sheets and menus dark.
  @MainActor private func isDark(_ window: NSWindow) -> Bool {
    window.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
  }

  /// `body` on a Mac in light mode, whatever this Mac's appearance.
  @MainActor private func onALightSystem(_ body: () throws -> Void) rethrows {
    let app = NSApplication.shared
    let before = app.appearance
    defer { app.appearance = before }
    app.appearance = NSAppearance(named: .aqua)
    try body()
  }

  /// The window that holds the look is dark, not only its content: title bar, sheets and menus.
  @Test @MainActor func theWindowHoldingTheLookIsDarkOnALightSystem() throws {
    try onALightSystem {
      let plain = NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered,
        defer: false)
      plain.isReleasedWhenClosed = false
      #expect(!isDark(plain), "a window without the look is light here, so the next check means something")

      let window = NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered,
        defer: false)
      window.isReleasedWhenClosed = false
      let host = NSHostingView(rootView: Text("Notched Measure").measureLook())
      window.contentView = host
      host.layoutSubtreeIfNeeded()
      // the hosting view passes the content's preference to its window on the next turn of the run loop
      RunLoop.main.run(until: Date().addingTimeInterval(0.05))
      #expect(isDark(window), "the window's own appearance follows the look")
    }
  }

  /// The alerts, the file panels and the stage are windows of their own, made by hand, and follow the app: it is
  /// dark from launch.
  @Test @MainActor func everyWindowTheAppOpensIsDarkOnALightSystem() throws {
    try onALightSystem {
      let alert = NSAlert()
      #expect(!isDark(alert.window), "an alert is light here, so the next checks mean something")
      AppDelegate().applicationWillFinishLaunching(Notification(name: NSApplication.willFinishLaunchingNotification))
      #expect(isDark(NSAlert().window), "an alert")
      #expect(isDark(NSOpenPanel()), "a file panel")
      let stage = NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 200, height: 100), styleMask: .borderless, backing: .buffered,
        defer: false)
      stage.isReleasedWhenClosed = false
      #expect(isDark(stage), "a window made by hand, as the stage is")
    }
  }

  /// A notch's outline in the inspector is open: it ends on the screen's edge at both sides and no line runs along
  /// that edge. A hole's outline is closed.
  @Test func theInspectorsOutlineIsOpenAtTheScreensEdge() throws {
    func elements(_ path: Path) -> (points: [CGPoint], closed: Bool) {
      var points: [CGPoint] = []
      var closed = false
      // a Path is no sequence: its elements come one at a time
      func take(_ element: Path.Element) {
        switch element {
        case .move(let to), .line(let to): points.append(to)
        case .closeSubpath: closed = true
        default: break
        }
      }
      path.forEach(take)
      return (points, closed)
    }
    let size = CGSize(width: 760, height: 260)
    let notch = elements(try #require(ProfileShape.outline(of: try syntheticProfile(), in: size)))
    #expect(!notch.closed, "no line joins the outline's ends along the screen's edge")
    let top = try #require(notch.points.map(\.y).min())
    #expect(notch.points.first?.y == top && notch.points.last?.y == top, "both ends are on the screen's edge")
    #expect(notch.points.filter { $0.y == top }.count == 2, "only the two ends are on the screen's edge")
    let left = try #require(notch.points.map(\.x).min())
    let right = try #require(notch.points.map(\.x).max())
    #expect(Set([notch.points.first?.x, notch.points.last?.x]) == Set([left, right]), "one end at each side")
    #expect(notch.points.count > 1000, "the sides and the lower edge are all drawn")

    let hole = try syntheticProfile("vectors/schema-0.4/profile-synthetic-hole.json")
    #expect(elements(try #require(ProfileShape.outline(of: hole, in: size))).closed, "a hole's outline is closed")
  }
}

@Suite(.enabled(if: snapshotFolder != nil, "set NOTCHMEASURE_SNAPSHOTS to save the tabs as pictures"))
struct SnapshotTests {
  @Test @MainActor func savesTheTabs() throws {
    let folder = try #require(snapshotFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try withTemporaryStorageRoot {
      for (name, view) in tabs(AppModel(), inspecting: try syntheticProfile()) {
        let image = try #require(try render(view, size: CGSize(width: 760, height: 620)).cgImage)
        let url = folder.appendingPathComponent("measure-\(name).png")
        let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(out, image, nil)
        #expect(CGImageDestinationFinalize(out))
      }
    }
  }
}
