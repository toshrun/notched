import Foundation
import Testing

/// A bound on a wait counted in turns of the main actor, not in seconds. A turn is a sleep of `tick` that ends on the
/// main actor: while other tests hold the main actor, a turn lasts until they let it go and still spends one, so a busy
/// machine cannot spend the budget, and a wait that never ends still runs out of turns.
enum MainActorTurns {
  /// One turn's sleep.
  static let tick: Duration = .milliseconds(100)

  /// The turns a wait has: at least 2 minutes while the main actor is free.
  static let budget = 1200

  /// Spends `turns` turns of `tick` each. Returns false as soon as `ended` holds, or when the task is cancelled; true
  /// once every turn is spent.
  @MainActor static func spend(
    _ turns: Int, tick: Duration = MainActorTurns.tick, unless ended: @Sendable () -> Bool = { false }
  ) async -> Bool {
    for _ in 0..<turns {
      if ended() { return false }
      do { try await Task.sleep(for: tick) } catch { return false }
    }
    return !ended()
  }
}

/// A continuation resumed once, by whichever of the wait and the count of turns comes first. Unchecked Sendable: every
/// access to `continuation` holds `lock`; a `Mutex` here crashes Swift 6.0's IRGen.
private final class ResumeOnce<T: Sendable>: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<T, Never>?

  init(_ continuation: CheckedContinuation<T, Never>) { self.continuation = continuation }

  /// Whether it has been taken.
  var taken: Bool { lock.withLock { continuation == nil } }

  /// The continuation, the first time; nil after.
  func take() -> CheckedContinuation<T, Never>? {
    lock.withLock {
      defer { continuation = nil }
      return continuation
    }
  }
}

/// What `wait` gives, or nil once `turns` turns of the main actor are spent before it ends: then an issue says that
/// `what` did not end, and the wait is left behind, so a wait that never ends fails the test by name instead of hanging
/// the run. The wait runs off the main actor; the turns are counted on it.
@MainActor func withinTurns<T: Sendable>(
  _ what: String, turns: Int = MainActorTurns.budget, tick: Duration = MainActorTurns.tick,
  sourceLocation: SourceLocation = #_sourceLocation, _ wait: @escaping @Sendable () async -> T
) async -> T? {
  await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
    let once = ResumeOnce(continuation)
    Task.detached {
      let value = await wait()
      once.take()?.resume(returning: value)
    }
    Task { @MainActor in
      guard await MainActorTurns.spend(turns, tick: tick, unless: { once.taken }), let left = once.take() else {
        return
      }
      Issue.record("\(what) did not end within \(turns) turns of the main actor", sourceLocation: sourceLocation)
      left.resume(returning: nil)
    }
  }
}
