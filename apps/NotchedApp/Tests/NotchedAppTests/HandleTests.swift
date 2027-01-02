import AppKit
import Foundation
import NotchFitCore
import NotchedCore
import Testing

@testable import NotchFit
@testable import NotchedApp

/// The fit asks for no handle: it keeps the one remembered, or makes one from the display's model identifier once and
/// keeps it; `--handle` still sets it.
@MainActor struct HandleTests {
  /// Runs `body` with defaults of its own, removed after.
  private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
    let suite = "NotchedAppTests.handle.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    try body(defaults)
  }

  @Test func withNoHandleKeptOneIsMadeSavedAndKeptAfterARelaunch() throws {
    try withDefaults { defaults in
      let made = contributorHandle(remembering: nil, modelIdentifier: "Mac17,2", defaults: defaults)
      #expect(made.range(of: #"^mac17-2-[a-z0-9]{4}$"#, options: .regularExpression) != nil, "\(made)")
      #expect(defaults.string(forKey: HandleStore.key) == made)
      // a relaunch: a store of its own over the same settings
      #expect(HandleStore(defaults: defaults).resolve(modelIdentifier: "Mac17,2") == made)
      #expect(contributorHandle(remembering: nil, modelIdentifier: "Mac16,1", defaults: defaults) == made)
    }
  }

  @Test func aValidHandleKeptIsKeptAndAnInvalidOneReplaced() throws {
    try withDefaults { defaults in
      defaults.set("typed_by-hand", forKey: HandleStore.key)
      #expect(contributorHandle(remembering: nil, modelIdentifier: "Mac17,2", defaults: defaults) == "typed_by-hand")
      defaults.set("not a handle", forKey: HandleStore.key)
      let made = contributorHandle(remembering: nil, modelIdentifier: "Mac17,2", defaults: defaults)
      #expect(made.hasPrefix("mac17-2-") && defaults.string(forKey: HandleStore.key) == made)
    }
  }

  @Test func theHandleOptionSetsTheHandle() throws {
    try withDefaults { defaults in
      defaults.set("mac17-2-abcd", forKey: HandleStore.key)
      let option = LaunchOptions(arguments: ["Notched", "--handle", "someone"]).handle
      #expect(contributorHandle(remembering: option, modelIdentifier: "Mac17,2", defaults: defaults) == "someone")
      #expect(defaults.string(forKey: HandleStore.key) == "someone")
      let invalid = LaunchOptions(arguments: ["Notched", "--handle", "-no"]).handle
      #expect(contributorHandle(remembering: invalid, modelIdentifier: "Mac17,2", defaults: defaults) == "someone")
    }
  }

  /// The controller hands the fit display's model identifier to the handle it records.
  @Test func theFitMakesTheHandleFromItsDisplaysModelIdentifier() throws {
    _ = NSApplication.shared
    let folder = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: folder) }
    var asked: [String] = []
    let controller = AppController(
      seeds: folder,
      handle: {
        asked.append($0)
        return "someone"
      }, showsWindows: false, reading: { _ in (nil, false) }, notifications: NotificationCenter())
    controller.start(display: display())
    #expect(asked == ["Mac17,2"])
    #expect(controller.fit != nil, "the fit opens with no question asked")
  }
}
