// Where the app is: home, or a step it runs. A step's every way out comes back home, read again, so what the step saved
// shows there. `notched://fit` runs the notch fit from home.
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

/// A link the app answers: `notched://fit` opens the notch fit.
enum AppLink: Equatable {
  case fit

  init?(_ url: URL) {
    guard url.scheme?.lowercased() == "notched", url.host?.lowercased() == "fit" else { return nil }
    self = .fit
  }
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
  private let showHome: @MainActor (HomeState) -> Void
  private let hideHome: @MainActor () -> Void
  private let startStep: @MainActor (DisplayFacts, Stage) -> Void
  private let bringToFront: @MainActor () -> Void
  /// `notched://fit` came before the home screen showed.
  private var fitRequested = false

  /// - Parameters:
  ///   - readHome: the home screen for this Mac now.
  ///   - showHome: draws it.
  ///   - hideHome: takes it away while a step runs.
  ///   - startStep: starts the fit on a display at a stage.
  ///   - bringToFront: puts the app in front of other apps, as a link asks.
  init(
    readHome: @escaping @MainActor () -> HomeState, showHome: @escaping @MainActor (HomeState) -> Void,
    hideHome: @escaping @MainActor () -> Void, startStep: @escaping @MainActor (DisplayFacts, Stage) -> Void,
    bringToFront: @escaping @MainActor () -> Void
  ) {
    self.readHome = readHome
    self.showHome = showHome
    self.hideHome = hideHome
    self.startStep = startStep
    self.bringToFront = bringToFront
  }

  /// Shows the home screen, then the notch fit if a link asked for it on the way.
  func launch() {
    refreshHome()
    if fitRequested {
      fitRequested = false
      run(.notchOutline)
    }
  }

  /// Runs `step` from a home screen whose steps show; anything else is ignored.
  func run(_ step: HomeStep) {
    guard case .home(let state) = screen, case .steps(let display, _) = state.content else { return }
    screen = .step(step)
    hideHome()
    startStep(display, step.stage)
  }

  /// A step was left, saved or not: home, read again.
  func leave() {
    guard case .step = screen else { return }
    refreshHome()
  }

  /// The displays changed: a home screen showing is read again, so opening the lid or switching to the default size
  /// shows the steps.
  func displaysChanged() {
    guard case .home = screen else { return }
    refreshHome()
  }

  /// Answers `url`: `notched://fit` brings the app to the front, then runs the notch fit from home, waits for home while
  /// launching, and leaves a step that runs as it is.
  func open(_ url: URL) {
    guard AppLink(url) == .fit else { return }
    bringToFront()
    switch screen {
    case .launching: fitRequested = true
    // `run` starts nothing unless home shows the steps
    case .home, .step: run(.notchOutline)
    }
  }

  private func refreshHome() {
    let state = readHome()
    screen = .home(state)
    showHome(state)
  }
}

/// The router over `controller`: a step it runs starts the fit, and every way out of the fit comes back home.
@MainActor
func assemble(
  controller: AppController, readHome: @escaping @MainActor () -> HomeState,
  showHome: @escaping @MainActor (HomeState) -> Void, hideHome: @escaping @MainActor () -> Void,
  bringToFront: @escaping @MainActor () -> Void
) -> AppRouter {
  let router = AppRouter(
    readHome: readHome, showHome: showHome, hideHome: hideHome,
    startStep: { [weak controller] in controller?.start(display: $0, at: $1) }, bringToFront: bringToFront)
  controller.onLeave = { [weak router] in router?.leave() }
  return router
}

/// The home screen's window on the built-in display, or the main one with none.
@MainActor
final class HomePresenter {
  private var window: HomeWindow?
  var run: (HomeStep) -> Void = { _ in }

  func show(_ state: HomeState) {
    window?.orderOut(nil)
    let card = HomeCard(
      state: state, run: { [weak self] in self?.run($0) }, quit: { NSApp.terminate(nil) },
      openSettings: {
        if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
          NSWorkspace.shared.open(url)
        }
      })
    let screen = NSScreen.screens.first(where: isBuiltIn) ?? NSScreen.main ?? NSScreen.screens[0]
    let made = HomeWindow.make(card, screen: screen.frame, visible: screen.visibleFrame)
    made.onKey = { [weak self] event in
      let action = homeKeyAction(
        keyCode: event.keyCode, characters: event.charactersIgnoringModifiers, content: state.content)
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
    NSApp.activate(ignoringOtherApps: true)
    made.makeKeyAndOrderFront(nil)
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
    let controller = AppController(seeds: seeds, handle: { contributorHandle(remembering: handle) })
    let presenter = presenter
    let router = assemble(
      controller: controller, readHome: { HomeState.read(seeds: seeds) }, showHome: { presenter.show($0) },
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
