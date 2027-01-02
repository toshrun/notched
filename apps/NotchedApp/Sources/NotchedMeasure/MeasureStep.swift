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

/// What the home screen shows of Measure: the day of the newest session, and the session the Measure card offers to
/// continue, if any.
public struct MeasureHistory: Equatable, Sendable {
  /// The day the newest session log started, YYYY-MM-DD; nil when no session was ever run.
  public var lastDate: String?
  /// The session the Measure card offers to continue when the step opens: the newest unfinished one of the notch
  /// seed, when it fits the display, seed and handle and no other copy writes to it.
  public var unfinished: SavedSession?

  public init(lastDate: String? = nil, unfinished: SavedSession? = nil) {
    self.lastDate = lastDate
    self.unfinished = unfinished
  }

  /// No session ever run.
  public static let none = MeasureHistory()

  /// Reads the session logs in the folder the old Notched Measure app used, so a session it saved shows here, and
  /// works out the session to continue as the step's window would on opening: from the built-in display macOS
  /// reports and the handle kept in `defaults`.
  @MainActor
  public static func read(defaults: UserDefaults = .standard) -> MeasureHistory {
    let reading = readBuiltIn()
    return read(
      key: reading?.facts.key, colourProfile: reading?.space?.name,
      handle: MeasureSettings.value("handle", in: defaults) as? String ?? "")
  }

  /// The history for the built-in display `key` in the colour profile `colourProfile`, nil when there is none or it
  /// cannot be made linear, and the observer's handle `handle`. The window opens on the notch seed
  /// (`AppModel.seedKind`), so that seed's newest unfinished log is the one weighed, by `Storage.carryOn`'s rules.
  static func read(key: ProfileKey?, colourProfile: String?, handle: String) -> MeasureHistory {
    let logs = Storage.sessionLogs()
    guard let newest = logs.first else { return .none }
    let history = MeasureHistory(lastDate: Storage.logDate(newest))
    guard let key, let colourProfile else { return history }
    let kind = Storage.settledSeedKind(chosen: .notch, available: Storage.availableSeedKinds(key))
    guard let seed = Storage.readSeed(key, kind: kind).seed else { return history }
    let fit = SessionFit.startedNow(key: key, colourProfile: colourProfile, seed: seed, observer: handle)
    guard
      case .offered(let url, _, _, let answers, let total) = Storage.carryOn(
        Storage.newestUnfinishedLog(logs, kind: kind), fit: fit)
    else { return history }
    let date = Storage.logDate(url) ?? history.lastDate ?? ""
    return MeasureHistory(
      lastDate: history.lastDate, unfinished: SavedSession(date: date, completed: answers, total: total))
  }
}

/// The Measure window: neutral dark, its title bar the window's colour with no title shown, fixed to its content, and
/// closed by its red button or ⌘W, which leaves the step.
@MainActor
public final class MeasureStep: NSObject, NSWindowDelegate {
  /// Called once the window is gone, every way out: the window closed, or the step left.
  public var onLeave: @MainActor () -> Void = {}
  /// Called once the window is gone for the notch fit (`fitNotch()`), in place of `onLeave`: the app runs the fit, and
  /// opens the step again when the fit is left.
  public var onFitNotch: @MainActor () -> Void = {}
  private let macName: String?
  private let defaults: UserDefaults
  private let notifications: NotificationCenter
  private var window: NSWindow?
  /// The window's model while it shows; a test switches its tab.
  private(set) var model: AppModel?
  private var appearanceBefore: NSAppearance?
  /// The observer of the window coming forward, which checks the display; present while the window is.
  private var keyObserver: NSObjectProtocol?

  /// - Parameters:
  ///   - macName: this Mac's name in the catalogue, which the Report and the Inspector name it by (146.13); nil when
  ///     the catalogue does not list it.
  ///   - defaults: where the step keeps its settings between launches.
  ///   - notifications: the centre the step's model listens on for display changes; `.default` in the app.
  public init(macName: String? = nil, defaults: UserDefaults = .standard, notifications: NotificationCenter = .default)
  {
    self.macName = macName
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
    model.macName = macName
    model.onFitNotch = { [weak self] in self?.fitNotch() }
    self.model = model
    let host = SizedHostingController(rootView: ContentView(model: model))
    let made = NSWindow(contentViewController: host)
    // the window follows the content: 640pt wide and as high as the card on Measure, 760pt on Report and Inspector,
    // each time a tab changes or Details open; once laid out, so no layout pass resizes the window inside itself
    host.onPreferredSize = { [weak made] size in
      Task { @MainActor in
        if let made { Self.fit(made, content: size) }
      }
    }
    host.sizingOptions = .preferredContentSize
    // the title names the window in the Window menu and to VoiceOver; the tab bar under it says where a person is
    made.title = "Notched Measure"
    made.titleVisibility = .hidden
    made.titlebarAppearsTransparent = true
    made.backgroundColor = NSColor(Look.window)
    // not resizable: the window is its content's size on every tab, so it cannot be dragged smaller than its card
    // (146.1)
    made.styleMask = [.titled, .closable, .miniaturizable]
    made.isReleasedWhenClosed = false
    made.delegate = self
    made.center()
    window = made
    NSApp.activate()
    made.makeKeyAndOrderFront(nil)
    // watched once the window is in front, so opening checks the display once, as the model's launch does; a refused
    // seed is not named again each time the window comes forward
    keyObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.didBecomeKeyNotification, object: made, queue: .main
    ) { [weak model] _ in
      MainActor.assumeIsolated { model?.check(repeatingRefusal: false) }
    }
    if resume { model.resumeSavedSession() }
  }

  /// Leaves the step: a probe, session or camera target on the panel is put away with what it saved, and the window
  /// closes. Every answer already given is in its log, so a session left in the middle carries on from there.
  public func leave() {
    guard putAway() else { return }
    onLeave()
  }

  /// Leaves the step for the notch fit: the window closes as `leave` closes it, then `onFitNotch` runs in place of
  /// `onLeave`. The step's Fit notch reaches it through `AppModel.fitNotch()`.
  public func fitNotch() {
    guard putAway() else { return }
    onFitNotch()
  }

  /// Puts the panel and the window away; false when the window is not showing.
  private func putAway() -> Bool {
    guard let window else { return false }
    if let keyObserver { NotificationCenter.default.removeObserver(keyObserver) }
    keyObserver = nil
    model?.leave()
    model?.close()
    self.window = nil
    model = nil
    window.delegate = nil
    window.orderOut(nil)
    NSApp.appearance = appearanceBefore
    appearanceBefore = nil
    return true
  }

  /// Sizes `window` so its content is `size`, its top left corner where it was; nothing for an empty size or the size
  /// it has. A frame taller than its screen's visible frame is cut to it, and one that would run below the screen's
  /// visible frame is moved up into it, so the window never leaves the screen.
  static func fit(_ window: NSWindow, content size: NSSize) {
    let target = clamped(window, content: size)
    guard target.width > 0, target.height > 0, window.contentRect(forFrameRect: window.frame).size != target else {
      return
    }
    var frame = window.frameRect(forContentRect: NSRect(origin: .zero, size: target))
    frame.origin = NSPoint(x: window.frame.minX, y: window.frame.maxY - frame.height)
    if let visible = (window.screen ?? NSScreen.main)?.visibleFrame, frame.minY < visible.minY {
      frame.origin.y = min(visible.minY, visible.maxY - frame.height)
    }
    window.setFrame(frame, display: true)
  }

  /// `size`, its height cut so the window's frame fits the visible frame of the window's screen.
  static func clamped(_ window: NSWindow, content size: NSSize) -> NSSize {
    guard let visible = (window.screen ?? NSScreen.main)?.visibleFrame else { return size }
    let bar = window.frame.height - window.contentRect(forFrameRect: window.frame).height
    return NSSize(width: size.width, height: min(size.height, visible.height - bar))
  }

  public func windowShouldClose(_ sender: NSWindow) -> Bool {
    // the window goes through `leave`, so the panel is put away first
    leave()
    return false
  }
}

/// The window's hosting controller, which says each new size its content asks for (`sizingOptions` set to
/// `.preferredContentSize`).
final class SizedHostingController: NSHostingController<ContentView> {
  /// Called with each new preferred content size.
  var onPreferredSize: @MainActor (NSSize) -> Void = { _ in }

  override var preferredContentSize: NSSize {
    didSet { if preferredContentSize != oldValue { onPreferredSize(preferredContentSize) } }
  }
}
