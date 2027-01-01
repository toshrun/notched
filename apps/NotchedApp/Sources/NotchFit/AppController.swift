// The fit's course: ask for the handle, run the fit, save the seed, show the toast. Every way out of the fit (Home, Esc
// twice, a declined handle, a stage it cannot start at, a card's close or no display to show it on, a save) calls
// `onLeave`; nothing but Return in Review writes a file. Screen corners run alone (`FitSession.screenCornersAlone`) write
// the seed that already exists, with the notch as it was.
import AppKit
import Foundation
import NotchFitCore
import NotchedCore
import NotchedDesign
import NotchedMac
import NotchedOutline
import Rigging
import SwiftUI

/// Today as YYYY-MM-DD in the local calendar.
func today() -> String {
  let f = DateFormatter()
  f.locale = Locale(identifier: "en_US_POSIX")
  f.calendar = Calendar(identifier: .gregorian)
  f.dateFormat = "yyyy-MM-dd"
  return f.string(from: Date())
}

/// Where an edge card's window of `size` goes on a display whose frame is `screen` and whose frame below the menu bar is
/// `visible`: centred on the display, its top `CardWindow.menuBarGap` under the menu bar, where the outline would have
/// been.
@MainActor
public func edgeCardOrigin(size: CGSize, screen: CGRect, visible: CGRect) -> CGPoint {
  CGPoint(x: screen.midX - size.width / 2, y: visible.maxY - CardWindow.menuBarGap - size.height)
}

/// The card a fit pauses behind when the built-in display no longer suits it, or nil when the fit may go on: `fitted`
/// is the display the fit began on, and `verdict` what the screens say now. Only the built-in display's presence, notch
/// and mode count; another display coming or going never reaches here.
///
/// A notch fit needs a reported notch, so `.noNotch` and `.holeStated` pause it. A hole fit (`holeOnly`) begins on a
/// display that reports no rectangle, where those two are its normal state: it goes on while the display's key and
/// geometry are the ones it began with, and pauses when either changes.
func fitPause(verdict: DisplayVerdict, fitted: DisplayFacts, holeOnly: Bool = false) -> EdgeCase? {
  if case .noBuiltInDisplay = verdict { return EdgeCase.noBuiltInDisplay.pausingFit() }
  if holeOnly {
    switch verdict {
    case .ready(let now), .noNotch(let now), .holeStated(let now), .scaled(let now):
      return now.key == fitted.key && now.geometry == fitted.geometry ? nil : EdgeCase.scaled.pausingFit()
    case .noBuiltInDisplay: return nil
    }
  }
  switch verdict {
  case .ready(let now):
    return now.key == fitted.key && now.geometry == fitted.geometry ? nil : EdgeCase.scaled.pausingFit()
  case .scaled: return EdgeCase.scaled.pausingFit()
  case .noBuiltInDisplay: return EdgeCase.noBuiltInDisplay.pausingFit()
  case .noNotch, .holeStated: return EdgeCase.noNotch.pausingFit()
  }
}

/// A borderless card window: Esc closes it, and Return presses its filled button, which closes it unless `onReturn`
/// says otherwise.
final class CardWindow: NSWindow {
  var onClose: () -> Void = {}
  /// What Return does where the filled button is not Close; nil where it is.
  var onReturn: (() -> Void)?
  override var canBecomeKey: Bool { true }
  override func keyDown(with event: NSEvent) {
    switch event.keyCode {
    case 53: onClose()
    case 36, 76: (onReturn ?? onClose)()
    default: super.keyDown(with: event)
    }
  }

  /// The space between the menu bar and an edge card's top, as frames 05 and 06 hang the card.
  static let menuBarGap = RiggingNotched.Space.s3

  /// An edge card's window on a display whose frame is `screen` and whose frame below the menu bar is `visible`, made
  /// and placed, not shown: a clear window with no shadow, the card's own size, as no clear space round the card is
  /// needed: it casts no shadow and its ring lies inside its edge. It hangs centred on the display, its top `menuBarGap`
  /// under the menu bar.
  static func edge(_ card: some View, screen: CGRect, visible: CGRect) -> CardWindow {
    let hosting = NSHostingView(rootView: card)
    let size = hosting.fittingSize
    let window = CardWindow(
      contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.level = .floating
    window.isReleasedWhenClosed = false
    window.contentView = hosting
    window.setFrameOrigin(edgeCardOrigin(size: size, screen: screen, visible: visible))
    return window
  }
}

/// The toast's window, which may lie above other windows but never takes the keyboard.
final class ToastWindow: NSWindow {
  override var canBecomeKey: Bool { false }
}

/// The outline macOS reports for `display`, which gives a fit on it its screen corners, and its start when nothing is
/// published for the display: only when `seed`, the seed saved for the display, holds no fit to start from, as a
/// person's saved work starts the fit. Nil otherwise, or when the outline does not read; a fit's screen corners then
/// each start from a typical shape.
@MainActor
public func outlineStartingFit(
  of display: DisplayFacts, seed: Profile?,
  reading: (Profile) -> (fit: HandFit?, unreadableApart: Bool) = { HandFit.start(reading: $0) }
) -> ScreenOutline? {
  guard seed.flatMap({ reading($0).fit }) == nil,
    case .success(let read) = readScreenOutline(of: display)
  else { return nil }
  return read
}

/// The published profile of the panel nearest in size to the display with `key`: the smallest difference in panel
/// width plus height, and among equally near ones the most trusted (`mostTrusted(_:preferred:)`); nil when `profiles`
/// is empty.
func nearestPublished(_ profiles: [Profile], to key: ProfileKey) -> Profile? {
  func distance(_ p: Profile) -> Int {
    abs(p.key.panelWidth - key.panelWidth) + abs(p.key.panelHeight - key.panelHeight)
  }
  guard let nearest = profiles.map(distance).min() else { return nil }
  return mostTrusted(profiles.filter { distance($0) == nearest })
}

@MainActor
public final class AppController {
  private let seeds: URL
  /// The contributor's handle for a save, made from the fit display's model identifier when none is kept.
  private let handle: @MainActor (String) -> String
  /// Whether the windows are ordered in: false only in tests, which make them and drive them unseen.
  private let showsWindows: Bool
  /// How a saved seed is read back into a fit: `HandFit.start(reading:)`, which fits a model to a seed's contour and
  /// takes minutes in a debug build, so a test gives a quick one.
  private let reading: (Profile) -> (fit: HandFit?, unreadableApart: Bool)
  /// The published notch profiles a fit starts from when nothing is saved for its display.
  private let published: [Profile]
  /// The outline macOS reports for a display, or nil when it does not read; a test hands in its own.
  private let readOutline: @MainActor (DisplayFacts) -> ScreenOutline?
  /// Shows a file or folder in Finder; a test hands in its own so Finder is never asked.
  private let reveal: @MainActor (URL) -> Void
  private(set) var fit: FitWindowController?
  private(set) var card: CardWindow?
  private(set) var toast: ToastWindow?
  /// The timer that closes `toast` after its 15 s; at most one is pending, and it is `toast`'s.
  private(set) var dismiss: DispatchWorkItem?
  /// The Card menu's commands each card handed out, so one closing never takes another's.
  private var cardCommands = 0
  private var toastCommands = 0
  /// Reads the active displays; a test hands in its own.
  private let displays: @MainActor () -> [DisplayFacts]
  /// The centre the controller listens on: `.default` in the app, a test's own so no other test's post reaches it.
  private let notifications: NotificationCenter
  /// The observer of screen changes, present only while a fit is open.
  private(set) var screenObserver: NSObjectProtocol?
  /// Opens a URL; a test hands in its own so no Settings window opens.
  var openURL: @MainActor (URL) -> Void = { NSWorkspace.shared.open($0) }
  /// How many screen changes reached `displaysChanged`; a test reads it to see that a closed fit hears none.
  private(set) var screenChanges = 0
  /// The panel and mode the open fit was made for.
  private var fitDisplay: DisplayFacts?
  /// Whether the open fit is the hole fit alone (`beginHoleOnly`), which pauses by `fitPause`'s hole rules.
  private var fitIsHoleOnly = false
  /// Called once on every way out of the fit: Home, Esc twice, a stage the fit cannot start at, an edge card's close,
  /// and a save (once the seed is written and its toast is up). Nothing unsaved is written on the way
  /// out.
  public var onLeave: @MainActor () -> Void = {}
  /// The saved card's primary button asks for the Measure step; the card is closed first.
  public var onOpenMeasure: @MainActor () -> Void = {}

  /// - Parameters:
  ///   - seeds: the folder seeds and hole files are read from and saved in.
  ///   - handle: the contributor's handle for a save, given the fit display's model identifier when a fit starts.
  ///   - published: the published profiles a fit starts from when nothing is saved for its display.
  public convenience init(seeds: URL, handle: @escaping @MainActor (String) -> String, published: [Profile]) {
    self.init(seeds: seeds, handle: handle, showsWindows: true, published: published)
  }

  init(
    seeds: URL, handle: @escaping @MainActor (String) -> String, showsWindows: Bool,
    reading: @escaping (Profile) -> (fit: HandFit?, unreadableApart: Bool) = { HandFit.start(reading: $0) },
    published: [Profile] = [],
    readOutline: @escaping @MainActor (DisplayFacts) -> ScreenOutline? = { try? readScreenOutline(of: $0).get() },
    reveal: @escaping @MainActor (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) },
    displays: @escaping @MainActor () -> [DisplayFacts] = { activeDisplayFacts() },
    notifications: NotificationCenter = .default
  ) {
    self.seeds = seeds
    self.handle = handle
    self.showsWindows = showsWindows
    self.reading = reading
    // a hole profile states no notch to start from
    self.published = published.filter { $0.resolvedCutout.kind == .notch }
    self.readOutline = readOutline
    self.reveal = reveal
    self.displays = displays
    self.notifications = notifications
    // quitting leaves no toast and no timer
    notifications.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) {
      [weak self] _ in MainActor.assumeIsolated { self?.closeToast() }
    }
  }

  /// Leaves a step that saved nothing: an earlier save's toast, and its timer, go with it.
  private func leave() {
    closeToast()
    onLeave()
  }

  /// Starts the fit on `display`, a built-in display `DisplayVerdict` found ready, at `stage`: `.box` for the whole
  /// notch fit, `.screenCorners` for its screen corners alone (`FitSession.start(at:)`), `.place` for the hole fit alone,
  /// on a display that reports no rectangle (`DisplayVerdict.holeStated`, or `.noNotch` where the person says so). A stage the fit cannot start
  /// at opens nothing and leaves (`onLeave`), with nothing written.
  public func start(display: DisplayFacts, at stage: Stage = .box) {
    begin(display, at: stage)
  }

  // MARK: the fit

  private func begin(_ display: DisplayFacts, at stage: Stage) {
    // the corners are saved into the seed, so Screen corners alone has no file to change without one: back home, before
    // a handle is made
    if stage == .screenCorners, existingSeed(display.key, in: seeds) == nil {
      leave()
      return
    }
    let handle = handle(display.key.modelIdentifier)
    guard let notchPoints = display.fingerprint.reportedNotch, let toPanel = display.geometry.panelToPoints.inverse
    else {
      // no rectangle reported: only the hole fit runs, when it is asked for (`Stage.place`)
      if stage == .place, display.geometry.isNative {
        beginHoleOnly(display, handle: handle)
      } else {
        show(.noNotch)
      }
      return
    }
    let reported = toPanel.apply(notchPoints)
    let existing = existingSeed(display.key, in: seeds)
    let started = HandFit.start(
      panelWidth: display.key.panelWidth, panelHeight: display.key.panelHeight, reported: notchPoints,
      scale: display.geometry.scale)
    let read = existing.map(reading)
    // a saved seed is a person's work and starts the fit; without one, the published profile for the display; without
    // that, the outline macOS reports, when it reads; else the reported box with the corners and shoulders of the
    // nearest panel's published profile. The outline gives the screen corners whenever the seed holds no fit.
    let outline = read?.fit == nil ? readOutline(display) : nil
    let fromPublished = read?.fit == nil ? publishedStart(for: display.key) : nil
    let outlineFit =
      fromPublished == nil
      ? outline.map {
        HandFit.start(outline: $0, panelWidth: display.key.panelWidth, panelHeight: display.key.panelHeight)
      } : nil
    let box = read?.fit == nil && fromPublished == nil && outlineFit == nil ? boxStart(started, for: display.key) : nil
    let start = read?.fit ?? fromPublished?.fit ?? outlineFit ?? box?.fit ?? started
    // values another profile gave, never confirmed, are saved apart from fitted ones (`filledFitVersion`)
    let filledFrom: FilledSource? =
      if let nearest = box?.nearest {
        .nearestPanel(nearest)
      } else if read?.fit != nil, let existing, HandFit.wasSavedFilledIn(existing) {
        .savedFit
      } else {
        nil
      }
    // a hole fit starts from the hole file saved before, if any; it never starts from, or replaces, the seed
    let region = FitLayout(geometry: display.geometry).holeRegion
    let holeStart = existingHoleSeed(display.key, in: seeds).flatMap { HoleFit.start(from: $0, within: region) }
    // a seed saved from the outline keeps saying so when it is saved again
    let seedOutlineSource =
      read?.fit == nil
      ? nil
      : existing.flatMap {
        HandFit.outlineSource(
          of: $0, frame: (display.geometry.pointWidth, display.geometry.pointHeight),
          panelScale: display.geometry.panelScale)
      }
    var session = FitSession(
      reported: reported, start: start, replacesSeed: seedFileExists(display.key, in: seeds),
      seedUnread: read?.unreadableApart ?? false, startedFromSeed: read?.fit != nil, publishedStart: fromPublished?.id,
      filledFrom: filledFrom, outlineSource: seedOutlineSource ?? (outlineFit == nil ? nil : outline?.source),
      hole: holeStart
        ?? HoleFit.start(
          panelWidth: display.key.panelWidth, panelHeight: display.key.panelHeight, reportedDepth: reported.maxY,
          within: region),
      replacesHoleFile: holeSeedFileExists(display.key, in: seeds),
      screenOutline: outline.map { ScreenCornerOrigin.corners(of: $0) },
      savedCorners: savedScreenCorners(seed: existing, holeFile: existingHoleSeed(display.key, in: seeds)))
    // a stage the session cannot start at, such as Screen corners on a screen whose every corner is square, opens no
    // fit: back home, nothing written
    guard session.start(at: stage) else {
      leave()
      return
    }
    let url = seedURL(display.key, in: seeds)
    let holeURL = holeSeedURL(display.key, in: seeds)
    let g = display.geometry
    let context = ReviewContext(
      display:
        "\(display.name) · \(display.key.modelIdentifier) · \(Int(g.pointWidth)) × \(Int(g.pointHeight)) pt (default size)",
      seedPath: (url.path as NSString).abbreviatingWithTildeInPath,
      previousName: previousURL(of: url).lastPathComponent,
      holePath: (holeURL.path as NSString).abbreviatingWithTildeInPath,
      holePreviousName: previousURL(of: holeURL).lastPathComponent)
    let controller = FitWindowController(display: display, model: FitModel(session: session, review: context))
    controller.onSave = { [weak self] session in self?.save(session, display: display, handle: handle) }
    controller.onClose = { [weak self] in self?.leaveFit() }
    controller.onReveal = { [weak self] in self?.revealSeed(of: display.key) }
    fit = controller
    fitDisplay = display
    watchScreens()
    if showsWindows { controller.show() }
  }

  /// The most trusted published profile for the display with `key` and the fit it describes; nil when none is
  /// published for it or its fit does not read.
  private func publishedStart(for key: ProfileKey) -> (id: String, fit: HandFit)? {
    guard let profile = mostTrusted(published, for: key), let fit = reading(profile).fit else { return nil }
    return (profile.id, fit)
  }

  /// `box`, the box macOS reports, with the lower corners, shoulders and corner shape of the published profile of the
  /// panel nearest the display with `key` (`nearestPublished`), and that profile's id; `box` as it is, and no id, when
  /// nothing is published or that profile's fit does not read.
  private func boxStart(_ box: HandFit, for key: ProfileKey) -> (fit: HandFit, nearest: String?) {
    guard let nearest = nearestPublished(published, to: key), let fit = reading(nearest).fit else { return (box, nil) }
    return (box.takingCornersAndShoulders(of: fit), nearest.id)
  }

  /// Shows the display's seed in Finder when one is saved, else the seeds folder; writes nothing.
  private func revealSeed(of key: ProfileKey) {
    reveal(seedFileExists(key, in: seeds) ? seedURL(key, in: seeds) : seeds)
  }

  /// Starts the hole fit alone, on a display macOS reports no rectangle for: from the hole file saved before, if any,
  /// else a circle centred near the top. It never reads or replaces the display's seed.
  private func beginHoleOnly(_ display: DisplayFacts, handle: String) {
    let region = FitLayout(geometry: display.geometry).holeRegion
    let hole =
      existingHoleSeed(display.key, in: seeds).flatMap { HoleFit.start(from: $0, within: region) }
      ?? HoleFit.startWithoutRectangle(
        panelWidth: display.key.panelWidth, panelHeight: display.key.panelHeight, within: region)
    let session = FitSession(holeOnly: hole, replacesHoleFile: holeSeedFileExists(display.key, in: seeds))
    let holeURL = holeSeedURL(display.key, in: seeds)
    let g = display.geometry
    let context = ReviewContext(
      display:
        "\(display.name) · \(display.key.modelIdentifier) · \(Int(g.pointWidth)) × \(Int(g.pointHeight)) pt (default size)",
      seedPath: (seedURL(display.key, in: seeds).path as NSString).abbreviatingWithTildeInPath,
      previousName: previousURL(of: seedURL(display.key, in: seeds)).lastPathComponent,
      holePath: (holeURL.path as NSString).abbreviatingWithTildeInPath,
      holePreviousName: previousURL(of: holeURL).lastPathComponent)
    let controller = FitWindowController(display: display, model: FitModel(session: session, review: context))
    controller.onSave = { [weak self] session in self?.save(session, display: display, handle: handle) }
    controller.onClose = { [weak self] in self?.leaveFit() }
    fit = controller
    fitDisplay = display
    fitIsHoleOnly = true
    watchScreens()
    if showsWindows { controller.show() }
  }

  /// Closes the fit with nothing saved and leaves.
  private func leaveFit() {
    closeFit()
    leave()
  }

  private func closeFit() {
    fit?.close()
    fit = nil
    fitDisplay = nil
    fitIsHoleOnly = false
    if let token = screenObserver { notifications.removeObserver(token) }
    screenObserver = nil
  }

  private func watchScreens() {
    guard screenObserver == nil else { return }
    screenObserver = notifications.addObserver(
      forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
    ) { [weak self] _ in
      MainActor.assumeIsolated { self?.displaysChanged() }
    }
  }

  /// Reacts to a change of the screens while a fit is open: the built-in display's mode or presence pauses the fit
  /// behind a card that says so, keeping every value set; the display back at the fit's own mode goes on from the same
  /// stage. An external display coming or going changes nothing.
  func displaysChanged() {
    screenChanges += 1
    guard let controller = fit, let fitted = fitDisplay else { return }
    let edge = fitPause(
      verdict: DisplayVerdict(displays: displays()), fitted: fitted, holeOnly: fitIsHoleOnly)
    switch (edge, controller.isPaused) {
    case (let edge?, false):
      controller.pause()
      showPauseCard(edge)
    case (let edge?, true):
      // another reason while paused: the card follows it
      closePauseCard()
      showPauseCard(edge)
    case (nil, true):
      closePauseCard()
      controller.resume()
    case (nil, false):
      break
    }
  }

  private func closePauseCard() {
    CardCommands.shared.clear(token: cardCommands)
    card?.orderOut(nil)
    card = nil
  }

  /// The card of a paused fit. With no screen to hang it on (a closed lid) the fit waits without one.
  private func showPauseCard(_ edge: EdgeCase) {
    guard let screen = NSScreen.screens.first(where: { builtIn($0) }) ?? NSScreen.main ?? NSScreen.screens.first else {
      return
    }
    let view = EdgeCaseCard(
      edge: edge,
      openSettings: { [weak self] in self?.openDisplaySettings() },
      close: { [weak self] in self?.closeCard() })
    let window = CardWindow.edge(view, screen: screen.frame, visible: screen.visibleFrame)
    window.onClose = { [weak self] in self?.closeCard() }
    if edge.returnAction == .openSettings { window.onReturn = { [weak self] in self?.openDisplaySettings() } }
    card = window
    cardCommands = CardCommands.shared.set(
      openDisplaySettings: edge.opensDisplaySettings ? { [weak self] in self?.openDisplaySettings() } : nil,
      dismiss: { [weak self] in self?.closeCard() })
    guard showsWindows else { return }
    window.makeKeyAndOrderFront(nil)
  }

  private func save(_ session: FitSession, display: DisplayFacts, handle: String) {
    do {
      let profile: Profile
      if session.screenCornersAlone {
        // the seed as it is on disk now, with only its corners changed
        guard let seed = existingSeed(display.key, in: seeds) else {
          throw NotchedError(.profile, "there is no seed to save the screen corners into")
        }
        profile = try session.profile(replacingCornersOf: seed, date: today(), contributor: handle)
      } else {
        profile = try session.profile(
          key: display.key, fingerprint: display.fingerprint, date: today(), contributor: handle)
      }
      let report = try validateProfile(bytes: try profile.fileBytes())
      guard report.ok else {
        throw NotchedError(
          .profile, "the fit does not make a valid seed: " + report.problems.prefix(3).joined(separator: "; "))
      }
      // a hole fit goes to its own file: it never writes or replaces the display's seed
      let isHole = session.kind == .hole
      let url = isHole ? try saveHoleSeed(profile, in: seeds) : try saveSeed(profile, in: seeds)
      closeFit()
      let corners = savedScreenCornersNote(in: profile)?.set ?? 0
      let toast: SavedToast
      if session.screenCornersAlone {
        toast = SavedToast(
          model: display.key.modelIdentifier, width: Int(session.fit.width), depth: Int(session.fit.depth),
          corners: corners, cornersAlone: true)
      } else if isHole {
        toast = SavedToast(
          model: display.key.modelIdentifier, width: Int(session.hole.width), depth: Int(session.hole.height),
          hole: true, corners: corners)
      } else {
        toast = SavedToast(
          model: display.key.modelIdentifier, width: Int(session.fit.width), depth: Int(session.fit.depth),
          corners: corners)
      }
      showToast(toast, file: url, display: display)
      onLeave()
    } catch {
      closeFit()
      show(
        EdgeCase(
          title: "Could not save the seed", tag: "Not saved", body: "\(error)",
          note: "Nothing was written. The card closes on ⏎ or esc.", opensDisplaySettings: false))
    }
  }

  // MARK: cards

  private func show(_ edge: EdgeCase) {
    let view = EdgeCaseCard(
      edge: edge,
      openSettings: { [weak self] in self?.openDisplaySettingsAndClose() },
      close: { [weak self] in self?.closeCard() })
    guard let screen = NSScreen.screens.first(where: { builtIn($0) }) ?? NSScreen.main ?? NSScreen.screens.first else {
      leave()
      return
    }
    // under the notch, below the menu bar, where the outline would have been
    let window = CardWindow.edge(view, screen: screen.frame, visible: screen.visibleFrame)
    window.onClose = { [weak self] in self?.closeCard() }
    if edge.returnAction == .openSettings { window.onReturn = { [weak self] in self?.openDisplaySettingsAndClose() } }
    card = window
    cardCommands = CardCommands.shared.set(
      openDisplaySettings: edge.opensDisplaySettings ? { [weak self] in self?.openDisplaySettingsAndClose() } : nil,
      dismiss: { [weak self] in self?.closeCard() })
    guard showsWindows else { return }
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
  }

  /// Opens Displays settings, then closes the edge card and leaves.
  func openDisplaySettingsAndClose() {
    openDisplaySettings()
    closeCard()
  }

  /// Opens Displays settings and leaves the card, and a paused fit behind it, as they are.
  func openDisplaySettings() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.Displays-Settings.extension") {
      openURL(url)
    }
  }

  /// Closes the edge card and leaves.
  func closeCard() {
    closeFit()
    CardCommands.shared.clear(token: cardCommands)
    card?.orderOut(nil)
    card = nil
    leave()
  }

  private func builtIn(_ screen: NSScreen) -> Bool {
    guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value else {
      return false
    }
    return CGDisplayIsBuiltin(id) != 0
  }

  private func showToast(_ content: SavedToast, file: URL, display: DisplayFacts) {
    // the earlier toast and its timer go first: one toast is up, the newest, and its timer is its own
    closeToast()
    let openMeasure: () -> Void = { [weak self] in
      self?.closeToast()
      self?.onOpenMeasure()
    }
    let showInFinder: () -> Void = { [weak self] in
      NSWorkspace.shared.activateFileViewerSelecting([file])
      self?.closeToast()
    }
    let view = ToastCard(
      toast: content, openMeasure: openMeasure, showInFinder: showInFinder, close: { [weak self] in self?.closeToast() }
    )
    // the toast never takes the keyboard, so its buttons are also in the Card menu while it is up
    toastCommands = CardCommands.shared.set(
      showInFinder: showInFinder, openMeasure: content.hole ? nil : openMeasure,
      dismiss: { [weak self] in self?.closeToast() })
    let hosting = NSHostingView(rootView: view.padding(20))
    let size = hosting.fittingSize
    let window = ToastWindow(
      contentRect: CGRect(origin: .zero, size: size), styleMask: .borderless, backing: .buffered, defer: false)
    window.isOpaque = false
    window.backgroundColor = .clear
    window.hasShadow = false
    window.level = .floating
    window.isReleasedWhenClosed = false
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    window.contentView = hosting
    guard let screen = NSScreen.screens.first(where: { builtIn($0) }) ?? NSScreen.main ?? NSScreen.screens.first else {
      return
    }
    // the card's own edge sits 12 pt in from the visible frame's corner: the view's 20 pt of clear space, less the 8 pt
    // the window reaches past that corner. No shadow is drawn; the clear space only places the card.
    window.setFrameOrigin(
      CGPoint(x: screen.visibleFrame.maxX - size.width + 8, y: screen.visibleFrame.minY - 8))
    toast = window
    if showsWindows { window.orderFrontRegardless() }
    let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.closeToast() } }
    dismiss = work
    DispatchQueue.main.asyncAfter(deadline: .now() + 15, execute: work)
  }

  /// Closes the toast alone: the fit was left when the seed was saved.
  func closeToast() {
    CardCommands.shared.clear(token: toastCommands)
    dismiss?.cancel()
    dismiss = nil
    toast?.orderOut(nil)
    toast = nil
  }
}
