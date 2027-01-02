// The Report tab as the drawings in docs/design/screens/ draw it (146.4–146.9): the sessions by day in a list at the
// left, and the selection's card at the right, drawn with the fit's parts. What the card shows is worked out from the
// model in `ReportCardState`, so a test reads the same chips, words and buttons the view draws and the keyboard reads.
import AppKit
import NotchFit
import NotchFitCore
import NotchedCore
import Rigging
import SwiftUI

/// What a button of the Report does.
enum ReportAction: Equatable, Sendable {
  case exportLogs, save, reduce, measureAgain, measure
}

/// One line of the card under its values: a chip, and the sentence beside it; a chip alone when every check passed
/// and nothing holds the status (146.8).
struct ReportLine: Equatable {
  var chip: MeasureChip
  var sentence: String?
}

/// Everything the Report's card shows, worked out from the model: its title and chip, a line, the values, the lines
/// with their chips, whether Details is offered, and the buttons of its bottom row, the filled one Return's.
struct ReportCardState {
  /// Which card it is.
  enum Face: Equatable {
    /// No session is listed.
    case empty
    /// The selection has no reduction: Reduce is its violet button.
    case notReduced
    /// The selection is being reduced.
    case reducing
    /// The selection could not be read or reduced.
    case notReducible
    /// The selection's report.
    case report
  }

  var face: Face
  var title: String
  /// The chip at the title's right.
  var chip: MeasureChip?
  /// The card's one line on a card with no report: what runs, why not, or what to do.
  var line: String?
  var lineIsProblem = false
  /// The report, when one shows.
  var digest: ReportDigest?
  var outline: OutlineDrawing?
  var rows: [ValueRow] = []
  var lines: [ReportLine] = []
  /// Why the last save could not be written, under the lines.
  var saveFailure: String?
  /// Whether the Details row is offered, above the buttons.
  var offersDetails = false
  /// The bottom row's buttons, at the right, the filled one last.
  var buttons: [CardButton<ReportAction>] = []

  /// The empty card's title and line, as report-empty draws them.
  static let emptyTitle = "No sessions yet"
  static let emptyLine = "A finished Measure session shows up here."

  /// The card for `model` now, the Reducing chip's ring turning unless `reduceMotion`.
  @MainActor init(model: AppModel, reduceMotion: Bool = false) {
    let exportLogs = CardButton(
      ButtonName.exportLogs.title, key: "L", works: !model.selected.isEmpty, action: ReportAction.exportLogs)
    let id = model.selectionModelIdentifier ?? model.report?.profile?.key.modelIdentifier
    title = id.map(model.macTitle) ?? model.macName ?? MeasureWindowTab.report.title
    guard !model.logs.isEmpty else {
      face = .empty
      title = Self.emptyTitle
      line = Self.emptyLine
      buttons = [CardButton(MeasureWindowTab.measure.title, key: nil, primary: true, action: .measure)]
      return
    }
    let reduce = CardButton(
      ButtonName.reduce.title, key: nil, primary: true,
      works: !model.selected.isEmpty && model.reducingSelection == nil, action: ReportAction.reduce)
    if model.reducingSelected {
      face = .reducing
      chip = MeasureChip(text: "Reducing", icon: .ring, tint: .display, spinning: !reduceMotion)
      line = "Reducing \(model.selectionName). This takes a moment."
      buttons = [exportLogs, reduce]
    } else if let failure = model.reductionFailureLine {
      face = .notReducible
      chip = MeasureChip(text: "Not reduced", icon: .cross, tint: .failed)
      line = failure
      lineIsProblem = true
      buttons = [exportLogs, reduce]
    } else if let report = model.report {
      face = .report
      let digest = ReportDigest(report, layouts: model.reportLayouts)
      self.digest = digest
      let outline = OutlineDrawing(report)
      self.outline = outline.isEmpty ? nil : outline
      rows = digest.rows
      chip = Self.chip(digest)
      lines = Self.lines(digest)
      saveFailure = model.saveFailure
      offersDetails = true
      buttons = Self.reportButtons(digest, hasProfile: report.profile != nil, exportLogs: exportLogs)
    } else {
      face = .notReduced
      line = model.reduceBlocked ?? "Reduce \(model.selectionName) to see its report."
      buttons = [exportLogs, reduce]
    }
  }

  /// The chip by the title (146.8): "n failed" in red when checks failed, else Held in grey when a cap holds the
  /// status, else the status in green; "No profile" in grey when the report has none and nothing failed.
  static func chip(_ digest: ReportDigest) -> MeasureChip {
    if digest.failedCount > 0 { return MeasureChip(text: "\(digest.failedCount) failed", icon: .cross, tint: .failed) }
    if !digest.caps.isEmpty { return MeasureChip(text: "Held", icon: .ring, tint: .unselected) }
    guard digest.status != nil else { return MeasureChip(text: digest.title, icon: .ring, tint: .unselected) }
    return MeasureChip(text: digest.title, icon: .tick, tint: .passed)
  }

  /// The lines under the values (146.8): each cap with Held, each failed check with Fail, then the checks that passed
  /// with Pass; when every check passed and nothing holds the status, one chip that counts them, alone.
  static func lines(_ digest: ReportDigest) -> [ReportLine] {
    let passed = MeasureChip(text: "Pass", icon: .tick, tint: .passed)
    if digest.caps.isEmpty && digest.failedCount == 0 {
      guard digest.passedCount > 0 else { return [] }
      return [ReportLine(chip: MeasureChip(text: counted(digest.passedCount, "check"), icon: .tick, tint: .passed))]
    }
    let held = digest.held.map {
      ReportLine(chip: MeasureChip(text: "Held", icon: .ring, tint: .unselected), sentence: $0)
    }
    let failed = digest.failed.map {
      ReportLine(chip: MeasureChip(text: "Fail", icon: .cross, tint: .failed), sentence: $0)
    }
    return held + failed + (digest.passed.map { [ReportLine(chip: passed, sentence: $0)] } ?? [])
  }

  /// A button's help text: the name it had before, for Save and Reduce (146.11).
  static func help(_ action: ReportAction) -> String? {
    switch action {
    case .save: ButtonName.exportProfile.help
    case .reduce: ButtonName.reduce.help
    default: nil
    }
  }

  /// The report's buttons (146.8): Measure again when a `range` check failed, Export logs, and Save, the violet one,
  /// off when a check failed or there is no profile to save.
  static func reportButtons(_ digest: ReportDigest, hasProfile: Bool, exportLogs: CardButton<ReportAction>)
    -> [CardButton<ReportAction>]
  {
    let save = CardButton(
      ButtonName.exportProfile.title, key: nil, primary: true, works: hasProfile && digest.failedCount == 0,
      action: ReportAction.save)
    let again = CardButton("Measure again", key: "M", action: ReportAction.measureAgain)
    return (digest.rangeFailed ? [again] : []) + [exportLogs, save]
  }

  /// The button the key typed as `characters`, or Return (`isReturn`), presses on this card, as its keycaps say.
  func action(isReturn: Bool, characters: String?) -> ReportAction? {
    CardButton.action(of: buttons, isReturn: isReturn, characters: characters)
  }
}

/// What the Report's buttons do to the model; Measure and Measure again open the Measure tab.
@MainActor func performReport(_ action: ReportAction, on model: AppModel) {
  switch action {
  case .exportLogs: model.exportLogs()
  case .save: if let profile = model.report?.profile { model.export(profile: profile) }
  case .reduce: model.reduceSelected()
  case .measureAgain, .measure: model.windowTab = .measure
  }
}

/// The Report tab: with no session, the empty card; else the list at the left and the selection's card beside it.
struct ReportTab: View {
  @Bindable var model: AppModel
  /// Reduce Motion as a test or a picture sets it; nil follows the system.
  var reduceMotion: Bool?

  var body: some View {
    Group {
      if model.logs.isEmpty {
        ReportCard(model: model, reduceMotion: reduceMotion)
      } else {
        HStack(alignment: .top, spacing: RiggingNotched.Space.s4) {
          SessionList(model: model)
          ReportCard(model: model, reduceMotion: reduceMotion)
        }
      }
    }
    .onAppear { model.selectNewestIfNone() }
    .onChange(of: model.logs) { model.selectNewestIfNone() }
  }
}

/// The sessions, each by its day and its finished parts (146.4), on one row-fill pane; the selected ones on the fit's
/// button fill. A click selects a row, ⌘ or ⇧ with it adds the row; ↑ and ↓ move the selection, ⇧ with them extends
/// it. After `Look.listRowsShown` rows the list scrolls.
struct SessionList: View {
  @Bindable var model: AppModel

  var body: some View {
    let rows = model.sessionRows
    let list = VStack(spacing: RiggingNotched.Space.s1) {
      ForEach(rows, id: \.url) { row in rowView(row) }
    }
    .padding(RiggingNotched.Space.s2)
    Group {
      if rows.count > Look.listRowsShown {
        let shown = Double(Look.listRowsShown)
        ScrollView { list }
          .frame(
            height: shown * Look.sessionRowHeight + (shown - 1) * RiggingNotched.Space.s1 + 2 * RiggingNotched.Space.s2)
      } else {
        list
      }
    }
    .frame(width: Look.listWidth)
    .background(RoundedRectangle(cornerRadius: NotchedRadius.pane, style: .continuous).fill(Look.rowFill))
    .background { ListKeys(model: model) }
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Sessions")
  }

  private func rowView(_ row: SessionRow) -> some View {
    let selected = model.selected.contains(row.url)
    return Button {
      let flags = NSApp.currentEvent?.modifierFlags ?? []
      if flags.contains(.command) || flags.contains(.shift) {
        model.selected.formSymmetricDifference([row.url])
      } else {
        model.selected = [row.url]
      }
    } label: {
      VStack(alignment: .leading, spacing: RiggingNotched.Space.s1) {
        Text(row.title).font(.system(size: Size.body, weight: .semibold)).foregroundStyle(Palette.paper)
          .lineLimit(1).truncationMode(.tail)
        Text(row.detail).font(.system(size: Size.secondary)).secondaryInk().lineLimit(1)
      }
      .padding(.horizontal, RiggingNotched.Space.s3)
      .frame(maxWidth: .infinity, minHeight: Look.sessionRowHeight, alignment: .leading)
      .background {
        if selected {
          RoundedRectangle(cornerRadius: RiggingNotched.Radius.card, style: .continuous).fill(Look.selection)
            .windowPart(.selectedRow)
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(row.title), \(row.detail)")
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}

/// The list's keys: ↑ and ↓ move the selection, ⇧ with them extends it (146.11).
private struct ListKeys: View {
  let model: AppModel

  var body: some View {
    // one key each way: an arrow's shortcut matches with or without ⇧, so the keyboard says which it was
    ZStack {
      KeyPress(key: "↑") { model.moveSelection(by: -1, extending: Self.shifted) }
      KeyPress(key: "↓") { model.moveSelection(by: 1, extending: Self.shifted) }
    }
  }

  /// Whether ⇧ is held down.
  private static var shifted: Bool { NSEvent.modifierFlags.contains(.shift) }
}

/// The selection's card, or the empty one: the title and its chip, then what the face shows, and the buttons at the
/// bottom right, the filled one Return's. Tab opens and closes Details.
struct ReportCard: View {
  @Bindable var model: AppModel
  var reduceMotion: Bool?
  /// The Copy chip shown as under the pointer, for a picture.
  var commandHovered = false
  @Environment(\.accessibilityReduceMotion) private var systemReduceMotion

  var body: some View {
    let state = ReportCardState(model: model, reduceMotion: reduceMotion ?? systemReduceMotion)
    if state.face == .empty {
      empty(state)
    } else {
      card(state)
    }
  }

  private func press(_ action: ReportAction) { performReport(action, on: model) }

  private func buttonRow(_ state: ReportCardState) -> some View {
    HStack(spacing: RiggingNotched.Space.s2) {
      Spacer(minLength: 0)
      ForEach(state.buttons, id: \.title) { button in
        CardKeyButton(button: button, keysLive: true, help: ReportCardState.help(button.action), press: press)
      }
    }
  }

  /// No session yet: the words in the middle, and Measure, which opens the Measure tab, at the bottom right.
  private func empty(_ state: ReportCardState) -> some View {
    VStack(spacing: RiggingNotched.Space.s3) {
      VStack(spacing: RiggingNotched.Space.s3) {
        Text(state.title).partText(.title)
        if let line = state.line { Text(line).font(.system(size: Size.body)).secondaryInk() }
      }
      .frame(maxWidth: .infinity)
      .padding(.vertical, RiggingNotched.Space.s6 + RiggingNotched.Space.s4)
      buttonRow(state)
    }
  }

  private func card(_ state: ReportCardState) -> some View {
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
      HStack(alignment: .center, spacing: RiggingNotched.Space.s3) {
        Text(state.title).partText(.title).lineLimit(1).truncationMode(.tail)
        Spacer(minLength: 0)
        if let chip = state.chip { Chip(text: chip.text, icon: chip.icon, tint: chip.tint, spinning: chip.spinning) }
      }
      if let line = state.line {
        Text(line).font(.system(size: Size.body))
          .foregroundStyle(state.lineIsProblem ? Palette.onFailedTint : Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
      if let digest = state.digest { report(state, digest) }
      buttonRow(state)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private func report(_ state: ReportCardState, _ digest: ReportDigest) -> some View {
    if !model.reportDetailsOpen, let outline = state.outline { PartOutline(drawing: outline) }
    ForEach(state.rows, id: \.label) { PartValueRow(label: $0.label, part: $0.part, value: $0.value, bound: $0.bound) }
    if model.reportDetailsOpen {
      ReportDetailsBody(
        digest: digest, logs: model.selectedLogs, exportedPath: model.exportedPath, commandHovered: commandHovered)
    } else if !state.lines.isEmpty {
      Grid(
        alignment: .leadingFirstTextBaseline, horizontalSpacing: RiggingNotched.Space.s3,
        verticalSpacing: RiggingNotched.Space.s3
      ) {
        ForEach(Array(state.lines.enumerated()), id: \.offset) { _, line in
          GridRow {
            Chip(text: line.chip.text, icon: line.chip.icon, tint: line.chip.tint)
            if let sentence = line.sentence {
              Text(sentence).font(.system(size: Size.body)).foregroundStyle(Palette.paper)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
          }
        }
      }
    }
    if let failure = state.saveFailure {
      Text(failure).font(.system(size: Size.body)).foregroundStyle(Palette.onFailedTint)
        .fixedSize(horizontal: false, vertical: true)
    }
    Disclosure(title: "Details", isOpen: model.reportDetailsOpen, hint: "Key Tab") {
      model.reportDetailsOpen.toggle()
    }
    .background { KeyPress(key: "⇥") { model.reportDetailsOpen.toggle() } }
  }
}

/// A value of the Report's or the Inspector's card: its part's dot and label at the left, the value and its bound, if
/// any, at the right.
struct PartValueRow: View {
  let label: String
  let part: PartColour
  let value: String
  var bound: String? = nil

  var body: some View {
    HStack(spacing: RiggingNotched.Space.s2) {
      Circle().fill(part.colour).frame(width: Look.stateDot, height: Look.stateDot).windowPart(.dot(label))
      Text(label).partText(.rowLabel)
      Spacer(minLength: RiggingNotched.Space.s3)
      Text(value).partText(.rowValue).monospacedDigit()
      if let bound { Text(bound).partText(.note).monospacedDigit() }
    }
    .accessibilityElement(children: .combine)
  }
}

/// What Details holds on the report's card (146.9): each check with its chip, name and detail; every other line of the
/// report in a box that scrolls; the sessions' files; after a save, the command that sends the profile and its folder;
/// then what it holds, counted.
struct ReportDetailsBody: View {
  let digest: ReportDigest
  let logs: [URL]
  let exportedPath: String?
  var commandHovered = false

  /// Every line of `digest` but its checks and their heading, in order: the checks are rows of their own above the
  /// box.
  nonisolated static func boxLines(_ digest: ReportDigest) -> [DetailLine] {
    digest.details.filter {
      if case .check = $0.role { return false }
      return $0.text != "Checks"
    }
  }

  /// The box's lines, word for word and to a thousandth of a pixel.
  private var box: some View {
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s1) {
      ForEach(Self.boxLines(digest)) { line in
        Text(line.text).font(.system(size: Size.secondary, weight: line.role.isHeading ? .semibold : .regular))
          .foregroundStyle(line.role.isHeading ? Palette.paper : Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
          .frame(maxWidth: .infinity, alignment: .leading)
      }
    }
    .padding(RiggingNotched.Space.s3)
    .textSelection(.enabled)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
      Grid(
        alignment: .leadingFirstTextBaseline, horizontalSpacing: RiggingNotched.Space.s3,
        verticalSpacing: RiggingNotched.Space.s3
      ) {
        ForEach(Array(digest.checks.enumerated()), id: \.offset) { _, check in
          GridRow {
            Chip(
              text: checkWord(check.passed), icon: check.passed ? .tick : .cross, tint: check.passed ? .passed : .failed
            )
            Text(
              "\(Text(ReportDigest.checkTitle(check.name)).foregroundStyle(Palette.paper))  \(Text(check.detail).foregroundStyle(Palette.secondary))"
            )
            .font(.system(size: Size.body)).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
          }
        }
      }
      CappedHeight(cap: Look.detailsBoxHeight) {
        // measured, not drawn: the box is as high as its lines, up to the cap
        box.hidden()
        ScrollView { box }
      }
      .background(RoundedRectangle(cornerRadius: RiggingNotched.Radius.card, style: .continuous).fill(Look.wellFill))
      Text(logs.map(\.lastPathComponent).joined(separator: ", ")).partText(.path).lineLimit(1)
        .truncationMode(.middle).textSelection(.enabled)
      if let path = exportedPath {
        // the folder a subtext under its command, 4 pt below it
        VStack(alignment: .leading, spacing: RiggingNotched.Space.s1) {
          CommandBlock(command: contributeCommand(path: path), hovered: commandHovered)
          Text("in \(Text(exportFolder(path: path)).italic())").font(.system(size: Size.secondary))
            .foregroundStyle(Palette.secondary).textSelection(.enabled)
        }
      }
      Text(digest.detailsMeta).font(.system(size: Size.secondary)).secondaryInk()
    }
  }
}

extension DetailLine.Role {
  /// Whether the line heads a group or states the status.
  var isHeading: Bool {
    switch self {
    case .title, .heading: true
    default: false
    }
  }
}

/// A box as high as its content asks, at most `cap`: its first view is the content, measured and not drawn, and its
/// second the content in a scroll view, which scrolls once the content passes the cap.
struct CappedHeight: Layout {
  let cap: Double

  func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
    guard let content = subviews.first else { return .zero }
    let ideal = content.sizeThatFits(ProposedViewSize(width: proposal.width, height: nil))
    return CGSize(width: proposal.width ?? ideal.width, height: min(ideal.height, cap))
  }

  func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
    for view in subviews { view.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
  }
}
