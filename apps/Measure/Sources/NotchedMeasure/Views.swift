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
            RowButton("Import a row-mask file as seed…", enabled: model.facts != nil && model.seedKind != .hole) {
              if let url = askMaskFile(model, action: "Import") { model.importSeed(url) }
            },
            RowButton("Probe from a row-mask file…", enabled: model.ready && model.seedKind != .hole) {
              if let url = askMaskFile(model, action: "Probe") { model.startProbe(from: url) }
            },
          ],
          primary: RowButton("Run probe", enabled: model.ready && model.seedKind != .hole) { model.startProbe() })
      } header: {
        SectionTitle("Seed")
      }
      Section {
        switch model.activity {
        case .betweenBlocks(let next):
          Text("Block \(next - 1) done. Rest the eyes, then continue with block \(next).")
          if let e = model.estimate {
            EstimateView(plot: EstimatePlot(e, reported: drawsNotchFacts(kind: reportKind(e)) ? reportedPixels : nil))
          } else if model.reducing {
            ProgressView("Updating the estimate")
          }
          ButtonRow(primary: RowButton("Continue with block \(next)") { model.continueSession() })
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
          ButtonRow(
            primary: RowButton("Start a session", enabled: model.sessionNeeds.isEmpty) { model.startSession() })
          if !model.sessionNeeds.isEmpty {
            Text("To start a session: \(model.sessionNeeds.joined(separator: "; ")).").font(Look.caption)
              .foregroundStyle(Look.secondary)
          }
        }
      } header: {
        SectionTitle("Session")
      }
      Section {
        Text(
          "Shows the frames of a camera session file full screen, one to one on the panel, to photograph for edge integration or photometry. → and ← change frames, H shows the hint line (keep it hidden for each photo), Esc closes. Nothing is recorded and nothing is measured."
        )
        .font(Look.caption)
        ButtonRow(buttons: [
          RowButton("Show camera target…", enabled: model.ready && model.activity == .idle) {
            if let url = openFile() { model.showCameraTarget(url) }
          }
        ])
      } header: {
        SectionTitle("Camera target")
      }
    }
    .formStyle(.grouped)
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
          buttons: [RowButton("Export logs…", enabled: !model.selected.isEmpty) { model.exportLogs() }],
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
  let model: AppModel
  let report: ObserverReport

  var body: some View {
    ScrollView {
      // the well a block apart from the buttons above it and the lines below it, as frame 08 sets it apart
      VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
        let plot = EstimatePlot(report, reported: nil)
        Well(aspect: plot.aspect) { plot }
        // the lines 8 pt apart, the panel, instrument, bounds and M0 lines in the secondary text colour, as frame 08
        // sets them
        VStack(alignment: .leading, spacing: RiggingNotched.Space.s2) {
          Text(
            "Status: \(report.profile?.status.rawValue ?? "none") (the evidence supports \(report.eligibleStatus.rawValue))"
          ).bold()
          ForEach(report.statusCaps, id: \.reason.rawValue) { cap in cappedLine(cap) }
          Text(panelLine(model.reportPanel, problem: model.reportPanelProblem)).foregroundStyle(Look.secondary)
          Text("Instrument verification: none (observer method)").foregroundStyle(Look.secondary)
          if let w = report.summary.width { Text("Width \(fmt(w.value)) px, 95% \(fmt(w.lower)) to \(fmt(w.upper))") }
          if let c = report.summary.centre {
            Text(centreLine(c, centredP: report.centred.p, kind: reportKind(report)))
          }
          Text("Bounds per segment (95%)").font(Look.section)
          ForEach(report.segmentBounds, id: \.segment.rawValue.hashValue) { b in
            Text("\(b.segment.rawValue), \(b.task.rawValue): \(fmt(b.bound)) px over \(b.points) points")
              .foregroundStyle(Look.secondary)
          }
          Text("Calibration").font(Look.section)
          ForEach(report.summary.vernier, id: \.configuration) { v in
            Text(
              "\(v.configuration): bias \(fmt(v.bias.value)) px (95% \(fmt(v.bias.lower)) to \(fmt(v.bias.upper))), spread \(fmt(v.sigma)) px"
            )
          }
          let m = report.summary.matching
          Text("M0: known = \(fmt(m.offset)) + \(fmt(m.gain)) × matched; largest bias \(fmt(m.maxBias))")
            .foregroundStyle(Look.secondary)
          Text("Checks").font(Look.section)
          ForEach(report.checks, id: \.name) { c in checkLine(passed: c.passed, name: c.name, detail: c.detail) }
          ReportActions(model: model, profile: report.profile)
        }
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
          RowButton("Panel description…") { model.choosePanel() },
          profile.map { p in RowButton("Export profile…") { model.export(profile: p) } },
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

/// The report's line for a status cap: "Capped" in the capped colour, then the status it holds the profile at, its
/// reason and its detail.
func cappedLine(_ cap: StatusCap) -> StateLine {
  StateLine(
    word: "Capped", rest: " at \(cap.status.rawValue): \(cap.reason.rawValue). \(cap.detail)", colour: Look.capped)
}

/// The report's line for a check: Pass in the passed colour or Fail in the failed one, then the check's name and
/// detail.
func checkLine(passed: Bool, name: String, detail: String) -> StateLine {
  StateLine(word: passed ? "Pass" : "Fail", rest: " \(name): \(detail)", colour: passed ? Look.passed : Look.failed)
}

struct InspectorTab: View {
  @Bindable var model: AppModel

  var body: some View {
    // the outline's well a block apart from the buttons above it and the lines below it, as the report's estimate well
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
      ButtonRow(buttons: [RowButton("Open a profile…") { model.inspect() }])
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
  alert.addButton(withTitle: "Choose in Finder…")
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
