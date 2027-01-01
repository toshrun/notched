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
  /// Nonisolated, with nothing captured: Swift 6.0's `withKnownIssue` does not take the caller's isolation, so a
  /// closure isolated to the main actor cannot be passed to it. An `#expect` that fails inside is not the known issue,
  /// so it still fails the test.
  @Test nonisolated func aWaitThatNeverEndsFailsByName() async {
    await withKnownIssue {
      let value = await withinTurns("the hour", turns: 5, tick: .milliseconds(10)) {
        try? await Task.sleep(for: .seconds(3600))
        return 1
      }
      #expect(value == nil)
    } matching: {
      Self.recorded($0, "the hour did not end within 5 turns of the main actor")
    }
  }

  /// While other work holds the main actor for 2 s, the 100 turns of 10 ms, at least 1 s while it is free, are not
  /// spent: a wait that ends 0.1 s after the hold ends, whenever the hold starts, still gives its value. A deadline
  /// counted from the call would run out while the main actor is held.
  @Test func aBusyMainActorSpendsNoTurns() async {
    let hold = Task { @MainActor in usleep(2_000_000) }
    let value = await withinTurns("a wait behind a busy main actor", turns: 100, tick: .milliseconds(10)) {
      await hold.value
      try? await Task.sleep(for: .milliseconds(100))
      return 1
    }
    #expect(value == 1)
  }

  /// A held read the test never lets go records an issue naming it once its turns are spent, and lands. Nonisolated
  /// for Swift 6.0's `withKnownIssue`, as above.
  @Test nonisolated func aHeldReadNeverLetGoFailsByName() async {
    await withKnownIssue {
      _ = await HeldReads(turns: 3).read([], kind: .notch)
    } matching: {
      Self.recorded($0, "read 0 was never let go within 3 turns of the main actor")
    }
  }
}
