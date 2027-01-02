// Where the app is: home, or a step it runs. A step's every way out comes back home, read again, so what the step saved
// shows there; a notch fit started from Measure opens Measure again. `notched://fit` runs the notch fit from home.
import AppKit
import Foundation
import NotchFit
import NotchFitCore
import NotchedCore
import NotchedMac
import NotchedMeasure
import NotchedProfiles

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

/// How the home screen shows: in front, the app brought forward and the card taking the keyboard, or in place, where
/// the card it replaces was, the app neither brought forward nor given the keyboard.
enum HomePlacement: Equatable {
  case front
  case inPlace
}

/// What the Results screen needs of the world: the files read for a display, the card drawn, Finder, and the removal.
/// Each stands in for an effect, so a test replaces it.
struct ResultsPorts {
  /// The files saved for the display `key` of the Mac named `name`.
  var read: @MainActor (_ name: String, _ key: ProfileKey) -> ResultsState = { name, key in
    ResultsState(name: name, key: key, rows: [], removal: [])
  }
  var show: @MainActor (ResultsState) -> Void = { _ in }
  /// Selects the files in Finder.
  var reveal: @MainActor ([URL]) -> Void = { _ in }
  /// Removes the files; the failures, one line each, empty when every one went.
  var remove: @MainActor ([URL]) -> [String] = { _ in [] }
}

@MainActor
final class AppRouter {
  enum Screen: Equatable {
    /// Before the home screen first shows: a link waits for it.
    case launching
    case home(HomeState)
    case step(HomeStep)
    /// The files saved for the display, and whether Start over asks.
    case results(ResultsState)
  }

  private(set) var screen = Screen.launching
  private let readHome: @MainActor () -> HomeState
  private let showHome: @MainActor (HomeState, HomePlacement) -> Void
  private let hideHome: @MainActor () -> Void
  private let startStep: @MainActor (DisplayFacts, Stage) -> Void
  private let bringToFront: @MainActor () -> Void
  private let startMeasure: @MainActor (Bool) -> Void
  private let results: ResultsPorts
  /// `notched://fit` came before the home screen showed.
  private var fitRequested = false
  /// The display the last step ran on, which Fit notch from Measure fits.
  private var stepDisplay: DisplayFacts?
  /// Whether the fit running was started from Measure, so leaving it opens Measure again instead of home.
  private var fitReturnsToMeasure = false

  /// - Parameters:
  ///   - readHome: the home screen for this Mac now.
  ///   - showHome: draws it, in front or in place.
  ///   - hideHome: takes it away while a step runs.
  ///   - startStep: starts the fit on a display at a stage.
  ///   - bringToFront: puts the app in front of other apps, as a link asks.
  ///   - startMeasure: opens Measure, carrying on the saved session when asked.
  ///   - results: reads, draws, reveals and removes what the Results screen shows.
  init(
    readHome: @escaping @MainActor () -> HomeState, showHome: @escaping @MainActor (HomeState, HomePlacement) -> Void,
    hideHome: @escaping @MainActor () -> Void, startStep: @escaping @MainActor (DisplayFacts, Stage) -> Void,
    bringToFront: @escaping @MainActor () -> Void, startMeasure: @escaping @MainActor (Bool) -> Void = { _ in },
    results: ResultsPorts = ResultsPorts()
  ) {
    self.startMeasure = startMeasure
    self.results = results
    self.readHome = readHome
    self.showHome = showHome
    self.hideHome = hideHome
    self.startStep = startStep
    self.bringToFront = bringToFront
  }

  /// Shows the home screen, then the notch fit if a link asked for it on the way.
  func launch() {
    refreshHome(.front)
    if fitRequested {
      fitRequested = false
      run(.notchOutline)
    }
  }

  /// Runs `step` from a home screen whose steps show; anything else is ignored.
  func run(_ step: HomeStep) {
    guard case .home(let state) = screen, case .steps(let display, let rows) = state.content else { return }
    if step == .results {
      openResults(of: state.name, display)
      return
    }
    screen = .step(step)
    stepDisplay = display
    hideHome()
    if let stage = step.stage {
      startStep(display, stage)
    } else {
      startMeasure(rows.first { $0.step == step }?.resumes ?? false)
    }
  }

  /// Shows the files saved for `display`, read now, in place of the home screen.
  private func openResults(of name: String, _ display: DisplayFacts) {
    let state = results.read(name, display.key)
    screen = .results(state)
    hideHome()
    results.show(state)
  }

  /// Leaves the Results screen for the home screen, read again.
  func closeResults() {
    guard case .results = screen else { return }
    refreshHome(.front)
  }

  /// Selects the files of the Results screen in Finder; with none, nothing.
  func reveal() {
    guard case .results(let state) = screen, !state.rows.isEmpty else { return }
    results.reveal(state.files)
  }

  /// Start over: the first call asks, on the card, what it removes and keeps; the next removes it and comes home read
  /// again. A removal that fails in part stays on the Results screen, read again, and says which file and why.
  func startOver() {
    guard case .results(let state) = screen, state.canStartOver else { return }
    guard state.asking else { return showResults(state.asking(true)) }
    let failures = results.remove(state.removal)
    guard failures.isEmpty else {
      var again = results.read(state.name, state.key)
      again.notice = "Not removed: " + failures.joined(separator: " ")
      return showResults(again)
    }
    refreshHome(.front)
  }

  /// Start over's question answered no: the files stay, and the list shows again.
  func keepFiles() {
    guard case .results(let state) = screen, state.asking else { return }
    showResults(state.asking(false))
  }

  private func showResults(_ state: ResultsState) {
    screen = .results(state)
    results.show(state)
  }

  /// Runs the hole fit from a home screen whose blocked card offers it; anything else is ignored.
  func fitHole() {
    guard case .home(let state) = screen, let display = state.holeFit else { return }
    screen = .step(.notchOutline)
    stepDisplay = display
    hideHome()
    startStep(display, .place)
  }

  /// Fit notch from Measure, whose window is already gone: the notch fit starts on the display Measure ran on, and
  /// leaving it, saved or not, opens Measure again (`leave()`). Anything but Measure running is ignored.
  func fitFromMeasure() {
    guard case .step(.measure) = screen, let display = stepDisplay, let stage = HomeStep.notchOutline.stage else {
      return
    }
    screen = .step(.notchOutline)
    fitReturnsToMeasure = true
    startStep(display, stage)
  }

  /// A step was left, saved or not: home, read again; a fit started from Measure opens Measure again instead.
  func leave() {
    guard case .step = screen else { return }
    if fitReturnsToMeasure {
      fitReturnsToMeasure = false
      screen = .step(.measure)
      startMeasure(false)
      return
    }
    refreshHome(.front)
  }

  /// The displays changed: a home screen showing is read again, so opening the lid or switching to the default size
  /// shows the steps. It is drawn in place: a display plugged in, a wake, or a new resolution never takes the keyboard
  /// from the app in front, where Esc would then quit Notched.
  func displaysChanged() {
    guard case .home = screen else { return }
    refreshHome(.inPlace)
  }

  /// Answers `url`: `notched://fit` brings the app to the front, then runs the notch fit from home, waits for home while
  /// launching, and leaves a step that runs as it is.
  func open(_ url: URL) {
    guard AppLink(url) == .fit else { return }
    bringToFront()
    switch screen {
    case .launching: fitRequested = true
    // `run` starts nothing unless home shows the steps
    case .home, .step, .results: run(.notchOutline)
    }
  }

  private func refreshHome(_ placement: HomePlacement) {
    let state = readHome()
    screen = .home(state)
    showHome(state, placement)
  }
}

/// The router over `controller` and `startMeasure`: a fit step starts the fit, Measure opens its window (carrying the saved
/// session on when asked, or when the saved card's button asks), and every way out of either comes back home.
@MainActor
func assemble(
  controller: AppController, startMeasure: @escaping @MainActor (Bool) -> Void,
  readHome: @escaping @MainActor () -> HomeState,
  showHome: @escaping @MainActor (HomeState, HomePlacement) -> Void, hideHome: @escaping @MainActor () -> Void,
  bringToFront: @escaping @MainActor () -> Void, results: ResultsPorts = ResultsPorts()
) -> AppRouter {
  let router = AppRouter(
    readHome: readHome, showHome: showHome, hideHome: hideHome,
    startStep: { [weak controller] in controller?.start(display: $0, at: $1) }, bringToFront: bringToFront,
    startMeasure: startMeasure, results: results)
  controller.onLeave = { [weak router] in router?.leave() }
  controller.onOpenMeasure = { [weak router] in router?.run(.measure) }
  return router
}

/// The home screen's window on the built-in display, or the main one with none.
@MainActor
final class HomePresenter {
  private var window: HomeWindow?
  var run: (HomeStep) -> Void = { _ in }
  var fitHole: () -> Void = {}
  /// Answers a key or button of the Results screen.
  var resultsAction: (ResultsKeyAction) -> Void = { _ in }

  /// Shows the Results screen on a new window, in place of whichever window shows now; the app is already in front.
  func showResults(_ state: ResultsState) {
    let card = ResultsCard(state: state, act: { [weak self] in self?.resultsAction($0) })
    guard let screen = NSScreen.screens.first(where: { isBuiltIn($0) }) ?? NSScreen.main ?? NSScreen.screens.first
    else {
      return
    }
    let made = HomeWindow.make(card, screen: screen.frame, visible: screen.visibleFrame)
    made.onKey = { [weak self] event in
      guard
        let action = resultsKeyAction(
          keyCode: event.keyCode, characters: event.charactersIgnoringModifiers, isRepeat: event.isARepeat,
          state: state)
      else { return false }
      self?.resultsAction(action)
      return true
    }
    let old = window
    window = made
    NSApp.activate(ignoringOtherApps: true)
    made.makeKeyAndOrderFront(nil)
    old?.orderOut(nil)
  }

  /// Shows `state` on a new window: in front, the app is activated and the window takes the keyboard; in place, the
  /// window takes the old one's place in the window order and is the app's key window, and the app stays where it is.
  func show(_ state: HomeState, _ placement: HomePlacement) {
    let old = window
    let openSettings = {
      if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
        NSWorkspace.shared.open(url)
      }
    }
    let card = HomeCard(
      state: state, run: { [weak self] in self?.run($0) }, quit: { NSApp.terminate(nil) }, openSettings: openSettings,
      fitHole: { [weak self] in self?.fitHole() })
    // with no display at all nothing is drawn; the next display change draws it
    guard let screen = NSScreen.screens.first(where: { isBuiltIn($0) }) ?? NSScreen.main ?? NSScreen.screens.first
    else {
      return
    }
    let made = HomeWindow.make(card, screen: screen.frame, visible: screen.visibleFrame)
    made.onKey = { [weak self] event in
      let action = homeKeyAction(for: event, content: state.content, fitsHole: state.holeFit != nil)
      switch action {
      case .run(let step):
        self?.run(step)
        return true
      case .fitHole:
        self?.fitHole()
        return true
      case .openSettings:
        openSettings()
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
  private var measure: MeasureStep?

  init(options: LaunchOptions) {
    self.options = options
  }

  func applicationWillFinishLaunching(_ notification: Notification) {
    let seeds = options.seeds ?? Self.defaultSeeds()
    let handle = options.handle
    let controller = AppController(
      seeds: seeds, handle: { contributorHandle(remembering: handle, modelIdentifier: $0) },
      published: BundledProfiles.all)
    let presenter = presenter
    let measure = MeasureStep(macName: BundledCatalogue.catalogue?.model(hardwareModel())?.name)
    let router = assemble(
      controller: controller, startMeasure: { [weak measure] in measure?.show(resume: $0) },
      readHome: { HomeState.read(seeds: seeds) },
      showHome: { presenter.show($0, $1) },
      hideHome: { presenter.hide() }, bringToFront: { NSApp.activate(ignoringOtherApps: true) },
      results: ResultsPorts(
        read: { ResultsState.read(name: $0, key: $1, seeds: seeds) }, show: { presenter.showResults($0) },
        reveal: { NSWorkspace.shared.activateFileViewerSelecting($0) }, remove: { ResultsState.remove($0) }))
    measure.onLeave = { [weak router] in router?.leave() }
    measure.onFitNotch = { [weak router] in router?.fitFromMeasure() }
    presenter.run = { [weak router] in router?.run($0) }
    self.measure = measure
    presenter.fitHole = { [weak router] in router?.fitHole() }
    presenter.resultsAction = { [weak router] action in
      switch action {
      case .home: router?.closeResults()
      case .reveal: router?.reveal()
      case .startOver: router?.startOver()
      case .keep: router?.keepFiles()
      }
    }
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
