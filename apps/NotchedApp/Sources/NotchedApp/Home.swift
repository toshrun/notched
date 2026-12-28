// What the home screen shows: this Mac, the outline it has and how far it is trusted, and the steps it runs, each with
// when it was last done here. A value made from what was read; reading is `HomeState.read`, at the edge.
import Foundation
import NotchFit
import NotchFitCore
import NotchedCore
import NotchedMac
import NotchedProfiles

/// A step the home screen runs alone, and comes back to.
enum HomeStep: CaseIterable, Equatable, Sendable {
  case notchOutline, screenCorners, edgeCheck

  var title: String {
    switch self {
    case .notchOutline: "Notch outline"
    case .screenCorners: "Screen corners"
    case .edgeCheck: "Edge check"
    }
  }

  /// What the step fits, under its title.
  var detail: String {
    switch self {
    case .notchOutline: "Box, corners and shoulders, then the screen corners. Saves a seed."
    case .screenCorners: "The four corners of the screen alone, then Review."
    case .edgeCheck: "The profile's line over the whole screen, a verdict on each segment. Saves a record."
    }
  }

  /// The words on its button: what it fits, so two buttons side by side do not read the same.
  var buttonTitle: String {
    switch self {
    case .notchOutline: "Fit outline"
    case .screenCorners: "Fit corners"
    case .edgeCheck: "Check edge"
    }
  }

  /// What VoiceOver reads for its button: the step it runs.
  var buttonLabel: String { self == .edgeCheck ? "Check edge" : "Fit \(title.lowercased())" }

  /// The key that runs it from the home screen.
  var key: String {
    switch self {
    case .notchOutline: "1"
    case .screenCorners: "2"
    case .edgeCheck: "3"
    }
  }

  /// Why Screen corners cannot run on a screen whose every corner macOS reports square: no corner to fit.
  static let noRoundedCorner = "Every screen corner is square: nothing to fit."

  /// Why the edge check cannot run on a Mac with no profile: nothing to draw.
  static let noProfile = "No profile for this Mac yet: fit the outline first."

  /// Where the fit starts for it; nil for a step that is not the fit.
  var stage: Stage? {
    switch self {
    case .notchOutline: .box
    case .screenCorners: .screenCorners
    case .edgeCheck: nil
    }
  }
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
    /// bring them back. Return then quits, as the x does.
    var quitIsTheNextStep: Bool {
      guard case .blocked(let edge) = self else { return false }
      return !edge.opensDisplaySettings && edge != .noBuiltInDisplay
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

  /// The trust ladder, reported to validated, the outline's rung lit; empty with no built-in display.
  var ladder: [TrustRung] {
    trust.map { trust in ProfileStatus.allCases.map { TrustRung(status: $0, lit: $0 == trust) } } ?? []
  }

  /// The source in words, under the Mac's line; a published profile's id is on its own line under it.
  var sourceLine: String {
    switch source {
    case .published: "Profile published with Notched"
    case .seed: "A seed saved on this Mac. It answers before a published hand fit."
    case .neither: "No profile or seed yet: only the rectangle macOS reports."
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
  ///   - lastCheck: the date of the newest edge check record made on this display; nil when none.
  init(
    verdict: DisplayVerdict, model: String, catalogue: ModelCatalogue?, macOS: String, published: [Profile],
    seed: Profile?, holeSeed: Profile?, screenCorners: [ScreenCornerID: ScreenCornerOrigin]? = nil,
    lastCheck: String? = nil
  ) {
    let display = verdict.display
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
      let done = [seed, holeSeed].compactMap { $0?.measurements.map(\.date).max() }.max()
      // the fit would start Screen corners on the first rounded corner, so with none it cannot
      let cornersCanStart = FitSession.hasRoundedScreenCorner(
        screenOutline: screenCorners, panelWidth: display.key.panelWidth, panelHeight: display.key.panelHeight)
      content = .steps(
        display,
        [
          done.map { StepRow(step: .notchOutline, state: "done", date: $0) }
            ?? StepRow(step: .notchOutline, state: "not done yet"),
          // no file holds screen corners yet, so there is no date to show for them
          StepRow(
            step: .screenCorners, state: "not saved yet",
            unavailableReason: cornersCanStart ? nil : HomeStep.noRoundedCorner),
          // the line is drawn from the outline this screen shows, so with only the reported rectangle there is none
          StepRow(
            step: .edgeCheck, state: lastCheck == nil ? "not done yet" : "done", date: lastCheck,
            unavailableReason: source == .neither ? HomeStep.noProfile : nil),
        ])
    case .noBuiltInDisplay: content = .blocked(.noBuiltInDisplay)
    case .noNotch: content = .blocked(.noNotch)
    case .scaled: content = .blocked(.scaled)
    }
  }

  /// The home screen for this Mac now: its displays, the published profiles, the seeds in `seeds`, and the screen
  /// outline macOS reports.
  @MainActor
  static func read(seeds: URL, checks: URL? = nil) -> HomeState {
    let verdict = DisplayVerdict(displays: activeDisplayFacts())
    let corners = verdict.display.flatMap { display in
      outlineStartingFit(of: display, seed: existingSeed(display.key, in: seeds)).map {
        ScreenCornerOrigin.corners(of: $0)
      }
    }
    return read(verdict: verdict, seeds: seeds, checks: checks, screenCorners: corners)
  }

  /// The home screen for `verdict`, with the seed and hole fit read from `seeds`, the last check from `checks`, and
  /// `screenCorners` the screen corners a fit starts from.
  static func read(
    verdict: DisplayVerdict, seeds: URL, checks: URL? = nil, model: String = hardwareModel(),
    macOS: String = macOSVersion(), published: [Profile] = BundledProfiles.all,
    screenCorners: [ScreenCornerID: ScreenCornerOrigin]? = nil
  ) -> HomeState {
    let key = verdict.display?.key
    return HomeState(
      verdict: verdict, model: model, catalogue: BundledCatalogue.catalogue, macOS: macOS, published: published,
      seed: key.flatMap { existingSeed($0, in: seeds) }, holeSeed: key.flatMap { existingHoleSeed($0, in: seeds) },
      screenCorners: screenCorners,
      lastCheck: key.flatMap { key in checks.flatMap { newestCheckDate(for: key, in: $0) } })
  }
}

extension DisplayVerdict {
  /// The built-in display, when one is active.
  var display: DisplayFacts? {
    switch self {
    case .ready(let d), .noNotch(let d), .scaled(let d): d
    case .noBuiltInDisplay: nil
    }
  }
}

/// This Mac's macOS version, such as "macOS 26.2".
func macOSVersion() -> String {
  let v = ProcessInfo.processInfo.operatingSystemVersion
  return "macOS \(v.majorVersion).\(v.minorVersion)" + (v.patchVersion == 0 ? "" : ".\(v.patchVersion)")
}
