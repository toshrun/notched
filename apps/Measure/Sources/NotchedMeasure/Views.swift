// The main window: display and settings, the seed, sessions, the live estimate, the report, and the inspector. No
// view edits a result by hand.
import AppKit
import NotchedCore
import Rigging
import SwiftUI

@main
struct MeasureApp: App {
  @NSApplicationDelegateAdaptor private var delegate: AppDelegate
  @State private var model = AppModel()

  var body: some Scene {
    WindowGroup("Notched Measure") {
      ContentView(model: model).frame(minWidth: 760, minHeight: 620)
    }
  }
}

/// Brings the window to the front at launch and whenever the app is opened again. macOS 15 keeps an app launched from
/// a terminal or script inactive, behind the active app, and lets it neither activate itself nor order its windows
/// above that app's. So until the app is first activated (a click on its window), the window floats above other
/// apps' windows; it returns to the normal level as soon as the app is active.
final class AppDelegate: NSObject, NSApplicationDelegate {
  private var observer: NSObjectProtocol?

  /// Every window the app opens is dark, whatever the system's appearance: the main window with its title bar, the
  /// stage, and the alerts and file panels, which belong to no window and follow the app.
  func applicationWillFinishLaunching(_ notification: Notification) {
    NSApp.appearance = NSAppearance(named: .darkAqua)
  }

  func applicationDidFinishLaunching(_ notification: Notification) {
    observer = NotificationCenter.default.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { _ in
      MainActor.assumeIsolated {
        for w in NSApp.windows where w.level == .floating && w.canBecomeMain { w.level = .normal }
      }
    }
    DispatchQueue.main.async { Self.bringToFront() }
  }

  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
    DispatchQueue.main.async { Self.bringToFront() }
    return true
  }

  @MainActor static func bringToFront() {
    NSApp.activate()
    for w in mainWindows { w.orderFrontRegardless() }
    // activation can be refused, or taken back by the app that was active; check once it has settled
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
      guard !NSApp.isActive else { return }
      for w in mainWindows {
        w.level = .floating
        w.orderFrontRegardless()
      }
    }
  }

  @MainActor private static var mainWindows: [NSWindow] {
    NSApp.windows.filter { $0.isVisible && $0.canBecomeMain }
  }
}

struct ContentView: View {
  @Bindable var model: AppModel

  var body: some View {
    TabView {
      MeasureTab(model: model).tabItem { Text("Measure") }
      ReportTab(model: model).tabItem { Text("Report") }
      InspectorTab(model: model).tabItem { Text("Inspector") }
    }
    .padding()
    .measureLook()
    .onAppear { DispatchQueue.main.async { AppDelegate.bringToFront() } }
    .alert(
      model.message ?? "", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })
    ) {
      Button("OK") { model.message = nil }
    }
  }
}

struct MeasureTab: View {
  @Bindable var model: AppModel

  var body: some View {
    Form {
      Section {
        if let f = model.facts {
          LabeledContent("Model", value: f.key.modelIdentifier)
          LabeledContent("Panel", value: "\(f.key.panelWidth)×\(f.key.panelHeight) px")
          LabeledContent("Mode", value: "\(f.geometry.framebufferWidth)×\(f.geometry.framebufferHeight) px")
          if let n = f.fingerprint.reportedNotch {
            LabeledContent("Reported notch", value: "\(fmt(n.width))×\(fmt(n.height)) pt at x \(fmt(n.x))")
          }
          LabeledContent("Colour profile", value: model.space?.name ?? "unknown")
        }
        if let p = model.problem { Text(p).foregroundStyle(Look.failed) }
        ButtonRow(buttons: [RowButton("Check again") { model.refresh() }])
      } header: {
        SectionTitle("Display")
      }
      Section {
        LabeledContent {
          TextField(
            "Handle", text: $model.handle,
            prompt: Text("Type a name: letters, digits, - or _").foregroundStyle(Look.prompt)
          )
          .labelsHidden()
          .multilineTextAlignment(.leading)
          .lookField()
        } label: {
          // as tall as the field, so the label sits on the field's line
          Text("Handle").frame(height: Look.fieldHeight)
        }
        Picker("Display glass", selection: $model.glass) {
          Text("Not chosen").tag(Optional<CoverGlass>.none)
          Text("Glossy").tag(Optional<CoverGlass>.some(.glossy))
          Text("Nano-texture (matte)").tag(Optional<CoverGlass>.some(.nanoTexture))
        }
        if model.glass == .nanoTexture {
          Text(
            "Nano-texture glass shows no reflection, so sessions use a fixed head position and every interval is widened by the parallax it could carry."
          )
          .font(Look.caption)
        }
      } header: {
        SectionTitle("Observer")
      }
      Section {
        if model.availableSeedKinds.contains(.hole) {
          Picker("Seed", selection: $model.seedKind) {
            Text("Notch").tag(CutoutKind.notch)
            Text("Hole").tag(CutoutKind.hole)
          }
          .pickerStyle(.segmented)
          .disabled(model.activity != .idle)
          Text(
            "Hole sessions are tested on simulated observers only; the app cannot tell whether this display has a hole."
          )
          .font(Look.caption)
        }
        if let s = model.seed {
          Text(
            "Seed \(s.id): \(s.contour.count) vertices, from \(s.measurements.first?.method.rawValue ?? "unknown"). A seed starts a session; it is never presented as the outline."
          )
        } else {
          Text(
            "No seed yet. The probe makes one: a few hundred quick yes-or-no questions about a blinking dot at the notch's edge. It explains itself on screen, with a practice dot first. NotchFit makes a quicker one by hand."
          )
        }
        ButtonRow(
          buttons: [
            RowButton(.importSeed, enabled: model.facts != nil && model.seedKind != .hole) {
              if let url = askMaskFile(model, action: "Import") { model.importSeed(url) }
            },
            RowButton(.probeFile, enabled: model.ready && model.seedKind != .hole && model.activity == .idle) {
              if let url = askMaskFile(model, action: "Probe") { model.startProbe(from: url) }
            },
          ],
          primary: RowButton(
            "Run probe", enabled: model.ready && model.seedKind != .hole && model.activity == .idle
          ) { model.startProbe() })
        if let wait = model.probeWait {
          Text(wait).font(Look.caption).foregroundStyle(Look.secondary)
        }
      } header: {
        SectionTitle("Seed")
      }
      SessionSection(model: model)
      Section {
        Text(
          "Shows the frames of a camera session file full screen, one to one on the panel, to photograph for edge integration or photometry. → and ← change frames, H shows the hint line (keep it hidden for each photo), Esc closes. Nothing is recorded and nothing is measured."
        )
        .font(Look.caption)
        ButtonRow(buttons: [
          RowButton(.showTarget, enabled: model.ready && model.activity == .idle) {
            if let url = openFile() { model.showCameraTarget(url) }
          }
        ])
      } header: {
        SectionTitle("Camera target")
      }
    }
    .formStyle(.grouped)
  }
}

/// The Measure tab's Session section: what runs, the estimate between blocks, or, while nothing runs, Start a
/// session, and Carry on beside it when the newest unfinished session of the chosen seed kind fits; when it does not
/// fit, one line says why.
struct SessionSection: View {
  @Bindable var model: AppModel

  var body: some View {
    Section {
      switch model.activity {
      case .betweenBlocks(let next):
        Text("Block \(next - 1) done. Rest the eyes, then continue with block \(next).")
        if let e = model.estimate {
          EstimateView(plot: EstimatePlot(e, reported: drawsNotchFacts(kind: reportKind(e)) ? reportedPixels : nil))
        } else if model.reducing {
          ProgressView("Updating the estimate")
        }
        ButtonRow(
          primary: RowButton("Continue with block \(next)", enabled: model.displayChange == nil) {
            model.continueSession()
          })
        if let change = model.displayChange {
          Text("\(change.what) \(change.nextStep)").font(Look.caption).foregroundStyle(Look.secondary)
        }
      case .measuring:
        Text("A session is running on the built-in display.")
      case .probing:
        Text("The probe is running on the built-in display.")
      case .showingTarget:
        Text("A camera target is showing on the built-in display. Esc closes it.")
      case .idle:
        Text(
          model.seedKind == .hole
            ? "Eight blocks, in a dark room, one eye open, about 50 cm from the screen. No session length has been measured for a hole."
            : "About 90 minutes in eight blocks of about 11 minutes, in a dark room, one eye open, about 50 cm from the screen."
        )
        if case .offered = model.carryOn, let line = Storage.carryOnLine(model.carryOn) {
          Text(line).font(Look.caption).foregroundStyle(Look.secondary)
        }
        ButtonRow(
          buttons: offered ? [start] : [],
          primary: offered
            ? RowButton("Carry on", enabled: model.sessionNeeds.isEmpty) { model.carryOnSession() } : start)
        if case .notOffered = model.carryOn, let line = Storage.carryOnLine(model.carryOn) {
          Text(line).font(Look.caption).foregroundStyle(Look.secondary)
        }
        if !model.sessionNeeds.isEmpty {
          Text("To start a session: \(model.sessionNeeds.joined(separator: "; ")).").font(Look.caption)
            .foregroundStyle(Look.secondary)
        }
      }
    } header: {
      SectionTitle("Session")
    }
  }

  /// Carry on is offered for the newest unfinished session.
  private var offered: Bool {
    if case .offered = model.carryOn { return true }
    return false
  }

  /// Starts a new session; beside Carry on when that is offered.
  private var start: RowButton {
    RowButton("Start a session", enabled: model.sessionNeeds.isEmpty) { model.startSession() }
  }

  var reportedPixels: Rect<PanelPixels>? {
    guard let f = model.facts, let n = f.fingerprint.reportedNotch else { return nil }
    let s = f.fingerprint.scale
    return Rect(x: n.x * s, y: n.y * s, width: n.width * s, height: n.height * s)
  }
}

struct ReportTab: View {
  @Bindable var model: AppModel

  var body: some View {
    HSplitView {
      List(model.logs, id: \.self, selection: $model.selected) { url in Text(url.lastPathComponent) }
        .frame(minWidth: 200)
      // a block's space between the buttons and the report, as above and below the report's estimate well
      VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
        ButtonRow(
          buttons: [RowButton(.exportLogs, enabled: !model.selected.isEmpty) { model.exportLogs() }],
          primary: RowButton("Reduce selected", enabled: !model.selected.isEmpty && !model.reducing) {
            model.reduceSelected()
          }, busy: model.reducing)
        if let r = model.report {
          ReportView(model: model, report: r)
        } else {
          Text("Select one session, or sessions from different days, and reduce.").foregroundStyle(Look.secondary)
        }
        Spacer()
      }
      // inset as frame 08 insets the report: the library's pane padding (20) from the split's divider, inside the pane's
      // width, so the divider stays where it was. The window's padding round the tabs insets the other edges, as it
      // insets the other tabs, so the buttons stay put when the tab changes
      .padding(.leading, RiggingNotched.Space.gapPane)
      .frame(minWidth: 480)
    }
  }
}

/// The report's line about the panel description: the layout and its photo, how to give one, or why the saved one was
/// not used.
func panelLine(_ panel: PanelConstruction?, problem: String? = nil) -> String {
  if let problem { return "Panel: the saved description was not used (\(problem)); choose another to lift the cap" }
  guard let layout = panel?.subpixelLayout else {
    return "Panel: no layout stated; choose a panel description to lift the cap"
  }
  switch layout.verification {
  case .none: return "Panel: \(layout.name), not verified by a photo"
  case .photo(let digest): return "Panel: \(layout.name), verified by photo \(digest.dropFirst(7).prefix(12))"
  }
}

struct ReportView: View {
  @Bindable var model: AppModel
  let report: ObserverReport

  var body: some View {
    let digest = ReportDigest(report, panel: model.reportPanel, panelProblem: model.reportPanelProblem)
    ScrollView {
      // the well, the summary, Details and the buttons a block apart, as frame 08 sets the well apart
      VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
        let plot = EstimatePlot(report, reported: nil)
        Well(aspect: plot.aspect) { plot }
        ReportSummary(digest: digest)
        DetailsGroup(digest: digest, isOpen: $model.reportDetailsOpen)
        ReportActions(model: model, profile: report.profile)
      }
      .textSelection(.enabled)
    }
  }
}

/// The report's buttons, and once the profile is saved, the command that sends it for review on its own line with the
/// folder it went to faint under it. `commandHovered` draws the command as under the pointer, for a snapshot.
struct ReportActions: View {
  let model: AppModel
  let profile: Profile?
  var commandHovered = false

  var body: some View {
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s2) {
      ButtonRow(
        buttons: [
          RowButton(.panelDescription) { model.choosePanel() },
          profile.map { p in RowButton(.exportProfile) { model.export(profile: p) } },
        ].compactMap { $0 })
      if let path = model.exportedPath {
        // the folder a subtext under its command, 4 pt below it
        VStack(alignment: .leading, spacing: RiggingNotched.Space.s1) {
          CommandBlock(command: contributeCommand(path: path), hovered: commandHovered)
          Text("in \(Text(exportFolder(path: path)).italic())").font(Look.caption).foregroundStyle(Look.secondary)
            .textSelection(.enabled)
        }
      }
    }
  }
}

/// The folder the profile saved at `path` went to, for the faint line under its command.
func exportFolder(path: String) -> String {
  (path as NSString).deletingLastPathComponent
}

/// The `notched contribute` command for the profile saved at `path`, the path single-quoted so the command pastes into
/// a shell whatever the path holds.
func contributeCommand(path: String) -> String {
  "notched contribute \(shellQuoted(path))"
}

/// `text` as one shell word: in single quotes, each `'` written as `'\''`.
func shellQuoted(_ text: String) -> String {
  "'" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
}

/// What a person acts on, above Details: the status and what holds it, the width and the centre to a tenth of a pixel,
/// a line for each cap and failed check, and one for the checks that passed.
struct ReportSummary: View {
  let digest: ReportDigest

  /// One line of the states' column: the word in its colour, and the sentence.
  private struct State: Identifiable {
    let id: Int
    let word: String
    let colour: Color
    let sentence: String
  }

  private var states: [State] {
    let held = digest.held.map { ("Held", Look.capped, $0) }
    let failed = digest.failed.map { ("Fail", Look.failed, $0) }
    let passed = digest.passed.map { [("Pass", Look.passed, $0)] } ?? []
    return (held + failed + passed).enumerated().map { State(id: $0, word: $1.0, colour: $1.1, sentence: $1.2) }
  }

  var body: some View {
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
      // the standing line 4 pt under its title
      VStack(alignment: .leading, spacing: RiggingNotched.Space.s1) {
        Text(digest.title).font(Look.section)
        Text(digest.standing).foregroundStyle(Look.secondary)
      }
      if !digest.rows.isEmpty {
        Grid(
          alignment: .leadingFirstTextBaseline, horizontalSpacing: RiggingNotched.Space.s5,
          verticalSpacing: RiggingNotched.Space.s2
        ) {
          ForEach(digest.rows, id: \.label) { row in
            GridRow {
              Text(row.label).foregroundStyle(Look.secondary)
              Text(row.value)
              Text(row.range).foregroundStyle(Look.secondary)
            }
          }
        }
      }
      if !states.isEmpty {
        Grid(
          alignment: .leadingFirstTextBaseline, horizontalSpacing: RiggingNotched.Space.s3,
          verticalSpacing: RiggingNotched.Space.s2
        ) {
          ForEach(states) { state in
            GridRow {
              StateWord(word: state.word, colour: state.colour)
              Text(state.sentence).foregroundStyle(Look.secondary).frame(maxWidth: .infinity, alignment: .leading)
            }
          }
        }
      }
    }
  }
}

/// The Details row and, while it is open, every line the report has: the row says what it holds, counted, small and
/// faint at its right.
struct DetailsGroup: View {
  let digest: ReportDigest
  @Binding var isOpen: Bool

  var body: some View {
    DisclosureGroup(isExpanded: $isOpen) {
      ReportDetails(lines: digest.details)
    } label: {
      HStack(alignment: .firstTextBaseline, spacing: RiggingNotched.Space.s3) {
        Text("Details")
        Spacer(minLength: 0)
        Text(digest.detailsMeta).font(Look.caption).foregroundStyle(Look.prompt)
      }
    }
    .disclosureGroupStyle(LookDisclosureStyle())
  }
}

/// Every line the report has, word for word and to a thousandth of a pixel, under Details, 8 pt apart; the panel,
/// instrument, bounds and M0 lines in the secondary text colour, as frame 08 sets them.
struct ReportDetails: View {
  let lines: [DetailLine]

  var body: some View {
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s2) {
      ForEach(lines) { line in
        switch line.role {
        case .title: Text(line.text).bold()
        case .plain: Text(line.text)
        case .subdued: Text(line.text).foregroundStyle(Look.secondary)
        case .heading: Text(line.text).font(Look.section)
        case .capped(let cap): cappedLine(cap)
        case .check(let c): checkLine(passed: c.passed, name: c.name, detail: c.detail)
        }
      }
    }
  }
}

/// A check as the report shows it.
struct CheckFact: Equatable {
  let name: String
  let passed: Bool
  let detail: String
}

/// One segment's bound as the report shows it: the 95th percentile of its points' 95% half-intervals, px, over
/// `points` points of `task`.
struct BoundFact: Equatable {
  let segment: ContourSegment
  let task: ObserverTask
  let bound: Double
  let points: Int
}

/// One line under Details: how it is drawn, and what it says.
struct DetailLine: Identifiable {
  enum Role {
    case title, plain, subdued, heading
    case capped(StatusCap)
    case check(CheckFact)
  }

  /// The line's place in the list: unique, so two lines that read alike are both drawn.
  let id: Int
  let role: Role
  let text: String
}

/// A row of the summary's table: a label, a value to a tenth of a pixel, and its range or what it means.
struct SummaryRow: Equatable {
  let label: String
  let value: String
  let range: String
}

/// The report's facts, from which the summary and Details are both drawn, so the two never disagree: the summary
/// rounds the same intervals to a tenth of a pixel that Details shows to a thousandth, and counts the same caps and
/// checks Details lists.
struct ReportDigest {
  /// The profile's status; nil when a failed blocking check left no profile.
  let status: ProfileStatus?
  /// The status the evidence supports.
  let eligible: ProfileStatus
  let caps: [StatusCap]
  let checks: [CheckFact]
  let width: Interval?
  let centre: Interval?
  /// The p-value for the cut-out being centred on the panel.
  let centredP: Double
  /// Whether `centredP` tests `centre`: the reduction tests the first session's centre and reports p 1 when it has
  /// none, so only one session's report with a centre has a p behind it (`testsCentring`).
  let centringTested: Bool
  let kind: CutoutKind
  let bounds: [BoundFact]
  let vernier: [VernierCalibration]
  let matching: MatchingCalibration
  /// The report's line about the panel description (`panelLine`).
  let panel: String
  /// The segment of each point whose match lies outside its stimulus range, one entry a point.
  let outOfRange: [ContourSegment]

  /// The summary's title: the profile's status, capitalised, or "No profile".
  var title: String { status.map { capitalised($0.rawValue) } ?? "No profile" }

  /// What the evidence supports and, when caps hold the status lower, how many and at what.
  var standing: String {
    let supports = "The evidence supports \(eligible.rawValue)."
    guard let held = caps.map(\.status).min() else { return supports }
    let things = caps.count == 1 ? "thing holds" : "things hold"
    return supports + " \(capitalised(countWord(caps.count))) \(things) it at \(held.rawValue)."
  }

  /// The width and the centre, each to a tenth of a pixel; a row is left out when the report has no such value. The
  /// centre's third column says whether a notch is centred on the panel (p ≥ 0.05) when the centring was tested; a
  /// hole's, or an untested notch's, gives its range.
  var rows: [SummaryRow] {
    var out: [SummaryRow] = []
    if let w = width { out.append(SummaryRow(label: "Width", value: "\(tenth(w.value)) px", range: tenths(w))) }
    if let c = centre {
      let meaning =
        drawsNotchFacts(kind: kind) && centringTested
        ? (centredP >= 0.05 ? "centred on the panel" : "off centre") : tenths(c)
      out.append(SummaryRow(label: "Centre", value: "\(tenth(c.value)) px", range: meaning))
    }
    return out
  }

  /// One plain sentence a cap.
  var held: [String] { caps.map(capSentence) }

  /// One plain sentence a failed check.
  var failed: [String] { checks.filter { !$0.passed }.map(checkSentence) }

  /// The checks that passed, as one line; nil when none did.
  var passed: String? {
    let n = checks.filter(\.passed).count
    switch (n, checks.count - n) {
    case (0, _): return nil
    case (1, 0): return "The one check."
    case (_, 0): return "All \(n) checks."
    case (1, _): return "The other check."
    default: return "The other \(n) checks."
    }
  }

  /// Every line the report had before it had a summary, word for word, in order.
  var details: [DetailLine] {
    var lines: [(DetailLine.Role, String)] = [
      (.title, "Status: \(status?.rawValue ?? "none") (the evidence supports \(eligible.rawValue))")
    ]
    lines += caps.map { (.capped($0), "Capped" + cappedRest($0)) }
    lines.append((.subdued, panel))
    lines.append((.subdued, "Instrument verification: none (observer method)"))
    if let w = width { lines.append((.plain, "Width \(fmt(w.value)) px, 95% \(fmt(w.lower)) to \(fmt(w.upper))")) }
    if let c = centre { lines.append((.plain, centreLine(c, centredP: centredP, kind: kind))) }
    lines.append((.heading, "Bounds per segment (95%)"))
    lines += bounds.map {
      (.subdued, "\($0.segment.rawValue), \($0.task.rawValue): \(fmt($0.bound)) px over \($0.points) points")
    }
    lines.append((.heading, "Calibration"))
    lines += vernier.map { v in
      (
        .plain,
        "\(v.configuration): bias \(fmt(v.bias.value)) px (95% \(fmt(v.bias.lower)) to \(fmt(v.bias.upper))), spread \(fmt(v.sigma)) px"
      )
    }
    let m = matching
    lines.append((.subdued, "M0: known = \(fmt(m.offset)) + \(fmt(m.gain)) × matched; largest bias \(fmt(m.maxBias))"))
    lines.append((.heading, "Checks"))
    lines += checks.map { (.check($0), checkWord($0.passed) + checkRest(name: $0.name, detail: $0.detail)) }
    return lines.enumerated().map { DetailLine(id: $0, role: $1.0, text: $1.1) }
  }

  /// What Details holds, counted: the row's meta.
  var detailsMeta: String {
    [
      counted(bounds.count, "segment bound"), counted(vernier.count, "calibration point"),
      counted(checks.count, "check"),
    ].joined(separator: ", ")
  }

  /// A cap as a plain sentence, by its reason.
  func capSentence(_ cap: StatusCap) -> String {
    switch cap.reason {
    case .simulatedObserver: "The answers came from a simulated observer."
    case .subpixelLayoutUnverified: "No photo confirms the panel's layout. Add a panel description."
    case .subpixelLayoutMismatch:
      "The photo shows a panel layout the sessions did not assume. Choose another panel description."
    }
  }

  /// A failed check as a plain sentence, by its name, with "Session N: " before a check of one of several sessions;
  /// a check the table does not know gives its detail.
  func checkSentence(_ check: CheckFact) -> String {
    let (base, session) = Self.split(check.name)
    let sentence: String
    switch base {
    case "vernier-precision": sentence = "The vernier answers were too spread out to be precise."
    case "matching-bias": sentence = "The matching answers on known bars were off by too much."
    case "matching-transfer": sentence = "The matching answers did not follow the known bars closely enough."
    case "fatigue": sentence = "Some blocks had too many lapses: the observer may have tired."
    case "task-agreement": sentence = "The two tasks do not agree on the straight edges."
    case "range": sentence = session == nil ? rangeSentence : "Some points were out of range. " + Self.planNext
    case "simple-curve": sentence = "The measured outline crosses itself."
    case "monotonic": sentence = "An inset shrinks going down."
    case "reported-rectangle": sentence = "The outline lies more than a point from the rectangle macOS reports."
    default: sentence = capitalised(check.detail) + "."
    }
    guard let session else { return sentence }
    return "Session \(session): " + sentence.prefix(1).lowercased() + sentence.dropFirst()
  }

  private static let planNext = "Plan the next session from this result."

  /// How many points were out of range and where, counted by segment in words up to ten.
  private var rangeSentence: String {
    var order: [ContourSegment] = []
    var counts: [ContourSegment: Int] = [:]
    for segment in outOfRange {
      if counts[segment] == nil { order.append(segment) }
      counts[segment, default: 0] += 1
    }
    guard let first = order.first, let n = counts[first] else {
      return "Some points were out of range. " + Self.planNext
    }
    let lead = "\(capitalised(countWord(n))) \(n == 1 ? "point" : "points") \(Self.place(first))"
    let rest = order.dropFirst().map { "\(countWord(counts[$0] ?? 0)) \(Self.place($0))" }
    let verb = outOfRange.count == 1 ? "was" : "were"
    return "\(listed([lead] + rest)) \(verb) out of range. " + Self.planNext
  }

  /// Where on the contour a segment is, as a phrase after "points".
  private static func place(_ segment: ContourSegment) -> String {
    switch segment {
    case .sideLeft: "on the left side"
    case .sideRight: "on the right side"
    case .bottom: "on the bottom"
    case .cornerLeft: "on the left corner"
    case .cornerRight: "on the right corner"
    case .shoulderLeft: "on the left shoulder"
    case .shoulderRight: "on the right shoulder"
    case .calibration: "in calibration"
    case .holeTop: "on the hole's top"
    case .holeRight: "on the hole's right"
    case .holeBottom: "on the hole's bottom"
    case .holeLeft: "on the hole's left"
    case .holeArcTop: "on the hole's top arc"
    case .holeArcRight: "on the hole's right arc"
    case .holeArcBottom: "on the hole's bottom arc"
    case .holeArcLeft: "on the hole's left arc"
    }
  }

  /// Whether a report's p-value for centring tests its centre: the reduction computes it from the first session's
  /// centre alone, and a report of several sessions shows their pooled centre and names each session's checks
  /// "(session N)", so only a report of one session with a centre has a p behind its centre.
  static func testsCentring(centre: Interval?, checks: [CheckFact]) -> Bool {
    centre != nil && !checks.contains { split($0.name).session != nil }
  }

  /// A check's name without a session, and the session's number when it names one: "range (session 2)" is "range"
  /// and 2.
  static func split(_ name: String) -> (base: String, session: Int?) {
    guard let match = name.wholeMatch(of: /(.+) \(session (\d+)\)/), let n = Int(match.2) else { return (name, nil) }
    return (String(match.1), n)
  }
}

extension ReportDigest {
  /// `report`'s facts, with the panel description it was reduced with and why a saved one was not used.
  init(_ report: ObserverReport, panel: PanelConstruction?, panelProblem: String?) {
    let checks = report.checks.map { CheckFact(name: $0.name, passed: $0.passed, detail: $0.detail) }
    self.init(
      status: report.profile?.status, eligible: report.eligibleStatus, caps: report.statusCaps, checks: checks,
      width: report.summary.width, centre: report.summary.centre, centredP: report.centred.p,
      centringTested: Self.testsCentring(centre: report.summary.centre, checks: checks), kind: reportKind(report),
      bounds: report.segmentBounds.map {
        BoundFact(segment: $0.segment, task: $0.task, bound: $0.bound, points: $0.points)
      },
      vernier: report.summary.vernier, matching: report.summary.matching,
      panel: panelLine(panel, problem: panelProblem),
      outOfRange: report.estimates.filter { !$0.inRange }.map(\.point.segment))
  }
}

/// `n` in words up to ten, in digits above.
func countWord(_ n: Int) -> String {
  let words = ["no", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]
  return words.indices.contains(n) ? words[n] : String(n)
}

/// `n` and `noun`, plural unless `n` is one.
func counted(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }

/// `items` joined as a sentence lists them: "a", "a and b", "a, b and c".
func listed(_ items: [String]) -> String {
  guard items.count > 1, let last = items.last else { return items.first ?? "" }
  return items.dropLast().joined(separator: ", ") + " and " + last
}

/// `text` with its first letter a capital.
func capitalised(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

/// `v` to a tenth.
func tenth(_ v: Double) -> String { String(format: "%.1f", v) }

/// An interval's range to a tenth: "367.4 to 368.6".
func tenths(_ i: Interval) -> String { "\(tenth(i.lower)) to \(tenth(i.upper))" }

/// The report's line for a status cap: "Capped" in the capped colour, then the status it holds the profile at, its
/// reason and its detail.
func cappedLine(_ cap: StatusCap) -> StateLine {
  StateLine(word: "Capped", rest: cappedRest(cap), colour: Look.capped)
}

/// What follows "Capped" in a cap's line.
func cappedRest(_ cap: StatusCap) -> String { " at \(cap.status.rawValue): \(cap.reason.rawValue). \(cap.detail)" }

/// The report's line for a check: Pass in the passed colour or Fail in the failed one, then the check's name and
/// detail.
func checkLine(passed: Bool, name: String, detail: String) -> StateLine {
  StateLine(
    word: checkWord(passed), rest: checkRest(name: name, detail: detail), colour: passed ? Look.passed : Look.failed)
}

/// A check's state word.
func checkWord(_ passed: Bool) -> String { passed ? "Pass" : "Fail" }

/// What follows a check's state word in its line.
func checkRest(name: String, detail: String) -> String { " \(name): \(detail)" }

struct InspectorTab: View {
  @Bindable var model: AppModel

  var body: some View {
    // the outline's well a block apart from the buttons above it and the lines below it, as the report's estimate well
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
      ButtonRow(buttons: [RowButton(.openProfile) { model.inspect() }])
      if let p = model.inspected {
        let shape = ProfileShape(profile: p)
        Well(aspect: shape.aspect) { shape }
        // the lines 8 pt apart, the three under the id in the secondary text colour, as frame 09 sets them
        VStack(alignment: .leading, spacing: RiggingNotched.Space.s2) {
          Text("\(p.id)").bold()
          Text(
            "Status \(p.status.rawValue)\(p.status.isAuthoritative ? "" : " (not authoritative)"); instrument verification \(p.instrumentVerification.rawValue); alignment \(p.alignment.rawValue)"
          ).foregroundStyle(Look.secondary)
          Text(
            "Error, 95th percentile: straight \(p.error.contourMax95Straight.map(fmt) ?? "not measured"), corner \(p.error.contourMax95Corner.map(fmt) ?? "not measured") px"
          ).foregroundStyle(Look.secondary)
          Text(p.measurements.map { "\($0.method.rawValue) \($0.date) by \($0.contributor)" }.joined(separator: "; "))
            .foregroundStyle(Look.secondary)
        }
      }
      Spacer()
    }
  }
}

/// The kind of cut-out a report is of: the profile's, and when a failed blocking check left no profile, the kind of the
/// segments its estimates lie on.
func reportKind(_ report: ObserverReport) -> CutoutKind {
  cutoutKind(profileKind: report.profile?.cutout?.kind, segments: report.estimates.map(\.point.segment))
}

/// `profileKind` when a profile has one, otherwise a hole when any of `segments` belongs to a hole's contour, else a
/// notch.
func cutoutKind(profileKind: CutoutKind?, segments: [ContourSegment]) -> CutoutKind {
  profileKind ?? (segments.contains(where: \.isHole) ? .hole : .notch)
}

/// Whether a report of a cut-out of this kind states notch facts: the reported notch rectangle to draw, and a centring
/// on the panel. A hole has neither.
func drawsNotchFacts(kind: CutoutKind?) -> Bool { kind != .hole }

/// The report's centre line: for a notch, with its p-value for being centred on the panel; for a hole, the centre
/// alone.
func centreLine(_ c: Interval, centredP: Double, kind: CutoutKind?) -> String {
  let centre = "Centre \(fmt(c.value)) px, 95% \(fmt(c.lower)) to \(fmt(c.upper))"
  return drawsNotchFacts(kind: kind) ? centre + "; centred on the panel: p \(fmt(centredP))" : centre
}

/// An estimate between blocks, sized as the report's: `plot` as tall as its contour's aspect asks, within
/// `Look.wellHeight`, so it leaves no empty band under a wide contour. It has no well: it sits in a form's section, and
/// a well there would be a card in a card. With no aspect, nothing to draw, nothing is drawn.
struct EstimateView: View {
  let plot: EstimatePlot

  var body: some View {
    if let aspect = plot.aspect { AspectFit(aspect: aspect, heights: Look.wellHeight) { plot } }
  }
}

/// A drawing in its well, as frame 08 draws the report's estimate and frame 09 the inspector's outline: the library's
/// faint raised fill with an even one-point rim of its window line, rounded as a card, and `content` inside at
/// `aspect`, width over height, so the well is as tall as the drawing asks, within `Look.wellHeight`, and leaves no
/// empty band under it. With no aspect, nothing to draw, there is no well.
struct Well<Content: View>: View {
  let aspect: Double?
  @ViewBuilder let content: Content

  var body: some View {
    let shape = RoundedRectangle(cornerRadius: RiggingNotched.Radius.card, style: .continuous)
    if let aspect {
      AspectFit(aspect: aspect, heights: Look.wellHeight) { content }
        .padding(RiggingNotched.Space.s5)
        .background(shape.fill(Look.wellFill))
        .overlay(shape.strokeBorder(Look.wellRim, lineWidth: 1))
    }
  }
}

/// A view at `aspect`, width over height: as wide as offered and as tall as the aspect asks within `heights`, and
/// centred at the aspect where a bound holds it.
struct AspectFit: Layout {
  let aspect: Double
  let heights: ClosedRange<Double>

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    let width = proposal.width.flatMap { $0.isFinite ? Double($0) : nil } ?? heights.upperBound * aspect
    return CGSize(width: width, height: min(max(width / aspect, heights.lowerBound), heights.upperBound))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    let width = min(Double(bounds.width), Double(bounds.height) * aspect)
    for subview in subviews {
      subview.place(
        at: CGPoint(x: bounds.midX, y: bounds.midY), anchor: .center,
        proposal: ProposedViewSize(width: width, height: width / aspect))
    }
  }
}

/// An estimate drawn as frame 08 draws it: the contour, a line 1.5 pt wide; each measured point's 95% interval as a
/// bar along its normal, with a dot at its estimate (`Look.estimateDot`) in the bar's colour, so a point shows where its
/// interval is shorter than the dot; and the reported rectangle, dashed. The view fits the contour and the points.
struct EstimatePlot: View {
  /// One measured point: where it was asked and along which normal, its estimate and 95% interval there, px along the
  /// normal, and whether it is a vernier point, drawn in `Look.vernier`; any other is drawn in `Look.outline`.
  struct Mark {
    let point: Point<PanelPixels>
    let normal: Vector<PanelPixels>
    let offset: Double
    let lower: Double
    let upper: Double
    let vernier: Bool
  }

  let contour: [Point<PanelPixels>]
  let marks: [Mark]
  let reported: Rect<PanelPixels>?

  /// The plot's width over its height at which the contour and the points fill it, as `Fit` frames them.
  var aspect: Double? { Fit.aspect(of: contour + marks.map(\.point)) }

  var body: some View {
    Canvas { ctx, size in
      guard let fit = Fit(contour + marks.map(\.point), size: size) else { return }
      if let r = reported {
        ctx.stroke(Path(fit.rect(r)), with: .color(Look.reported), style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
      }
      if !contour.isEmpty {
        var path = Path()
        path.addLines(contour.map(fit.point))
        path.closeSubpath()
        ctx.stroke(path, with: .color(Look.contour), lineWidth: 1.5)
      }
      let radius = Look.estimateDot / 2
      for m in marks {
        let colour = m.vernier ? Look.vernier : Look.outline
        var bar = Path()
        bar.move(to: fit.point(m.point + m.normal * m.lower))
        bar.addLine(to: fit.point(m.point + m.normal * m.upper))
        ctx.stroke(bar, with: .color(colour), lineWidth: 2)
        let centre = fit.point(m.point + m.normal * m.offset)
        let dot = CGRect(x: centre.x - radius, y: centre.y - radius, width: 2 * radius, height: 2 * radius)
        ctx.fill(Path(ellipseIn: dot), with: .color(colour))
      }
    }
  }
}

extension EstimatePlot {
  /// `report`'s estimate: its contour, and its in-range points of every task but calibration.
  init(_ report: ObserverReport, reported: Rect<PanelPixels>?) {
    self.init(
      contour: report.profile?.polygon ?? [],
      marks: report.estimates.filter { !$0.point.task.isCalibration && $0.inRange }.map(Mark.init),
      reported: reported)
  }
}

extension EstimatePlot.Mark {
  /// A measured point's mark: its estimate and interval along its normal.
  init(_ e: PointEstimate) {
    self.init(
      point: e.point.point, normal: e.point.normal, offset: e.offset, lower: e.lower, upper: e.upper,
      vernier: e.point.task == .vernier)
  }
}

/// A profile's outline as a line, as the approved inspector frame draws it.
struct ProfileShape: View {
  let profile: Profile

  /// The view's width over its height at which the outline fills it, as `Fit` frames it.
  var aspect: Double? { Fit.aspect(of: profile.polygon) }

  var body: some View {
    Canvas { ctx, size in
      guard let path = Self.outline(of: profile, in: size) else { return }
      ctx.stroke(path, with: .color(Look.outline), lineWidth: 2)
    }
  }

  /// The outline in a view of `size`. The contour of a cut-out on the top edge runs along that edge and back to its
  /// start; the outline is the rest of it, open, from one end on the edge to the other, so no line is drawn along the
  /// screen's edge. Any other contour is closed.
  nonisolated static func outline(of profile: Profile, in size: CGSize) -> Path? {
    let polygon = profile.polygon
    guard let fit = Fit(polygon, size: size) else { return nil }
    var path = Path()
    let onEdge = polygon.map { $0.y <= 0 }
    // the last point on the edge before the contour leaves it
    let start = polygon.indices.first { onEdge[$0] && !onEdge[($0 + 1) % polygon.count] }
    guard profile.resolvedCutout.attachment == .topEdge, let start else {
      path.addLines(polygon.map(fit.point))
      path.closeSubpath()
      return path
    }
    var run = [polygon[start]]
    for step in 1...polygon.count {
      let i = (start + step) % polygon.count
      run.append(polygon[i])
      // back on the edge: the outline's other end
      if onEdge[i] { break }
    }
    path.addLines(run.map(fit.point))
    return path
  }
}

/// Panel pixels to a view, keeping the aspect ratio, with a margin.
struct Fit {
  let x0: Double, y0: Double, k: Double
  /// The margin round the points, in panel pixels.
  static let margin = 6.0

  init?(_ pts: [Point<PanelPixels>], size: CGSize) {
    guard let b = Self.bounds(pts) else { return nil }
    let m = Self.margin
    x0 = b.minX - m
    y0 = b.minY - m
    k = min(Double(size.width) / (b.maxX - b.minX + 2 * m), Double(size.height) / (b.maxY - b.minY + 2 * m))
  }

  /// The width over the height of a view `pts` and their margin fill; nil with no points.
  static func aspect(of pts: [Point<PanelPixels>]) -> Double? {
    guard let b = bounds(pts) else { return nil }
    return (b.maxX - b.minX + 2 * margin) / (b.maxY - b.minY + 2 * margin)
  }

  /// The least and greatest x and y of `pts`; nil with no points.
  private static func bounds(_ pts: [Point<PanelPixels>]) -> (minX: Double, maxX: Double, minY: Double, maxY: Double)? {
    guard let minX = pts.map(\.x).min(), let maxX = pts.map(\.x).max(), let minY = pts.map(\.y).min(),
      let maxY = pts.map(\.y).max()
    else { return nil }
    return (minX, maxX, minY, maxY)
  }
  func point(_ p: Point<PanelPixels>) -> CGPoint { CGPoint(x: (p.x - x0) * k, y: (p.y - y0) * k) }
  func rect(_ r: Rect<PanelPixels>) -> CGRect {
    CGRect(x: (r.x - x0) * k, y: (r.y - y0) * k, width: r.width * k, height: r.height * k)
  }
}

func fmt(_ v: Double) -> String { String(format: "%.3f", v) }

/// Asks for a row-mask file by its path, typed or pasted (`~` allowed), with Finder as the other way; the last
/// path is offered again. Returns nil when cancelled.
@MainActor
func askMaskFile(_ model: AppModel, action: String) -> URL? {
  let alert = NSAlert()
  alert.messageText = "Row-mask file"
  alert.informativeText = "Type or paste the file's path, such as ~/masks/Mac17,2-3024x1964.json."
  let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 420, height: 24))
  field.stringValue = model.maskFilePath
  field.placeholderString = "~/masks/Mac17,2-3024x1964.json"
  field.lineBreakMode = .byTruncatingMiddle
  alert.accessoryView = field
  alert.addButton(withTitle: action)
  alert.addButton(withTitle: "Cancel")
  alert.addButton(withTitle: ButtonName.chooseInFinder.title)
  alert.window.initialFirstResponder = field
  switch alert.runModal() {
  case .alertFirstButtonReturn:
    model.maskFilePath = field.stringValue
    guard let url = model.maskFileURL else { return nil }
    return url
  case .alertThirdButtonReturn:
    guard let url = openFile() else { return nil }
    model.maskFilePath = url.path
    return url
  default:
    return nil
  }
}

@MainActor
func openFile() -> URL? {
  let panel = NSOpenPanel()
  panel.allowedContentTypes = [.json]
  // a mask file may sit in a hidden folder, which the panel hides otherwise
  panel.showsHiddenFiles = true
  return panel.runModal() == .OK ? panel.url : nil
}
