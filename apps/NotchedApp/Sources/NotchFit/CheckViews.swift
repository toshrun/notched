// The edge check's words, in SwiftUI: a card in the middle of the black screen, and a label by each corner the profile
// does not measure. The line itself is the window's picture; nothing here covers it.
import NotchFitCore
import NotchedCore
import Rigging
import SwiftUI

/// The mark of a segment in the summary.
func checkMark(_ entry: VisualCheckEntry) -> String {
  switch entry.result {
  case .fits: "fits"
  case .doesNotFit: entry.misfit.map { "does not fit: \($0.rawValue)" } ?? "does not fit"
  case .notChecked: "not checked"
  }
}

struct CheckCard: View {
  @ObservedObject var model: CheckModel
  static let width = 520.0
  /// What VoiceOver reads for the x.
  static let closeLabel = "Close the check"
  /// The question Esc asks while marks could be lost, and the buttons that answer it.
  static let quitQuestion = "Close the check?"
  static let quitNote = "Marks not yet saved are lost. Esc again closes; any other key goes on."
  static let quitActions = [KeyHint(keys: "esc", action: "Close"), KeyHint(keys: "⏎", action: "Keep checking")]

  var body: some View {
    let marking = model.marking
    let asking = marking.confirmingCancel && model.result == nil
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
      VStack(alignment: .leading, spacing: 3) {
        GroupHeading("Edge check").padding(.trailing, CardCloseButton.side + CardCloseButton.clearance)
        Text(model.header).font(.system(size: Size.secondary, design: .monospaced))
          .fixedSize(horizontal: false, vertical: true)
        Text(model.displayLine).font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
        styleLine
      }
      CardRule()
      if asking {
        quitView
      } else if let result = model.result {
        resultView(result)
      } else {
        phaseView(marking)
      }
    }
    .foregroundStyle(Palette.paper)
    .fitCard(width: Self.width)
    .cardClose(
      inset: NotchCard.padding, label: Self.closeLabel, help: "Close the check (esc)",
      action: { model.perform(.escape) })
  }

  private var styleLine: some View {
    let judging = model.style.forJudging
    return Text(edgeCheckStyleLabel(model.style))
      .font(.system(size: Size.secondary, weight: judging ? .regular : .semibold))
      .foregroundStyle(judging ? Palette.secondary : Palette.tagText)
      .fixedSize(horizontal: false, vertical: true)
  }

  private var quitView: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text(Self.quitQuestion).font(.system(size: Size.heading, weight: .semibold))
      Text(Self.quitNote).font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
        .fixedSize(horizontal: false, vertical: true)
      buttons(Self.quitActions)
    }
  }

  @ViewBuilder private func phaseView(_ marking: CheckMarking) -> some View {
    switch marking.phase {
    case .looking:
      if model.style.forJudging {
        Text("Look at the line, all the way round.").font(.system(size: Size.heading, weight: .semibold))
        bullets([
          "One continuous line, with no break.", "No unlit pixels between the line and the housing.",
          "No second line with a dark row between it and the first.", "No step where the cut-out meets the top edge.",
        ])
        if !model.labels.isEmpty {
          Text("A dashed corner is not measured by this profile and is not judged.")
            .font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
        }
        buttons([KeyHint(keys: "esc", action: "Close"), KeyHint(keys: "⏎", action: "Mark each segment")])
      } else {
        Text("Nothing is marked on a glow line.").font(.system(size: Size.heading, weight: .semibold))
        buttons([KeyHint(keys: "⏎ esc", action: "Close")])
      }
    case .marking:
      Text("Segment \(marking.index + 1) of \(marking.segments.count): \(marking.current?.spoken ?? "")")
        .font(.system(size: Size.heading, weight: .semibold))
      Text("The highlighted part of the line. Does it fit the housing?").font(.system(size: Size.secondary))
        .foregroundStyle(Palette.secondary)
      FlowKeys(
        keys: [
          KeyHint(keys: "F", action: "fits"), KeyHint(keys: "N", action: "does not fit"),
          KeyHint(keys: "space", action: "skip"), KeyHint(keys: "⌫", action: "back"),
        ])
    case .misfit:
      Text("\(marking.current?.spoken ?? "") does not fit. How?").font(.system(size: Size.heading, weight: .semibold))
      VStack(alignment: .leading, spacing: 4) {
        misfit("G", .gap)
        misfit("H", .hidden)
        misfit("D", .doubled)
        misfit("S", .step)
      }
      FlowKeys(keys: [KeyHint(keys: "⏎", action: "no misfit named"), KeyHint(keys: "⌫", action: "back")])
    case .summary:
      Text("Marks").font(.system(size: Size.heading, weight: .semibold))
      VStack(alignment: .leading, spacing: 3) {
        ForEach(Array(marking.entries.enumerated()), id: \.offset) { _, entry in
          HStack(alignment: .firstTextBaseline) {
            Text(entry.segment.spoken).font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
              .frame(width: 150, alignment: .leading)
            Text(checkMark(entry)).font(.system(size: Size.secondary, weight: .semibold))
          }
        }
      }
      Text("Saves to \(model.checksPath). A record is an opinion: it never changes the profile.")
        .font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
        .fixedSize(horizontal: false, vertical: true)
      buttons([KeyHint(keys: "esc", action: "Close"), KeyHint(keys: "⏎", action: "Save record")])
    }
  }

  @ViewBuilder private func resultView(_ result: CheckResult) -> some View {
    switch result {
    case .saved(let path):
      Text("Record saved").font(.system(size: Size.heading, weight: .semibold))
      Text(path).font(.system(size: Size.secondary, design: .monospaced)).fixedSize(horizontal: false, vertical: true)
      Text("The profile is unchanged.").font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
      buttons([KeyHint(keys: "⏎ esc", action: "Close")])
    case .failed(let reason):
      Text("Not saved").font(.system(size: Size.heading, weight: .semibold))
      Text(reason).font(.system(size: Size.secondary)).fixedSize(horizontal: false, vertical: true)
      Text("Nothing was written.").font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
      buttons([KeyHint(keys: "⏎ esc", action: "Close")])
    }
  }

  private func misfit(_ key: String, _ misfit: VisualCheckMisfit) -> some View {
    HStack(spacing: 8) {
      KeyCap(keys: key)
      Text("\(misfit.rawValue): \(misfit.seen)").font(.system(size: Size.secondary))
    }
  }

  private func bullets(_ lines: [String]) -> some View {
    VStack(alignment: .leading, spacing: 2) {
      ForEach(lines, id: \.self) {
        Text("· \($0)").font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
      }
    }
  }

  /// The card's buttons on their own row, bottom right, the last the primary; a click does what its key does: Esc for
  /// a button that closes, Return for the rest.
  private func buttons(_ hints: [KeyHint]) -> some View {
    HStack(spacing: 8) {
      Spacer(minLength: 0)
      ForEach(Array(hints.enumerated()), id: \.offset) { index, hint in
        Button(action: { model.perform(hint.keys == "esc" ? .escape : .confirm) }) {
          HStack(spacing: 5) {
            Text(hint.action)
            KeyCap(keys: hint.keys)
          }
        }
        .buttonStyle(CardButtonStyle(primary: index == hints.count - 1))
      }
    }
  }
}

/// A label by one corner the profile does not measure.
struct CornerLabel: View {
  let label: UnmeasuredCornerLabel
  static let width = 190.0

  var body: some View {
    Text(label.text).font(.system(size: Size.caption)).foregroundStyle(Palette.secondary)
      .multilineTextAlignment(label.corner.isRight ? .trailing : .leading)
      .frame(width: Self.width)
      .fixedSize(horizontal: false, vertical: true)
  }
}

/// Everything in the window apart from the line: the card in the middle, and a label by each unmeasured corner.
struct CheckRootView: View {
  @ObservedObject var model: CheckModel
  /// How far a label stands in from the screen's edges, points: clear of the dashes.
  static let inset = 48.0

  var body: some View {
    ZStack {
      Color.clear
      CheckCard(model: model)
      ForEach(model.labels, id: \.corner) { label in
        CornerLabel(label: label)
          .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: Self.alignment(of: label.corner))
          .padding(Self.inset)
      }
    }
  }

  static func alignment(of corner: ScreenCornerID) -> SwiftUI.Alignment {
    switch corner {
    case .topLeft: .topLeading
    case .topRight: .topTrailing
    case .bottomRight: .bottomTrailing
    case .bottomLeft: .bottomLeading
    }
  }
}
