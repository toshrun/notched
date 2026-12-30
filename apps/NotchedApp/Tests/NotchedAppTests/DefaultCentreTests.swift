import AppKit
import Foundation
import NotchedCore
import Testing

@testable import NotchFit
@testable import NotchedApp
@testable import NotchedMeasure

/// A test's model or controller must not hear the default centre: another test posts there, and a model that hears it
/// refreshes and creates the real Application Support folders.
struct DefaultCentreTests {
  /// A controller made with its own centre ignores a screen change posted on the default centre.
  @Test @MainActor func aControllerOnItsOwnCentreIgnoresTheDefaultCentre() throws {
    _ = NSApplication.shared
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    let controller = AppController(
      seeds: folder, handle: { "tester" }, showsWindows: false, notifications: NotificationCenter())
    controller.start(display: display(), at: .box)
    #expect(controller.screenObserver != nil)
    let heard = controller.screenChanges
    NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
    #expect(controller.screenChanges == heard)
    controller.closeCard()
  }

  /// A model made with its own centre does not read the display again for a post on the default centre.
  @Test @MainActor func aModelOnItsOwnCentreIgnoresTheDefaultCentre() {
    var reads = 0
    let model = AppModel(
      readDisplay: {
        reads += 1
        return nil
      }, notifications: NotificationCenter())
    let before = reads
    NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
    NotificationCenter.default.post(name: NSScreen.colorSpaceDidChangeNotification, object: nil)
    #expect(reads == before)
    model.close()
  }

  /// Every `AppModel(` and `AppController(` a test builds names its own centre, so none can be left on the default.
  @Test func everyModelAndControllerInTheTestsNamesItsCentre() throws {
    let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    var bare: [String] = []
    for case let file as URL in try #require(FileManager.default.enumerator(at: tests, includingPropertiesForKeys: nil))
    {
      guard file.pathExtension == "swift", file.lastPathComponent != "DefaultCentreTests.swift" else { continue }
      let text = try String(contentsOf: file, encoding: .utf8)
      for type in ["AppModel(", "AppController("] {
        for call in Self.calls(of: type, in: text) where !call.contains("notifications:") {
          bare.append("\(file.lastPathComponent): \(type)")
        }
      }
    }
    #expect(bare.isEmpty, "built on the default centre: \(bare)")
  }

  /// The text of each call of `type` in `text`, from its opening parenthesis to the matching close.
  static func calls(of type: String, in text: String) -> [String] {
    var found: [String] = []
    var from = text.startIndex
    while let hit = text.range(of: type, range: from..<text.endIndex) {
      from = hit.upperBound
      // a declaration or a comment's mention is not a call
      let line = text[text.lineRange(for: hit)]
      if line.contains("///") || line.contains("init(") || line.contains("func ") { continue }
      var depth = 1
      var end = hit.upperBound
      while end < text.endIndex, depth > 0 {
        if text[end] == "(" { depth += 1 } else if text[end] == ")" { depth -= 1 }
        end = text.index(after: end)
      }
      found.append(String(text[hit.lowerBound..<end]))
    }
    return found
  }
}
