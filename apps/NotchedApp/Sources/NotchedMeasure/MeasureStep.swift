// Measure as a step of the Notched app: the window the home screen opens, what the home screen reads of past sessions,
// and the way out. The session, the report and the inspector are this module's; the app only opens and leaves it.
import AppKit
import NotchedCore
import SwiftUI

/// A session that stopped before its last answer: its log holds the answers given, and a run carries on from them.
public struct SavedSession: Equatable, Sendable {
  /// The day the session started, YYYY-MM-DD.
  public let date: String
  /// The answers its log holds.
  public let completed: Int
  /// The answers the whole session takes.
  public let total: Int

  public init(date: String, completed: Int, total: Int) {
    self.date = date
    self.completed = completed
    self.total = total
  }

  /// "12 of 80 answers saved", the home screen's state for the step.
  public var words: String { "\(completed) of \(total) answers saved" }
}

/// What the home screen shows of Measure: the day of the newest session, and the newest one when it is unfinished.
public struct MeasureHistory: Equatable, Sendable {
  /// The day the newest session log started, YYYY-MM-DD; nil when no session was ever run.
  public var lastDate: String?
  /// The newest session, when it stopped before its last answer.
  public var unfinished: SavedSession?

  public init(lastDate: String? = nil, unfinished: SavedSession? = nil) {
    self.lastDate = lastDate
    self.unfinished = unfinished
  }

  /// No session ever run.
  public static let none = MeasureHistory()

  /// Reads the session logs in the folder the old Notched Measure app used, so a session it saved shows here.
  public static func read() -> MeasureHistory {
    guard let newest = Storage.sessionLogs().first else { return .none }
    return MeasureHistory(lastDate: Storage.logDate(newest), unfinished: Storage.unfinishedSession(at: newest))
  }
}

/// The Measure window: dark, titled, and closed by its red button or ⌘W, which leaves the step.
@MainActor
public final class MeasureStep: NSObject, NSWindowDelegate {
  /// Called once the window is gone, every way out: the window closed, or the step left.
  public var onLeave: @MainActor () -> Void = {}
  private let defaults: UserDefaults
  private let notifications: NotificationCenter
  private var window: NSWindow?
  private var model: AppModel?
  private var appearanceBefore: NSAppearance?

  /// - Parameters:
  ///   - defaults: where the step keeps its settings between launches.
  ///   - notifications: the centre the step's model listens on for display changes; `.default` in the app.
  public init(defaults: UserDefaults = .standard, notifications: NotificationCenter = .default) {
    self.defaults = defaults
    self.notifications = notifications
  }

  /// Every window the step opens is dark, whatever the system's appearance: its window with its title bar, the stage,
  /// and the alerts and file panels, which belong to no window and follow the app.
  public static func applyAppearance() {
    NSApp.appearance = NSAppearance(named: .darkAqua)
  }

  public var isShowing: Bool { window != nil }

  /// Opens the step's window and brings the app forward; with `resume`, carries on the saved session at once.
  public func show(resume: Bool = false) {
    guard window == nil else { return }
    appearanceBefore = NSApp.appearance
    Self.applyAppearance()
    MeasureSettings.carryOver(from: MeasureSettings.oldDomain, into: defaults)
    let model = AppModel(defaults: defaults, notifications: notifications)
    self.model = model
    let host = NSHostingController(rootView: ContentView(model: model).frame(minWidth: 760, minHeight: 620))
    let made = NSWindow(contentViewController: host)
    made.title = "Notched Measure"
    made.styleMask = [.titled, .closable, .miniaturizable, .resizable]
    made.isReleasedWhenClosed = false
    made.delegate = self
    made.center()
    window = made
    NSApp.activate()
    made.makeKeyAndOrderFront(nil)
    if resume { model.resumeSavedSession() }
  }

  /// Leaves the step: a probe, session or camera target on the panel is put away with what it saved, and the window
  /// closes. Every answer already given is in its log, so a session left in the middle carries on from there.
  public func leave() {
    guard let window else { return }
    model?.leave()
    model?.close()
    self.window = nil
    model = nil
    window.delegate = nil
    window.orderOut(nil)
    NSApp.appearance = appearanceBefore
    appearanceBefore = nil
    onLeave()
  }

  public func windowShouldClose(_ sender: NSWindow) -> Bool {
    // the window goes through `leave`, so the panel is put away first
    leave()
    return false
  }
}
