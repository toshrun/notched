import Foundation
import Testing

/// Waits bounded in turns of the main actor: a wait that ends gives its value, one that never ends fails by name and
/// lets the test go on, and time in which other work holds the main actor spends no turns.
@MainActor
struct MainActorTurnsTests {
  /// Whether `issue` was recorded with exactly `comment`.
  nonisolated private static func recorded(_ issue: Issue, _ comment: String) -> Bool {
    issue.comments.contains { $0.rawValue == comment }
  }

  @Test func aWaitThatEndsGivesItsValue() async {
    let value = await withinTurns("a short wait") {
      try? await Task.sleep(for: .milliseconds(20))
      return 7
    }
    #expect(value == 7)
  }

  /// A wait that never ends records an issue naming it once its turns are spent, gives nil, and is left behind.
  @Test func aWaitThatNeverEndsFailsByName() async {
    var value: Int? = 0
    await withKnownIssue {
      value = await withinTurns("the hour", turns: 5, tick: .milliseconds(10)) {
        try? await Task.sleep(for: .seconds(3600))
        return 1
      }
    } matching: {
      Self.recorded($0, "the hour did not end within 5 turns of the main actor")
    }
    #expect(value == nil)
  }

  /// While other work holds the main actor for 1 s, the 50 turns of 10 ms, half a second while it is free, are not
  /// spent: a wait that ends 0.2 s after the main actor is let go still gives its value. A deadline counted from the
  /// call would run out while the main actor is held.
  @Test func aBusyMainActorSpendsNoTurns() async {
    Task { @MainActor in usleep(1_000_000) }
    let value = await withinTurns("a wait behind a busy main actor", turns: 50, tick: .milliseconds(10)) {
      try? await Task.sleep(for: .milliseconds(1200))
      return 1
    }
    #expect(value == 1)
  }

  /// A held read the test never lets go records an issue naming it once its turns are spent, and lands.
  @Test func aHeldReadNeverLetGoFailsByName() async {
    await withKnownIssue {
      _ = await HeldReads(turns: 3).read([], kind: .notch)
    } matching: {
      Self.recorded($0, "read 0 was never let go within 3 turns of the main actor")
    }
  }
}
