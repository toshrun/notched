import AppKit
import ImageIO
import SwiftUI
import Testing
import UniformTypeIdentifiers

@testable import NotchedMeasure

/// The folder `NOTCHMEASURE_SNAPSHOTS` names, where the tabs are saved to look at. The test does nothing otherwise.
private let snapshotFolder: URL? = ProcessInfo.processInfo.environment["NOTCHMEASURE_SNAPSHOTS"].map {
  URL(fileURLWithPath: $0, isDirectory: true)
}

/// `view` drawn by AppKit at 2x into a bitmap, in a window that is never shown.
@MainActor func render<V: View>(_ view: V, size: CGSize) throws -> CGImage {
  _ = NSApplication.shared
  let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height))
  host.frame = CGRect(origin: .zero, size: size)
  let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
  window.contentView = host
  host.layoutSubtreeIfNeeded()
  let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
  host.cacheDisplay(in: host.bounds, to: rep)
  return try #require(rep.cgImage)
}

@Suite(.enabled(if: snapshotFolder != nil, "set NOTCHMEASURE_SNAPSHOTS to save the tabs as pictures"))
struct SnapshotTests {
  private func save(_ image: CGImage, as name: String, in folder: URL) throws {
    let url = folder.appendingPathComponent("\(name).png")
    let out = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
    CGImageDestinationAddImage(out, image, nil)
    #expect(CGImageDestinationFinalize(out))
  }

  @Test @MainActor func savesTheTabs() throws {
    let folder = try #require(snapshotFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try withTemporaryStorageRoot {
      let model = AppModel()
      let tabs: [(String, AnyView)] = [
        ("measure", AnyView(MeasureTab(model: model).measureLook())),
        ("report", AnyView(ReportTab(model: model).measureLook())),
        ("inspector", AnyView(InspectorTab(model: model).measureLook())),
      ]
      for (name, view) in tabs {
        try save(try render(view, size: CGSize(width: 760, height: 620)), as: "measure-\(name)", in: folder)
      }
    }
  }

  /// The report's buttons with the export profile shown, before a save and after one, the command under the pointer
  /// so its Copy chip shows.
  @Test @MainActor func savesTheReportActions() throws {
    let folder = try #require(snapshotFolder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    try withTemporaryStorageRoot {
      let model = AppModel()
      let profile = try seedVectorProfile()
      for (name, path, height) in [("before", nil, 72), ("after", "/Users/observer/Documents/\(profile.id).json", 112)]
        as [(String, String?, Double)]
      {
        model.exportedPath = path
        let view = ReportActions(model: model, profile: profile, commandHovered: true).padding(12)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).measureLook()
        try save(
          try render(view, size: CGSize(width: 760, height: height)), as: "measure-export-\(name)", in: folder)
      }
    }
  }
}
