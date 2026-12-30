// The Results screen: one card under the notch, the files saved for this Mac as the home screen's rows, with Reveal in
// Finder and Start over. Start over asks once, on the same card, before it removes anything.
import AppKit
import NotchFit
import NotchedCore
import Rigging
import SwiftUI

struct ResultsCard: View {
  let state: ResultsState
  var act: (ResultsKeyAction) -> Void = { _ in }

  /// The words on the buttons.
  static let homeTitle = "Home"
  static let revealTitle = "Reveal in Finder"
  static let startOverTitle = "Start over"
  static let keepTitle = "Keep"

  /// What the card says when no file is saved.
  static let emptyNote = "Nothing is saved for this Mac yet. Fit the outline to save a seed."

  var body: some View {
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
      VStack(alignment: .leading, spacing: 3) {
        GroupHeading("Results")
        Text(state.name).font(.system(size: Size.heading, weight: .semibold))
          .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
      }
      CardRule()
      if state.asking { question } else { list }
      if let notice = state.notice {
        Text(notice).font(.system(size: Size.secondary)).fixedSize(horizontal: false, vertical: true)
      }
      buttons.padding(.top, RiggingNotched.Space.s1)
    }
    .foregroundStyle(Palette.paper)
    .fitCard(width: HomeCard.width)
  }

  private var list: some View {
    VStack(alignment: .leading, spacing: 5) {
      GroupHeading("Files")
      if state.rows.isEmpty {
        Text(Self.emptyNote).font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
      } else {
        VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
          ForEach(Array(state.shownRows.enumerated()), id: \.offset) { _, row in
            CardRow(
              title: row.kind.title, state: row.state, date: row.date, detail: row.goodFor,
              file: row.file.lastPathComponent, reason: row.unreadable)
          }
          if state.hiddenCount > 0 {
            Text(Self.moreNote(state.hiddenCount)).font(.system(size: Size.secondary))
              .foregroundStyle(Palette.secondary).fixedSize(horizontal: false, vertical: true)
          }
        }
      }
    }
  }

  /// What the card says of the rows it does not draw.
  static func moreNote(_ count: Int) -> String {
    "and \(count) more. Reveal in Finder selects them all."
  }

  /// What Start over removes and what it keeps, before it does anything.
  private var question: some View {
    VStack(alignment: .leading, spacing: 10) {
      TagPill(text: "Start over")
      Text("Remove these files?").font(.system(size: Size.heading, weight: .semibold))
      VStack(alignment: .leading, spacing: 2) {
        ForEach(state.removedNames, id: \.self) { name in
          Text(name).font(.system(size: Size.caption, design: .monospaced))
            .lineLimit(1).truncationMode(.middle)
        }
      }
      VStack(alignment: .leading, spacing: 2) {
        GroupHeading("Kept")
        ForEach(ResultsState.kept, id: \.self) { line in
          Text(line).font(.system(size: Size.secondary)).foregroundStyle(Palette.secondary)
            .fixedSize(horizontal: false, vertical: true)
        }
      }
    }
  }

  /// On their own row, bottom right, the primary rightmost.
  private var buttons: some View {
    HStack(spacing: 8) {
      Spacer(minLength: 0)
      if state.asking {
        KeyedButton(title: Self.startOverTitle, key: "⏎", label: Self.startOverTitle) { act(.startOver) }
        KeyedButton(title: Self.keepTitle, key: "esc", primary: true, label: Self.keepTitle) { act(.keep) }
      } else {
        KeyedButton(title: Self.homeTitle, key: "esc", primary: state.rows.isEmpty, label: Self.homeTitle) {
          act(.home)
        }
        if state.canStartOver {
          KeyedButton(title: Self.startOverTitle, key: "S", label: Self.startOverTitle) { act(.startOver) }
        }
        if !state.rows.isEmpty {
          KeyedButton(title: Self.revealTitle, key: "R", primary: true, label: Self.revealTitle) { act(.reveal) }
        }
      }
    }
  }
}
