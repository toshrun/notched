// The cards that are not the fit: why it cannot run, and the toast after a save.
import AppKit
import NotchFitCore
import Rigging
import SwiftUI

/// Why the fit cannot run, with what to do.
public struct EdgeCase: Equatable, Sendable {
  public var title: String
  public var tag: String
  public var body: String
  public var note: String
  /// Whether the card offers Displays settings.
  public var opensDisplaySettings: Bool

  /// This card as a paused fit shows it: what was set is kept and the fit goes on when the display is back.
  func pausingFit() -> EdgeCase {
    var edge = self
    edge.note +=
      " The fit is paused, not closed: what was set is kept, and it goes on at this stage when the display is back."
    return edge
  }

  public static let noNotch = EdgeCase(
    title: "No notch on this display", tag: "None reported",
    body:
      "macOS reports no safe area at the top of the built-in display, so there is no edge to fit. Notched draws nothing over the menu bar.",
    note:
      "Nothing is fitted against a guess. If this Mac has a hole in its screen instead, fit that: it starts from a typical size, and saves to its own hole file, never as a notch.",
    opensDisplaySettings: false)

  /// A Mac whose source states a hole, where macOS reports no rectangle: the hole fit is the one to run.
  public static let holeStated = EdgeCase(
    title: "A hole, and no rectangle reported", tag: "Hole stated",
    body:
      "macOS reports no safe area at the top of the built-in display, and a source states this Mac's cut-out is a hole. There is no notch to fit.",
    note:
      "The hole fit starts from a typical size, centred near the top, and saves to its own hole file. It is not verified on this hardware.",
    opensDisplaySettings: false)

  public static let noBuiltInDisplay = EdgeCase(
    title: "No built-in display", tag: "Lid closed",
    body:
      "The built-in display is not active, so there is no notch to fit. Open the lid and Notched shows its steps. An external display is never fitted.",
    note: "A closed lid counts as no built-in display.", opensDisplaySettings: false)

  public static let scaled = EdgeCase(
    title: "Switch to the default size", tag: "Scaled display mode",
    body:
      "The built-in display runs at a scaled size, so a 1 px dot would land across two panel pixels at part brightness and no edge can be judged to the pixel.",
    note:
      "Only the default size puts each framebuffer pixel on one panel pixel, the condition Notched Measure also sets. Fitting is blocked, not approximated. A saved profile is in panel pixels, so it serves every mode afterwards.",
    opensDisplaySettings: true)
}

struct EdgeCaseCard: View {
  let edge: EdgeCase
  var openSettings: () -> Void = {}
  var close: () -> Void = {}
  static let width = 448.0

  /// The space between the note and the buttons, as frames 05 and 06 leave it.
  static let buttonsGap = RiggingNotched.Space.s5

  var body: some View {
    VStack(alignment: .leading, spacing: Self.buttonsGap) {
      VStack(alignment: .leading, spacing: 10) {
        TagPill(text: edge.tag)
        Text(edge.title).font(.system(size: Size.heading, weight: .semibold))
        Text(edge.body).font(.system(size: Size.body)).fixedSize(
          horizontal: false, vertical: true)
        Text(edge.note).font(.system(size: Size.secondary)).secondaryInk().fixedSize(
          horizontal: false, vertical: true)
      }
      // on their own row, bottom right, the primary rightmost
      HStack(spacing: 8) {
        Spacer(minLength: 0)
        Button(action: close) {
          HStack(spacing: 5) {
            Text("Close")
            KeyCap(keys: "esc")
          }
        }.buttonStyle(CardButtonStyle(primary: !edge.opensDisplaySettings))
          .accessibilityLabel("Close").accessibilityHint("Key \(SpokenKey.name("esc")) or Return")
        if edge.opensDisplaySettings {
          Button("Open Displays Settings", action: openSettings).buttonStyle(CardButtonStyle(primary: true))
            .accessibilityHint("Card menu, Open Displays Settings")
        }
      }
    }
    .foregroundStyle(Palette.paper)
    .fitCard(width: Self.width)
    .accessibilityElement(children: .contain).accessibilityLabel(edge.title)
  }
}

/// A part of a card whose place a test measures, in the card's own coordinates.
public enum CardPart: Hashable, Sendable {
  case close
  /// A title that keeps clear of the close button, by its words.
  case title(String)
  /// A button of the row at the bottom, by the name it shows.
  case button(String)
}

/// Where the parts that report them sit, by part, in the `cardSpace` of the card.
public struct CardFrames: PreferenceKey {
  public static let defaultValue: [CardPart: CGRect] = [:]
  public static func reduce(value: inout [CardPart: CGRect], nextValue: () -> [CardPart: CGRect]) {
    value.merge(nextValue()) { $1 }
  }
}

/// The coordinate space of a whole card, its edge at the origin.
public let cardSpace = "card"

extension View {
  /// Reports this view's frame as `part` of its card (`CardFrames`).
  public func cardPart(_ part: CardPart) -> some View {
    background(
      GeometryReader { proxy in
        Color.clear.preference(key: CardFrames.self, value: [part: proxy.frame(in: .named(cardSpace))])
      })
  }

  /// The card's one close button, at its top right, `inset` from the top and the right edge: the card's own padding, so
  /// the x lines up with the buttons under it. Used on this view as the card's last modifier, so the edge is the card's.
  public func cardClose(
    inset: Double, label: String, help: String, hint: String = "", action: @escaping () -> Void
  ) -> some View {
    overlay(alignment: .topTrailing) {
      CardCloseButton(label: label, help: help, hint: hint, action: action).padding(inset)
    }
    .coordinateSpace(name: cardSpace)
  }
}

/// The close button both cards share: an x in a 20 pt circle.
public struct CardCloseButton: View {
  public static let side = 20.0
  /// The space a title beside it leaves clear of it.
  public static let clearance = 12.0
  let label: String
  let help: String
  let hint: String
  let action: () -> Void
  public init(label: String, help: String, hint: String = "", action: @escaping () -> Void) {
    self.label = label
    self.help = help
    self.hint = hint
    self.action = action
  }
  public var body: some View {
    Button(action: action) {
      Image(systemName: "xmark").font(.system(size: Size.caption, weight: .bold)).secondaryInk()
        .frame(width: Self.side, height: Self.side).background(Circle().fill(Palette.control))
    }
    .buttonStyle(.plain).accessibilityLabel(label).accessibilityHint(hint).help(help).cardPart(.close)
    // the button lies outside the card's own ink, so it takes the system's here
    .modifier(SystemInk())
  }
}

/// A card's button: a capsule 28 pt high; violet with ink text when primary, and a keycap in it on the accent; `dimmed`,
/// faint on the disabled fill, for one that cannot work now.
public struct CardButtonStyle: ButtonStyle {
  @Environment(\.ink) private var ink
  var primary = false
  var dimmed = false
  public init(primary: Bool = false, dimmed: Bool = false) {
    self.primary = primary
    self.dimmed = dimmed
  }
  public func makeBody(configuration: Configuration) -> some View {
    configuration.label.font(.system(size: Size.body, weight: .semibold))
      .foregroundStyle(dimmed ? ink.faint : primary ? Palette.ink : Palette.paper)
      .environment(\.onAccent, primary && !dimmed)
      .padding(.horizontal, 12).frame(height: 28)
      .background(
        Capsule(style: .continuous).fill(dimmed ? Palette.disabledFill : primary ? Palette.accent : Palette.control)
      )
      .opacity(configuration.isPressed ? 0.7 : 1)
  }
}

/// A tag: the accent tint with its text, as on an edge card (frames 05 and 06); `filled`, the accent itself with the
/// accent's ink, as on the toast (frame 07).
public struct TagPill: View {
  let text: String
  var filled = false
  public init(text: String, filled: Bool = false) {
    self.text = text
    self.filled = filled
  }
  public var body: some View {
    Text(text).font(.system(size: Size.secondary, weight: .semibold))
      .foregroundStyle(filled ? Palette.ink : Palette.tagText)
      .padding(.horizontal, 8).padding(.vertical, 2)
      .background(Capsule().fill(filled ? Palette.accent : Palette.noticeFill))
  }
}

/// What the toast says after a save.
struct SavedToast: Equatable {
  var model: String
  var width: Int
  /// A notch's depth, or a hole's height.
  var depth: Int
  /// Whether a hole was saved, to its own file apart from the seed.
  var hole = false
  /// How many screen corners the saved file states.
  var corners = 0
  /// Whether only the screen corners were saved, into the seed that was there, the notch as it was.
  var cornersAlone = false

  var title: String { cornersAlone ? "Screen corners saved" : (hole ? "Hole fit saved" : "Seed saved") }
  var tag: String { cornersAlone ? "Corners" : (hole ? "Hole" : "Seed") }
  var detail: String {
    let cornersText = corners == 0 ? "no screen corners set" : "\(corners) screen corner\(corners == 1 ? "" : "s") set"
    if cornersAlone { return "\(model) · \(cornersText)" }
    let own = "\(model) · hand fit\(hole ? ", hole" : "") · \(width) × \(depth) px"
    return corners == 0 ? own : "\(own) · \(cornersText)"
  }
  var note: String { cornersAlone ? Self.cornersNote : (hole ? Self.holeNote : Self.note) }
  static let cornersNote = "Saved in the seed. The notch is exactly as it was, and its date has not moved."
  static let note =
    "Below measured and not shown as the outline. \(SavedSeedNote.text). A Notched Measure session started from it measures the edge and reports its error."
  static let holeNote =
    "Saved beside the seeds as its own file, never as the display's seed. Notched Measure does not read it."
}

/// A toast: a card at the bottom right of the display, a tag, the detail, a note, and its actions at the right.
struct ToastCard: View {
  /// What VoiceOver reads for the x.
  static let closeLabel = "Close"
  let toast: SavedToast
  var openMeasure: () -> Void = {}
  var showInFinder: () -> Void = {}
  var close: () -> Void = {}
  static let width = 448.0

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      VStack(alignment: .leading, spacing: 6) {
        Text(toast.title).font(.system(size: Size.heading, weight: .semibold))
          .padding(.trailing, CardCloseButton.side + CardCloseButton.clearance)
        HStack(spacing: 8) {
          TagPill(text: toast.tag, filled: true)
          Text(toast.detail).font(.system(size: Size.secondary)).secondaryInk().monospacedDigit()
        }
      }
      Text(toast.note).font(.system(size: Size.secondary)).secondaryInk()
        .fixedSize(horizontal: false, vertical: true)
      // on their own row, bottom right, the primary rightmost
      HStack(spacing: 8) {
        Spacer(minLength: 0)
        Button("Show in Finder", action: showInFinder).buttonStyle(
          CardButtonStyle(primary: toast.hole || toast.cornersAlone)
        ).accessibilityHint("Card menu, Show Saved File in Finder")
        if !toast.hole && !toast.cornersAlone {
          Button("Open in Notched Measure", action: openMeasure).buttonStyle(CardButtonStyle(primary: true))
            .accessibilityHint("Card menu, Open in Notched Measure")
        }
      }
    }
    .foregroundStyle(Palette.paper)
    .glassCard(width: Self.width)
    .accessibilityElement(children: .contain).accessibilityLabel(toast.title)
    .cardClose(
      inset: RiggingNotched.Space.s4, label: Self.closeLabel, help: "Close", hint: "Card menu, Close Card",
      action: close)
  }
}
