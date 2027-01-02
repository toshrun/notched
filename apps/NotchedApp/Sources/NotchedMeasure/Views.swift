// The Measure step's window: the Measure card (MeasureCard.swift), the report, and the inspector. No view edits a result
// by hand.
import AppKit
import NotchFit
import NotchFitCore
import NotchedCore
import NotchedDesign
import Rigging
import SwiftUI

extension View {
  /// The space the window leaves round its tabs, so no tab's content touches the window's edge.
  func windowInset() -> some View { padding() }
}

/// The window's tabs, each with the width the window takes on it (254.10).
enum MeasureWindowTab: Hashable, CaseIterable {
  case measure, report, inspector

  /// The window's width on the tab: 640pt on Measure, 760pt on Report and Inspector, whose list and report need it.
  var width: Double { self == .measure ? 640 : 760 }
}

struct ContentView: View {
  @Bindable var model: AppModel

  /// The tab showing, kept by the model so the window can size itself to it.
  private var tab: MeasureWindowTab { model.windowTab }

  var body: some View {
    // the tab bar the window's padding in from its edges and below its title bar, the tab a block below the bar, as
    // the drawings set them
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s4) {
      MeasureTabBar(tab: $model.windowTab)
      switch tab {
      case .measure: MeasureTab(model: model)
      case .report: ReportTab(model: model)
      case .inspector: InspectorTab(model: model)
      }
    }
    .padding(NotchCard.padding)
    .frame(width: tab.width, alignment: .topLeading)
    .coordinateSpace(name: windowSpace)
    .measureLook()
    // the window is as high as the tab's card on every tab, so it leaves no empty band and cannot be smaller (146.1)
    .fixedSize(horizontal: false, vertical: true)
    .alert(
      model.message ?? "", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })
    ) {
      Button("OK") { model.message = nil }
    }
  }
}

/// Details' line about the stripe order the report's logs assumed, one layout a log, and that the stated error allows
/// `SubpixelLayout.stripeOrderAllowance` for it. Logs that assumed different layouts, or none, say only that it was
/// assumed.
func stripeOrderLine(_ layouts: [SubpixelLayout]) -> String {
  let allowance = "the error allows \(SubpixelLayout.stripeOrderAllowance) px"
  // an evenly lit pixel (apertures filling it) names no stripes; read from the apertures, as a log writes its weights
  // to three decimals
  let orders = Set(layouts.map { $0.apertureWidth >= 1 && $0.apertureHeight >= 1 ? nil : $0.order.rawValue })
  guard orders.count == 1, let order = orders.first else {
    return "Stripe order: assumed per session, not checked; \(allowance) on the sides"
  }
  guard let order else { return "Stripe order: none assumed (an evenly lit pixel); \(allowance) on the sides" }
  return "Stripe order: \(order) assumed, not checked; \(allowance) for the other order on the sides"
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

/// A value row of the report's card (146.7): its part's dot and label, the value to a tenth of a pixel with its unit,
/// "370.4px", and its bound, the larger side of its 95% interval, "±0.6", or what it means.
struct ValueRow: Equatable {
  let label: String
  /// The part whose colour the row's dot takes.
  let part: PartColour
  let value: String
  let bound: String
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
  /// Details' line about the stripe order the logs assumed (`stripeOrderLine`).
  let stripeOrder: String
  /// The segment of each point whose match lies outside its stimulus range, one entry a point.
  let outOfRange: [ContourSegment]
  /// The contour's height, px, and the bound of its lower edge, the bottom segment's for a notch and the larger of the
  /// top and bottom ones for a hole; nil when the report has no profile, or no such bound.
  var height: Double? = nil
  var heightBound: Double? = nil
  /// The depth of the lower corners, px: the mean height of the two lower-corner segments; and the larger bound of
  /// the two corners. Nil for a hole, with no profile, or no bound.
  var cornerDepth: Double? = nil
  var cornerBound: Double? = nil

  /// The summary's title: the profile's status, capitalised, or "No profile".
  var title: String { status.map { capitalised($0.rawValue) } ?? "No profile" }

  /// What the evidence supports and, when caps hold the status lower, how many and at what.
  var standing: String {
    let supports = "The evidence supports \(eligible.rawValue)."
    guard let held = caps.map(\.status).min() else { return supports }
    let things = caps.count == 1 ? "thing holds" : "things hold"
    return supports + " \(capitalised(countWord(caps.count))) \(things) it at \(held.rawValue)."
  }

  /// The four values that matter, each to a tenth of a pixel with its bound (146.7): the width and the centre, the
  /// height and the depth of the corners. A row is left out when the report has no such value or no bound for it, and
  /// a hole has no corners. The centre's bound says whether a notch is centred on the panel (p ≥ 0.05) when the
  /// centring was tested; a hole's, or an untested notch's, is its ±.
  var rows: [ValueRow] {
    var out: [ValueRow] = []
    if let w = width {
      out.append(ValueRow(label: "Width", part: .notch, value: inPixels(w.value), bound: plusMinus(w)))
    }
    if let c = centre {
      let meaning =
        drawsNotchFacts(kind: kind) && centringTested ? (centredP >= 0.05 ? "centred" : "off centre") : plusMinus(c)
      out.append(ValueRow(label: "Centre", part: .screenCorners, value: inPixels(c.value), bound: meaning))
    }
    if let h = height, let b = heightBound {
      out.append(ValueRow(label: "Height", part: .notch, value: inPixels(h), bound: plusMinus(b)))
    }
    if drawsNotchFacts(kind: kind), let d = cornerDepth, let b = cornerBound {
      out.append(ValueRow(label: "Corner depth", part: .lowerCorners, value: inPixels(d), bound: plusMinus(b)))
    }
    return out
  }

  /// How many checks passed.
  var passedCount: Int { checks.filter(\.passed).count }

  /// How many checks failed.
  var failedCount: Int { checks.count - passedCount }

  /// Whether a `range` check failed, of the one session or of any of several: the one failure the card has a button
  /// for, Measure again (146.8).
  var rangeFailed: Bool { checks.contains { !$0.passed && Self.split($0.name).base == "range" } }

  /// A check's name as Details lists it, in words: "Matching bias", "Range (session 2)"; a name the table does not
  /// know, its words with a capital.
  static func checkTitle(_ name: String) -> String {
    let (base, session) = split(name)
    let words =
      switch base {
      case "vernier-precision": "Precision"
      default: capitalised(base.replacingOccurrences(of: "-", with: " "))
      }
    return session.map { "\(words) (session \($0))" } ?? words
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
    lines.append((.subdued, stripeOrder))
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
  /// `report`'s facts, with the subpixel layout each of its logs assumed.
  init(_ report: ObserverReport, layouts: [SubpixelLayout]) {
    let checks = report.checks.map { CheckFact(name: $0.name, passed: $0.passed, detail: $0.detail) }
    let kind = reportKind(report)
    let segmentBounds = report.segmentBounds
    /// The largest bound of any of `segments`, by either task.
    func bound(_ segments: Set<ContourSegment>) -> Double? {
      segmentBounds.filter { segments.contains($0.segment) }.map(\.bound).max()
    }
    let ys = report.profile?.polygon.map(\.y) ?? []
    self.init(
      status: report.profile?.status, eligible: report.eligibleStatus, caps: report.statusCaps, checks: checks,
      width: report.summary.width, centre: report.summary.centre, centredP: report.centred.p,
      centringTested: Self.testsCentring(centre: report.summary.centre, checks: checks), kind: reportKind(report),
      bounds: report.segmentBounds.map {
        BoundFact(segment: $0.segment, task: $0.task, bound: $0.bound, points: $0.points)
      },
      vernier: report.summary.vernier, matching: report.summary.matching,
      stripeOrder: stripeOrderLine(layouts),
      outOfRange: report.estimates.filter { !$0.inRange }.map(\.point.segment),
      height: ys.max().flatMap { top in ys.min().map { top - $0 } },
      heightBound: kind == .hole ? bound([.holeTop, .holeBottom]) : bound([.bottom]),
      cornerDepth: kind == .hole ? nil : report.profile.flatMap(lowerCornerDepth),
      cornerBound: bound([.cornerLeft, .cornerRight]))
  }
}

/// The depth of a notch's lower corners, px: the mean height of its left and right lower-corner segments as
/// `contourShape` finds them; nil when it finds neither.
func lowerCornerDepth(_ profile: Profile) -> Double? {
  guard let shape = contourShape(profile) else { return nil }
  let polygon = profile.polygon
  let depths = [CurveSegment.Side.left, .right].compactMap { side -> Double? in
    let ys = polygon.indices.filter { shape.vertexSegments[$0].map { $0.kind == .corner && $0.side == side } ?? false }
      .map { polygon[$0].y }
    guard let low = ys.max(), let high = ys.min() else { return nil }
    return low - high
  }
  return depths.isEmpty ? nil : depths.reduce(0, +) / Double(depths.count)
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

/// A value in pixels to a tenth, its unit with no space: "370.4px".
func inPixels(_ v: Double) -> String { "\(tenth(v))px" }

/// A bound to a tenth: "±0.6".
func plusMinus(_ bound: Double) -> String { "±\(tenth(bound))" }

/// An interval's bound, the larger side of it, to a tenth: "±0.6".
func plusMinus(_ i: Interval) -> String { plusMinus(max(i.value - i.lower, i.upper - i.value)) }

/// What follows "Capped" in a cap's line.
func cappedRest(_ cap: StatusCap) -> String { " at \(cap.status.rawValue): \(cap.reason.rawValue). \(cap.detail)" }

/// A check's state word.
func checkWord(_ passed: Bool) -> String { passed ? "Pass" : "Fail" }

/// What follows a check's state word in its line.
func checkRest(name: String, detail: String) -> String { " \(name): \(detail)" }

/// What a button of the Inspector does.
enum InspectorAction: Equatable, Sendable {
  case open
}

struct InspectorTab: View {
  @Bindable var model: AppModel

  var body: some View {
    // the outline's well a block apart from the buttons above it and the lines below it, as the report's estimate well
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
      HStack {
        Spacer(minLength: 0)
        CardKeyButton(
          button: CardButton(ButtonName.openProfile.title, key: nil, primary: true, action: InspectorAction.open),
          keysLive: true, help: ButtonName.openProfile.help
        ) { _ in model.inspect() }
      }
      if let failure = model.inspectFailure { Text(failure).foregroundStyle(Look.failed) }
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
/// `Look.wellHeight`, so it leaves no empty band under a wide contour. It has no well: it sits under the Measure card's
/// Details, and a well there would be a card in a card. With no aspect, nothing to draw, nothing is drawn.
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
