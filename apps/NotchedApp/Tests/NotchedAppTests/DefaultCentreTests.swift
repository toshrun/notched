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
      seeds: folder, handle: { _ in "tester" }, showsWindows: false, notifications: NotificationCenter())
    controller.start(display: display(), at: .box)
    #expect(controller.screenObserver != nil)
    let heard = controller.screenChanges
    NotificationCenter.default.post(name: NSApplication.didChangeScreenParametersNotification, object: nil)
    #expect(controller.screenChanges == heard)
    controller.closeCard()
  }

  /// A model made with its own centre does not read the display again for a post on the default centre.
  @Test @MainActor func aModelOnItsOwnCentreIgnoresTheDefaultCentre() {
    // the model's first refresh creates its folders, so they go under a temporary root
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("centre-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    Storage.$rootOverride.withValue(root) {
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
  }

  /// Every `AppModel(`, `AppController(` and `MeasureStep(` a test builds names its own centre, and every `AppModel(`
  /// and `MeasureStep(` is built inside a temporary storage root, so none hears the default centre or reaches the real
  /// Application Support folders.
  @Test func everyModelControllerAndStepInTheTestsIsOffTheRealFolders() throws {
    let tests = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    var bare: [String] = []
    var outside: [String] = []
    for case let file as URL in try #require(FileManager.default.enumerator(at: tests, includingPropertiesForKeys: nil))
    {
      guard file.pathExtension == "swift" else { continue }
      let text = try String(contentsOf: file, encoding: .utf8)
      for type in ["AppModel(", "AppController(", "MeasureStep("] {
        for call in Self.calls(of: type, in: text) {
          if !call.text.contains("notifications:") { bare.append("\(file.lastPathComponent): \(type)") }
          if type != "AppController(", !Self.isInsideStorageRoot(call.start, in: text) {
            outside.append("\(file.lastPathComponent): \(type)")
          }
        }
      }
    }
    #expect(bare.isEmpty, "built on the default centre: \(bare)")
    #expect(outside.isEmpty, "built outside a temporary storage root: \(outside)")
  }

  /// A call of a type found in a source: its text, and where it starts.
  struct Call {
    let text: String
    let start: String.Index
  }

  /// The openers whose closure binds `Storage` to a temporary root.
  static let rootOpeners = ["withTemporaryStorageRoot", "withRoot", "rootOverride.withValue"]

  /// Whether `index` lies inside a closure opened by a temporary storage root's helper, found by walking back over
  /// the braces that enclose it. A call right under the comment `// the caller's storage root` is taken as inside.
  static func isInsideStorageRoot(_ index: String.Index, in text: String) -> Bool {
    // a helper that only runs inside its caller's root says so on the line above the call
    let callLine = text.lineRange(for: index..<index)
    if callLine.lowerBound > text.startIndex {
      let above = text.lineRange(for: text.index(before: callLine.lowerBound)..<text.index(before: callLine.lowerBound))
      if text[above].contains("// the caller's storage root") { return true }
    }
    var depth = 0
    var at = index
    while at > text.startIndex {
      at = text.index(before: at)
      if text[at] == "}" {
        depth += 1
      } else if text[at] == "{" {
        if depth > 0 {
          depth -= 1
          continue
        }
        // the line of an enclosing brace names its helper
        let line = String(text[text.lineRange(for: at..<at)])
        if rootOpeners.contains(where: { line.contains($0) }) { return true }
      }
    }
    return false
  }

  /// The text of each call of `type` in `text`, from its opening parenthesis to the matching close.
  static func calls(of type: String, in text: String) -> [Call] {
    var found: [Call] = []
    var from = text.startIndex
    while let hit = text.range(of: type, range: from..<text.endIndex) {
      from = hit.upperBound
      // a declaration, a comment's mention or a quoted name is not a call
      let line = text[text.lineRange(for: hit)]
      if line.contains("//") || line.contains("init(") || line.contains("func ") { continue }
      if hit.lowerBound > text.startIndex, text[text.index(before: hit.lowerBound)] == "\"" { continue }
      var depth = 1
      var end = hit.upperBound
      while end < text.endIndex, depth > 0 {
        if text[end] == "(" { depth += 1 } else if text[end] == ")" { depth -= 1 }
        end = text.index(after: end)
      }
      found.append(Call(text: String(text[hit.lowerBound..<end]), start: hit.lowerBound))
    }
    return found
  }
}
