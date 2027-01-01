// A notch fit's cards, as docs/design/screens/ draws them: one card per part of the Notch step and per pair of screen
// corners (notchfit-box, notchfit-corners, notchfit-shoulders, notchfit-detail, screen-corners,
// screen-corners-bottom), and Save (review). Each is 600 pt wide and as high as what it holds, drawn from the parts in
// Parts.swift; the words are the session's (`FitSession.stepCard`, `FitSession.saveCard`).
import NotchFitCore
import NotchedCore
import Rigging
import SwiftUI

/// The x at a fit card's top right: Esc's, which asks before leaving. No card shows an esc keycap; the key still works.
private struct FitCardClose: ViewModifier {
  let perform: (FitKey) -> Void
  func body(content: Content) -> some View {
    content.cardClose(inset: NotchCard.padding, label: "Close", help: "Leave the fit", hint: "Key Escape") {
      perform(.escape)
    }
  }
}

/// The card of a part of the Notch step, or of a pair of screen corners: the step row; the value with its keys, and its
/// preview at the right; then More and the buttons. More opens under the keys, in their column.
struct StepCardView: View {
  let card: StepCard
  var moreOpen = false
  var toggle: () -> Void = {}
  var perform: (FitKey) -> Void = { _ in }
  /// Every fit card's width, Save's too: the drawings' card (docs/design/screens/README.md, "Parts").
  nonisolated static let width = 600.0
  /// Between the step row, the value with its preview, and the buttons.
  static let spacing = RiggingNotched.Space.s4

  var body: some View {
    VStack(alignment: .leading, spacing: Self.spacing) {
      FitStepRow(steps: card.steps)
      HStack(alignment: .center, spacing: RiggingNotched.Space.s5) {
        ValueBlock(
          label: card.label, colour: card.colour, value: card.value,
          hints: card.hints + (moreOpen ? card.more : []))
        Spacer(minLength: 0)
        switch card.preview {
        case .notch: OutlinePreview()
        case .screenCorner(let pair): ScreenCornerPreview(pair: pair)
        }
      }
      HStack(spacing: RiggingNotched.Space.s2) {
        if !card.more.isEmpty { Disclosure(title: "More", isOpen: moreOpen, action: toggle) }
        ActionRow(actions: card.actions, perform: perform)
      }
    }
    .foregroundStyle(Palette.paper)
    .fitCard(width: Self.width)
    .accessibilityElement(children: .contain).accessibilityLabel(card.label)
    .modifier(FitCardClose(perform: perform))
  }
}

/// Save: the step row; the notch's outline at the left, and at the right the title with its chip, one row per value,
/// and what saving replaces; then Details and the buttons. Details opens above the buttons with the file's path, a
/// Finder button that does what F does, and the lines the card leaves out.
struct SaveCardView: View {
  let card: SaveCard
  /// The file the fit saves to, as shown.
  let path: String
  var detailsOpen = false
  var toggle: () -> Void = {}
  var perform: (FitKey) -> Void = { _ in }
  /// A value's row, as review.svg spaces them.
  static let rowHeight = 20.0
  /// The button in Details: F's.
  nonisolated static let finder = KeyHint(keys: "F", action: "Finder")

  var body: some View {
    VStack(alignment: .leading, spacing: StepCardView.spacing) {
      FitStepRow(steps: card.steps)
      HStack(alignment: .center, spacing: RiggingNotched.Space.s5) {
        OutlinePreview()
        values
      }
      if detailsOpen { details }
      HStack(spacing: RiggingNotched.Space.s2) {
        Disclosure(title: "Details", isOpen: detailsOpen, action: toggle)
        ActionRow(actions: card.actions, perform: perform)
      }
    }
    .foregroundStyle(Palette.paper)
    .fitCard(width: StepCardView.width)
    .accessibilityElement(children: .contain).accessibilityLabel(card.title)
    .modifier(FitCardClose(perform: perform))
  }

  /// The title and its chip, a row per value, and the note.
  private var values: some View {
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s2) {
      HStack(spacing: RiggingNotched.Space.s2) {
        Text(card.title).partText(.title)
        Spacer(minLength: 0)
        Chip(text: card.chip, icon: .tick, tint: .handFit)
      }
      ForEach(card.rows, id: \.label) { row in
        HStack(spacing: RiggingNotched.Space.s2) {
          Circle().fill(row.colour.colour).frame(width: ValueBlock.dot, height: ValueBlock.dot)
          Text(row.label).partText(.rowLabel)
          Spacer(minLength: RiggingNotched.Space.s2)
          Text(row.value).partText(.rowValue).monospacedDigit().lineLimit(1)
        }
        .frame(height: Self.rowHeight)
        .accessibilityElement(children: .ignore).accessibilityLabel("\(row.label), \(row.value)")
      }
      if let note = card.note {
        Text(note).partText(.note).fixedSize(horizontal: false, vertical: true)
      }
    }
  }

  /// The path with Finder at its right, then the lines behind Details.
  private var details: some View {
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s2) {
      HStack(spacing: RiggingNotched.Space.s2) {
        Text(path).partText(.path).lineLimit(1).truncationMode(.middle)
        Spacer(minLength: 0)
        KeyButton(hint: Self.finder, perform: perform)
      }
      ForEach(Array(card.details.enumerated()), id: \.offset) { _, line in
        Text(line).partText(.note).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}
