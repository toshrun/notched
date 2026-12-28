// Where the app is: home, or a step it runs. A step's every way out comes back home, read again, so what the step saved
// shows there. `notched://fit` runs the notch fit from home; `notched://check` runs the edge check.
import AppKit
import Foundation
import NotchFit
import NotchFitCore
import NotchedCore
import NotchedMac

/// The command line: `--handle NAME` remembers a handle without asking; `--seeds DIR` saves and reads seeds in DIR
/// instead of the default seeds folder.
struct LaunchOptions: Equatable {
  var handle: String?
  var seeds: URL?

  init(arguments: [String]) {
    func value(_ flag: String) -> String? {
      arguments.firstIndex(of: flag).flatMap { $0 + 1 < arguments.count ? arguments[$0 + 1] : nil }
    }
    handle = value("--handle")
    seeds = value("--seeds").map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true) }
  }
}

/// A link the app answers: `notched://fit` opens the notch fit, and `notched://check?...` the edge check with the options
/// its query holds (`CheckOptions`).
enum AppLink: Equatable {
  case fit
  case check(CheckOptions)
  /// A check link whose query cannot be read: the app says why, and draws and saves nothing.
  case refusedCheck(String)

  init?(_ url: URL) {
    guard url.scheme?.lowercased() == CheckOptions.scheme else { return nil }
    switch url.host?.lowercased() {
    case "fit":
      self = .fit
    case CheckOptions.host:
      let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
      do {
        self = .check(try CheckOptions(queryItems: query))
      } catch {
        self = .refusedCheck((error as? NotchedError)?.message ?? "\(error)")
      }
    default:
      return nil
    }
  }
}

/// What a step starts: the fit on a display at a stage, or the edge check with its options.
enum StepStart: Equatable {
  case fit(DisplayFacts, Stage)
  case check(CheckOptions)
  case refusedCheck(String)
}

/// How the home screen shows: in front, the app brought forward and the card taking the keyboard, or in place, where
/// the card it replaces was, the app neither brought forward nor given the keyboard.
enum HomePlacement: Equatable {
  case front
  case inPlace
}

@MainActor
final class AppRouter {
  enum Screen: Equatable {
    /// Before the home screen first shows: a link waits for it.
    case launching
    case home(HomeState)
    case step(HomeStep)
  }

  private(set) var screen = Screen.launching
  private let readHome: @MainActor () -> HomeState
  private let showHome: @MainActor (HomeState, HomePlacement) -> Void
  private let hideHome: @MainActor () -> Void
  private let startStep: @MainActor (StepStart) -> Void
  private let bringToFront: @MainActor () -> Void
  private let checkDisplaysChanged: @MainActor () -> Void
  /// The link that came before the home screen showed.
  private var pendingLink: AppLink?

  /// - Parameters:
  ///   - readHome: the home screen for this Mac now.
  ///   - showHome: draws it, in front or in place.
  ///   - hideHome: takes it away while a step runs.
  ///   - startStep: starts the fit on a display at a stage, or the edge check.
  ///   - bringToFront: puts the app in front of other apps, as a link asks.
  ///   - checkDisplaysChanged: told when the displays change while the edge check runs.
  init(
    readHome: @escaping @MainActor () -> HomeState, showHome: @escaping @MainActor (HomeState, HomePlacement) -> Void,
    hideHome: @escaping @MainActor () -> Void, startStep: @escaping @MainActor (StepStart) -> Void,
    bringToFront: @escaping @MainActor () -> Void, checkDisplaysChanged: @escaping @MainActor () -> Void = {}
  ) {
    self.checkDisplaysChanged = checkDisplaysChanged
    self.readHome = readHome
    self.showHome = showHome
    self.hideHome = hideHome
    self.startStep = startStep
    self.bringToFront = bringToFront
  }

  /// Shows the home screen, then the step a link asked for on the way.
  func launch() {
    refreshHome(.front)
    if let link = pendingLink {
      pendingLink = nil
      answer(link)
    }
  }

  /// Runs `step` from a home screen whose steps show; anything else is ignored.
  func run(_ step: HomeStep) {
    guard case .home(let state) = screen, case .steps(let display, _) = state.content else { return }
    if let stage = step.stage { begin(step, .fit(display, stage)) } else { begin(step, .check(CheckOptions())) }
  }

  private func begin(_ step: HomeStep, _ start: StepStart) {
    screen = .step(step)
    hideHome()
    startStep(start)
  }

  /// A step was left, saved or not: home, read again.
  func leave() {
    guard case .step = screen else { return }
    refreshHome(.front)
  }

  /// The displays changed: a home screen showing is read again, so opening the lid or switching to the default size
  /// shows the steps. It is drawn in place: a display plugged in, a wake, or a new resolution never takes the keyboard
  /// from the app in front, where Esc would then quit Notched. The fit is left alone; the edge check is told, and stops
  /// when its display's mode is no longer the one it drew for.
  func displaysChanged() {
    switch screen {
    case .home: refreshHome(.inPlace)
    case .step(.edgeCheck): checkDisplaysChanged()
    case .launching, .step: break
    }
  }

  /// Answers `url`: a link brings the app to the front, then runs the notch fit (`notched://fit`) from a home whose
  /// steps show, or the edge check (`notched://check`) from any home, as the check names its own reason when it cannot
  /// run. It waits for home while launching, and leaves a step that runs as it is.
  func open(_ url: URL) {
    guard let link = AppLink(url) else { return }
    bringToFront()
    switch screen {
    case .launching: pendingLink = link
    case .home: answer(link)
    case .step: break
    }
  }

  private func answer(_ link: AppLink) {
    switch link {
    // `run` starts nothing unless home shows the steps
    case .fit: run(.notchOutline)
    case .check(let options): begin(.edgeCheck, .check(options))
    case .refusedCheck(let message): begin(.edgeCheck, .refusedCheck(message))
    }
  }

  private func refreshHome(_ placement: HomePlacement) {
    let state = readHome()
    screen = .home(state)
    showHome(state, placement)
  }
}

/// The router over `controller`: a step it runs starts the fit or the edge check, and every way out of either comes back
/// home.
@MainActor
func assemble(
  controller: AppController, readHome: @escaping @MainActor () -> HomeState,
  showHome: @escaping @MainActor (HomeState, HomePlacement) -> Void, hideHome: @escaping @MainActor () -> Void,
  bringToFront: @escaping @MainActor () -> Void
) -> AppRouter {
  let router = AppRouter(
    readHome: readHome, showHome: showHome, hideHome: hideHome,
    startStep: { [weak controller] start in
      switch start {
      case .fit(let display, let stage): controller?.start(display: display, at: stage)
      case .check(let options): controller?.startCheck(options)
      case .refusedCheck(let message): controller?.refuseCheck(message)
      }
    }, bringToFront: bringToFront, checkDisplaysChanged: { [weak controller] in controller?.checkDisplaysChanged() })
  controller.onLeave = { [weak router] in router?.leave() }
  return router
}

/// The home screen's window on the built-in display, or the main one with none.
@MainActor
final class HomePresenter {
  private var window: HomeWindow?
  var run: (HomeStep) -> Void = { _ in }

  /// Shows `state` on a new window: in front, the app is activated and the window takes the keyboard; in place, the
  /// window takes the old one's place in the window order and is the app's key window, and the app stays where it is.
  func show(_ state: HomeState, _ placement: HomePlacement) {
    let old = window
    let card = HomeCard(
      state: state, run: { [weak self] in self?.run($0) }, quit: { NSApp.terminate(nil) },
      openSettings: {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
          NSWorkspace.shared.open(url)
        }
      })
    // with no display at all nothing is drawn; the next display change draws it
    guard let screen = NSScreen.screens.first(where: { isBuiltIn($0) }) ?? NSScreen.main ?? NSScreen.screens.first
    else {
      return
    }
    let made = HomeWindow.make(card, screen: screen.frame, visible: screen.visibleFrame)
    made.onKey = { [weak self] event in
      let action = homeKeyAction(for: event, content: state.content)
      switch action {
      case .run(let step):
        self?.run(step)
        return true
      case .quit:
        NSApp.terminate(nil)
        return true
      case nil:
        return false
      }
    }
    window = made
    switch placement {
    case .front:
      old?.orderOut(nil)
      NSApp.activate(ignoringOtherApps: true)
      made.makeKeyAndOrderFront(nil)
    case .inPlace:
      if let old { made.order(.above, relativeTo: old.windowNumber) } else { made.orderFront(nil) }
      old?.orderOut(nil)
      // the app's key window, as the old one was: the keyboard comes to it only when the app is in front, as makeKey
      // never activates the app
      made.makeKey()
    }
  }

  func hide() {
    window?.orderOut(nil)
    window = nil
  }

  private func isBuiltIn(_ screen: NSScreen) -> Bool {
    guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else {
      return false
    }
    return CGDisplayIsBuiltin(id) != 0
  }
}

/// Puts the app together at launch and hands it links.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
  private let options: LaunchOptions
  private var router: AppRouter?
  private let presenter = HomePresenter()
  private var controller: AppController?

  init(options: LaunchOptions) {
    self.options = options
  }

  func applicationWillFinishLaunching(_ notification: Notification) {
    let seeds = options.seeds ?? Self.defaultSeeds()
    let handle = options.handle
    let checks = defaultChecksFolder()
    let controller = AppController(seeds: seeds, handle: { contributorHandle(remembering: handle) }, checks: checks)
    let presenter = presenter
    let router = assemble(
      controller: controller, readHome: { HomeState.read(seeds: seeds, checks: checks) },
      showHome: { presenter.show($0, $1) },
      hideHome: { presenter.hide() }, bringToFront: { NSApp.activate(ignoringOtherApps: true) })
    presenter.run = { [weak router] in router?.run($0) }
    self.controller = controller
    self.router = router
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    router?.launch()
  }

  func application(_ application: NSApplication, open urls: [URL]) {
    for url in urls { router?.open(url) }
  }

  func applicationDidChangeScreenParameters(_ notification: Notification) {
    router?.displaysChanged()
  }

  /// The seeds folder in Application Support, an older one moved into it first.
  private static func defaultSeeds() -> URL {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    _ = try? SeedsFolder.migrate(applicationSupport: support)
    return seedsDirectory(applicationSupport: support)
  }
}
