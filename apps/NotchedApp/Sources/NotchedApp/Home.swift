// What the home screen shows: this Mac, the outline it has and how far it is trusted, and the steps it runs, each with
// when it was last done here. A value made from what was read; reading is `HomeState.read`, at the edge.
import Foundation
import NotchFit
import NotchFitCore
import NotchedCore
import NotchedMac
import NotchedMeasure
import NotchedProfiles

/// A step the home screen runs alone, and comes back to.
enum HomeStep: CaseIterable, Equatable, Sendable {
  case notchOutline, screenCorners, measure, results

  var title: String {
    switch self {
    case .notchOutline: "Notch outline"
    case .screenCorners: "Screen corners"
    case .measure: "Measure"
    case .results: "Results"
    }
  }

  /// What the step fits, under its title.
  var detail: String {
    switch self {
    case .notchOutline: "Box, corners and shoulders, then the screen corners. Saves a seed."
    case .screenCorners: "The four corners of the screen alone, then Review."
    case .measure: "Optional. Measure the outline with an observer's session, then read its report and inspect it."
    case .results: "What each saved file is good for. Reveal them in Finder, or start over."
    }
  }

  /// The words on its button: what it fits, so two buttons side by side do not read the same.
  var buttonTitle: String {
    switch self {
    case .notchOutline: "Fit outline"
    case .screenCorners: "Fit corners"
    case .measure: "Measure"
    case .results: "Results"
    }
  }

  /// What VoiceOver reads for its button: the step it runs.
  var buttonLabel: String {
    switch self {
    case .notchOutline, .screenCorners: "Fit \(title.lowercased())"
    case .measure, .results: title
    }
  }

  /// The key that runs it from the home screen, as the page's key table numbers the steps: 3 is the edge check's.
  var key: String {
    switch self {
    case .notchOutline: "1"
    case .screenCorners: "2"
    case .measure: "4"
    case .results: "5"
    }
  }

  /// Why Screen corners cannot run on a screen whose every corner macOS reports square: no corner to fit.
  static let noRoundedCorner = "Every screen corner is square: nothing to fit."

  /// Why Screen corners cannot run with no seed saved: the corners are saved into it.
  static let noSeed = "Fit the notch outline first: the screen corners are saved in its seed."

  /// Where the fit starts for it; nil for Measure and Results, which are no stage of the fit.
  var stage: Stage? {
    switch self {
    case .notchOutline: .box
    case .screenCorners: .screenCorners
    case .measure, .results: nil
    }
  }

  /// The words on the button of Measure when a session stopped before its last answer, and its label for VoiceOver.
  static let continueTitle = "Continue measuring"
}

/// A rung of the trust ladder, lit when the outline stands on it.
struct TrustRung: Equatable, Sendable {
  let status: ProfileStatus
  let lit: Bool
}

/// A step's row: the step, its state in words, the day it was last done here, when it was, and why it cannot run now,
/// when it cannot.
struct StepRow: Equatable, Sendable {
  let step: HomeStep
  let state: String
  /// YYYY-MM-DD, shown as the row's meta; nil when no file says.
  var date: String? = nil
  /// Why the step cannot run now, in one line: the row is dimmed with it, and its button and key do nothing. Nil when it
  /// can run.
  var unavailableReason: String? = nil
  /// What the row says of the step in place of its own words; nil to say them.
  var detail: String? = nil
  /// The step's button carries on a session that stopped before its last answer, in place of starting one.
  var resumes = false

  /// The words on the row's button, `title` for a step that starts.
  func buttonTitle(_ title: String) -> String { resumes ? HomeStep.continueTitle : title }
}

struct HomeState: Equatable, Sendable {
  /// Where this Mac's outline comes from.
  enum Source: Equatable, Sendable {
    /// A profile published with Notched, by its id. It wins over a seed only when more trusted than it (`measured` or
    /// better), as `Notch.builtIn` has it.
    case published(String)
    /// A seed saved on this Mac, with no published profile more trusted than it.
    case seed
    /// Neither: only the rectangle macOS reports.
    case neither
  }

  enum Content: Equatable, Sendable {
    /// The built-in display can be fitted: its steps.
    case steps(DisplayFacts, [StepRow])
    /// It cannot: why, and what to do, in place of the steps.
    case blocked(EdgeCase)

    /// Quitting is the one next step: the steps cannot run, and neither Displays settings nor opening the lid would
    /// bring them back, and the hole fit is not offered as the next one. Return then quits, as the x does.
    var quitIsTheNextStep: Bool {
      guard case .blocked(let edge) = self else { return false }
      return !edge.opensDisplaySettings && edge != .noBuiltInDisplay && edge != .holeStated
    }
  }

  /// This Mac's name: the catalogue's, or "This Mac" for a model it does not list.
  var name: String
  /// The model, the built-in display's name when there is one, and macOS.
  var detail: String
  /// Nil with no built-in display: there is no display to name an outline for.
  var source: Source?
  /// The rung of the trust ladder the outline stands on; nil with no built-in display.
  var trust: ProfileStatus?
  var content: Content
  /// The built-in display the hole fit can run on from the blocked card that offers it; nil when the card offers none.
  var holeFit: DisplayFacts?

  /// The trust ladder, reported to validated, the outline's rung lit; empty with no built-in display.
  var ladder: [TrustRung] {
    trust.map { trust in ProfileStatus.allCases.map { TrustRung(status: $0, lit: $0 == trust) } } ?? []
  }

  /// The source in words, under the Mac's line; a published profile's id is on its own line under it.
  var sourceLine: String {
    switch source {
    case .published: "Profile published with Notched"
    case .seed: "A seed saved on this Mac. It answers before a published hand fit."
    case .neither:
      // on these cards macOS reports no rectangle, so there is nothing it reports to name
      switch content {
      case .blocked(.noNotch), .blocked(.holeStated): "No profile or seed yet, and macOS reports no cut-out."
      default: "No profile or seed yet: only the rectangle macOS reports."
      }
    case nil: "No built-in display, so no outline to name."
    }
  }

  /// The published profile's id, when a published profile is the outline.
  var profileID: String? {
    if case .published(let id) = source { return id }
    return nil
  }

  /// - Parameters:
  ///   - verdict: whether the built-in display can be fitted.
  ///   - model: the Mac's model identifier, used when there is no built-in display to read it from.
  ///   - catalogue: the models Notched knows, for the Mac's name.
  ///   - macOS: the macOS version, in words.
  ///   - published: the profiles published with Notched.
  ///   - seed: the seed saved for the built-in display, if any.
  ///   - holeSeed: the hole fit saved for it, if any.
  ///   - screenCorners: the screen corners a fit on it starts from, as macOS reports them (`outlineStartingFit`); nil
  ///     when each starts from a typical shape.
  init(
    verdict: DisplayVerdict, model: String, catalogue: ModelCatalogue?, macOS: String, published: [Profile],
    seed: Profile?, holeSeed: Profile?, screenCorners: [ScreenCornerID: ScreenCornerOrigin]? = nil,
    measure: MeasureHistory = .none, results: Int = 0
  ) {
    let display = verdict.display
    holeFit = nil
    let model = display?.key.modelIdentifier ?? model
    name = catalogue?.model(model)?.name ?? "This Mac"
    var detailParts: [String] = [model]
    if let display { detailParts.append(display.name) }
    detailParts.append(macOS)
    detail = detailParts.joined(separator: " · ")
    if let display {
      let profile = mostTrusted(published, for: display.key)
      if let profile, seed.map({ profile.status > $0.status }) ?? true {
        source = .published(profile.id)
        trust = profile.status
      } else if let seed {
        source = .seed
        trust = seed.status
      } else {
        source = .neither
        trust = .reported
      }
    } else {
      source = nil
      trust = nil
    }
    switch verdict {
    case .ready(let display):
      let done = [seed, holeSeed].compactMap { $0.flatMap(notchFitDate(of:)) }.max()
      // the fit would start Screen corners on the first rounded corner, so with none it cannot
      let cornersCanStart = FitSession.hasRoundedScreenCorner(
        screenOutline: screenCorners, panelWidth: display.key.panelWidth, panelHeight: display.key.panelHeight)
      content = .steps(
        display,
        [
          done.map { StepRow(step: .notchOutline, state: "done", date: $0) }
            ?? StepRow(step: .notchOutline, state: "not done yet"),
          Self.cornersRow(
            saved: savedScreenCornersNote(in: seed ?? holeSeed),
            unavailableReason: !cornersCanStart ? HomeStep.noRoundedCorner : (seed == nil ? HomeStep.noSeed : nil)),
          Self.measureRow(measure),
          Self.resultsRow(files: results),
        ])
    case .noBuiltInDisplay: content = .blocked(.noBuiltInDisplay)
    case .noNotch(let display):
      content = .blocked(.noNotch)
      // the hole fit needs the panel's own size, as every fit does; a scaled display offers none
      holeFit = display.geometry.isNative ? display : nil
    case .holeStated(let display):
      content = .blocked(.holeStated)
      holeFit = display
    case .scaled: content = .blocked(.scaled)
    }
  }

  /// The Screen corners row: how many corners the saved file states, and the day they were saved.
  static func cornersRow(saved: SavedScreenCornersNote?, unavailableReason: String?) -> StepRow {
    guard let saved else {
      return StepRow(step: .screenCorners, state: "not set yet", unavailableReason: unavailableReason)
    }
    let state = saved.set == 0 ? "none set" : "\(saved.set) of 4 set"
    return StepRow(step: .screenCorners, state: state, date: saved.date, unavailableReason: unavailableReason)
  }

  /// Measure's row: optional until a session was run, then done on the day of the newest, or in progress when that one
  /// stopped before its last answer, with the button to go on.
  private static func measureRow(_ history: MeasureHistory) -> StepRow {
    if let saved = history.unfinished {
      return StepRow(
        step: .measure, state: "in progress", date: saved.date,
        detail: "A session stopped with \(saved.words). Go on from there.", resumes: true)
    }
    return StepRow(step: .measure, state: history.lastDate == nil ? "optional" : "done", date: history.lastDate)
  }

  /// Results' row: how many files are saved for this display, by their count in words.
  private static func resultsRow(files: Int) -> StepRow {
    StepRow(step: .results, state: files == 0 ? "no files yet" : files == 1 ? "1 file" : "\(files) files")
  }

  /// The home screen for this Mac now: its displays, the published profiles, the seeds in `seeds`, and the screen
  /// outline macOS reports.
  @MainActor
  static func read(seeds: URL) -> HomeState { read(displays: activeDisplayFacts(), seeds: seeds) }

  /// The home screen for `displays`: the verdict on them, with a stated hole read from the catalogue, then
  /// `read(verdict:seeds:...)`.
  @MainActor
  static func read(
    displays: [DisplayFacts], seeds: URL, model: String = hardwareModel(), macOS: String = macOSVersion(),
    published: [Profile] = BundledProfiles.all
  ) -> HomeState {
    let verdict = DisplayVerdict(
      displays: displays, statesHole: { BundledCatalogue.catalogue?.statesHole(for: $0.modelIdentifier) == true })
    let corners = verdict.display.flatMap { display in
      outlineStartingFit(of: display, seed: existingSeed(display.key, in: seeds)).map {
        ScreenCornerOrigin.corners(of: $0)
      }
    }
    return read(
      verdict: verdict, seeds: seeds, model: model, macOS: macOS, published: published, screenCorners: corners,
      measure: MeasureHistory.read())
  }

  /// The home screen for `verdict`, with the seed and hole fit read from `seeds`, and `screenCorners` the screen
  /// corners a fit starts from.
  static func read(
    verdict: DisplayVerdict, seeds: URL, model: String = hardwareModel(), macOS: String = macOSVersion(),
    published: [Profile] = BundledProfiles.all, screenCorners: [ScreenCornerID: ScreenCornerOrigin]? = nil,
    measure: MeasureHistory = .none
  ) -> HomeState {
    let key = verdict.display?.key
    return HomeState(
      verdict: verdict, model: model, catalogue: BundledCatalogue.catalogue, macOS: macOS, published: published,
      seed: key.flatMap { existingSeed($0, in: seeds) }, holeSeed: key.flatMap { existingHoleSeed($0, in: seeds) },
      screenCorners: screenCorners, measure: measure,
      results: key.map { ResultsState.read(name: "", key: $0, seeds: seeds).rows.count } ?? 0)
  }
}

extension DisplayVerdict {
  /// The built-in display, when one is active.
  var display: DisplayFacts? {
    switch self {
    case .ready(let d), .noNotch(let d), .holeStated(let d), .scaled(let d): d
    case .noBuiltInDisplay: nil
    }
  }
}

/// This Mac's macOS version, such as "macOS 26.2".
func macOSVersion() -> String {
  let v = ProcessInfo.processInfo.operatingSystemVersion
  return "macOS \(v.majorVersion).\(v.minorVersion)" + (v.patchVersion == 0 ? "" : ".\(v.patchVersion)")
}
