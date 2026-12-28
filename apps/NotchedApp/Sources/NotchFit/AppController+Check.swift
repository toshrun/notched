// The edge check's course: the display, the profile, the line, the marks, the record. Every way out of it (Esc twice, a
// card's close, a declined handle, a display change, a save once its result is closed) calls `onLeave`; nothing but
// Return in the summary writes a file, and a line that is not for judging writes none.
import AppKit
import Foundation
import NotchFitCore
import NotchedCore
import NotchedMac
import NotchedProfiles

extension AppController {
  /// Opens the check with `options`, or the card that says why it cannot run, on the built-in display. A card writes
  /// nothing; closing it leaves.
  public func startCheck(_ options: CheckOptions) {
    guard let display = readDisplays().first(where: \.isBuiltIn) else { return show(.noBuiltInDisplay) }
    // a record names the OS build, and a build that cannot be read has no honest stand-in; a glow check saves no record
    let build = kernelOSBuild()
    if options.style.forJudging && build == nil { return show(.checkNoOSBuild) }
    let profile: Profile
    do {
      let folders = (options.profiles.map { [expand($0)] } ?? []) + [seeds.path]
      guard
        let chosen = try chooseCheckProfile(
          for: display.key, displayHasNotch: display.fingerprint.reportedNotch != nil, reference: options.profile,
          folders: folders, published: BundledProfiles.all)
      else { return show(.checkNoProfile(display.key)) }
      profile = chosen
    } catch {
      return show(.checkProblem((error as? NotchedError)?.message ?? "\(error)"))
    }
    let g = display.geometry
    let mode = DisplayMode(width: g.framebufferWidth, height: g.framebufferHeight)
    if let problem = edgeLineModeProblem(for: mode, profile: profile) { return show(.checkScaled(problem.message)) }
    let image: EdgeLineImage
    do {
      image = options.style == .crisp ? try edgeLine(profile, mode: mode) : try edgeLineGlow(profile, mode: mode)
    } catch {
      return show(.checkProblem((error as? NotchedError)?.message ?? "\(error)"))
    }
    // a glow check saves nothing, so it asks for no handle
    var who = ""
    if options.style.forJudging {
      guard let asked = handle() else { return onLeave() }
      who = asked
      // the prompt is modal and the mode may have changed under it: the line drawn above belongs to the old mode
      guard readDisplays().first(where: \.isBuiltIn)?.geometry == display.geometry else { return onLeave() }
    }
    let folder = options.checks.map { URL(fileURLWithPath: expand($0), isDirectory: true) } ?? checks
    let model = CheckModel(
      profile: profile, image: image,
      displayLine:
        "\(display.name) · \(display.key.modelIdentifier) · mode \(mode) (the panel's own) · macOS build \(build ?? "unknown")",
      checksPath: (folder.path as NSString).abbreviatingWithTildeInPath)
    let controller = CheckWindowController(display: display, model: model)
    controller.onSave = { [weak self] marking in
      self?.saveCheck(marking, model: model, display: display, build: build ?? "", handle: who, folder: folder)
    }
    controller.onClose = { [weak self] in self?.leaveCheck() }
    checking = controller
    if showsWindows { controller.show() }
  }

  /// A link whose options cannot be read: a card names the problem and nothing is drawn or written.
  public func refuseCheck(_ message: String) {
    show(.checkProblem(message))
  }

  /// The displays changed. A check whose built-in display is no longer the one it drew on, or no longer at the mode it
  /// drew for, stops with nothing saved: its line is the old mode's, and a record would name a mode nobody judged.
  public func checkDisplaysChanged() {
    guard let running = checking else { return }
    if readDisplays().first(where: \.isBuiltIn)?.geometry != running.display.geometry { leaveCheck() }
  }

  /// Closes the check with nothing saved, and leaves.
  func leaveCheck() {
    checking?.close()
    checking = nil
    onLeave()
  }

  /// Builds the record from the marks and writes it; the model shows where, or why not. The profile is only read. A
  /// display that changed since the check began stops it instead: the marks belong to the old mode.
  private func saveCheck(
    _ marking: CheckMarking, model: CheckModel, display: DisplayFacts, build: String, handle: String, folder: URL
  ) {
    guard readDisplays().first(where: \.isBuiltIn)?.geometry == display.geometry else { return leaveCheck() }
    let g = display.geometry
    do {
      let record = try marking.record(
        of: model.profile,
        mode: VisualCheck.Mode(
          framebufferWidth: g.framebufferWidth, framebufferHeight: g.framebufferHeight, native: g.isNative,
          scale: g.scale), osBuild: build, handle: handle, date: date(), style: model.style)
      let url = try saveCheckRecord(record, in: folder)
      model.result = .saved(path: (url.path as NSString).abbreviatingWithTildeInPath)
    } catch {
      model.result = .failed(reason: (error as? NotchedError)?.message ?? "\(error)")
    }
  }

  private func expand(_ path: String) -> String { (path as NSString).expandingTildeInPath }
}

extension EdgeCase {
  /// No profile for this display among the published ones and the folders.
  static func checkNoProfile(_ key: ProfileKey) -> EdgeCase {
    EdgeCase(
      title: "No profile to check", tag: "No profile",
      body:
        "No published profile or seed is for \(key.modelIdentifier), panel \(key.panelWidth)×\(key.panelHeight), so there is no outline to draw.",
      note: "Fit the outline from the home screen first. Nothing was drawn and nothing was saved.",
      opensDisplaySettings: false)
  }

  /// A scaled mode: `message` names it and the mode to choose.
  static func checkScaled(_ message: String) -> EdgeCase {
    EdgeCase(
      title: "Switch to the default size", tag: "Scaled display mode", body: message,
      note:
        "A scaled mode resamples the panel's edge, so a one-pixel line cannot be judged. No line was drawn and nothing was saved.",
      opensDisplaySettings: true)
  }

  /// The check cannot run for a reason that is in `message`: a profile that is not the display's, a bad link.
  static func checkProblem(_ message: String) -> EdgeCase {
    EdgeCase(
      title: "The edge check cannot run", tag: "Not run", body: message,
      note: "Nothing was drawn and nothing was saved.", opensDisplaySettings: false)
  }

  /// A record names the OS build, and this Mac gives none.
  static let checkNoOSBuild = EdgeCase(
    title: "The OS build cannot be read", tag: "Not run",
    body: "A record names the macOS build it was made on, and this Mac does not report one.",
    note: "Nothing was drawn and nothing was saved. A glow check needs no build, and saves nothing.",
    opensDisplaySettings: false)
}
