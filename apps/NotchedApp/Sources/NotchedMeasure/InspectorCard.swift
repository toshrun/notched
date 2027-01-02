// The Inspector as the drawings draw it (docs/design/screens/inspector.svg, inspector-empty.svg): the open profile's
// card, its outline by part beside the sizes of its parts, the rest behind Details, and Open. The card's state is
// worked out here from the model, and the view draws it; the keyboard reads the same buttons.
import AppKit
import NotchFit
import NotchFitCore
import NotchedCore
import NotchedDesign
import Rigging
import SwiftUI

/// What a button of the Inspector does.
enum InspectorAction: Equatable, Sendable {
  case open
}

/// A size of the profile's parts, as the card's rows show it: the part's dot, its name and its value.
struct InspectorRow: Equatable {
  let label: String
  let part: PartColour
  let value: String
}

/// The Inspector's card as it shows: the open profile, or no profile, and Open.
struct InspectorCardState {
  /// The Mac the profile is of, or "No profile open".
  let title: String
  /// The profile's status when it is measured or better, else where its outline came from; nil with no profile.
  let chip: MeasureChip?
  /// With no profile: what to do.
  let line: String?
  /// The outline by part; nil with no profile.
  let outline: OutlineDrawing?
  let rows: [InspectorRow]
  /// Every line the Inspector showed before, behind Details.
  let details: [String]
  /// Why the last file chosen did not open; the profile open before stays open.
  let failure: String?
  let buttons: [CardButton<InspectorAction>]

  @MainActor init(model: AppModel) {
    buttons = [CardButton(ButtonName.openProfile.title, key: nil, primary: true, action: InspectorAction.open)]
    failure = model.inspectFailure
    guard let profile = model.inspected else {
      title = "No profile open"
      chip = nil
      line = "Open a profile to inspect it."
      outline = nil
      rows = []
      details = []
      return
    }
    title = model.macTitle(profile.key.modelIdentifier)
    chip = Self.chip(profile)
    line = nil
    outline = OutlineDrawing(profile: profile)
    rows = Self.rows(profile)
    details = Self.details(profile)
  }

  /// The button the key typed as `characters`, or Return (`isReturn`), presses on this card.
  func action(isReturn: Bool, characters: String?) -> InspectorAction? {
    CardButton.action(of: buttons, isReturn: isReturn, characters: characters)
  }

  /// The chip by the title: a profile measured or better shows its status in green; a seed shows where its outline
  /// came from, as the Measure card does.
  static func chip(_ profile: Profile) -> MeasureChip {
    profile.status.isAuthoritative
      ? MeasureChip(text: capitalised(profile.status.rawValue), icon: .tick, tint: .passed)
      : MeasureChip.outline(profile)
  }

  /// The sizes of the profile's parts, each row left out when the profile does not state it: a notch's box, its lower
  /// corners and its shoulders, or a hole's box; then the screen's top and bottom corners.
  static func rows(_ profile: Profile) -> [InspectorRow] {
    var out: [InspectorRow] = []
    let polygon = profile.polygon
    if profile.resolvedCutout.kind == .hole {
      if let box = box(polygon) { out.append(InspectorRow(label: "Hole", part: .notch, value: box)) }
    } else {
      let shape = contourShape(profile)
      // the notch's box leaves its shoulders out: they flare along the screen's edge, outside the notch
      let inNotch = shape.map { shape in
        polygon.indices.filter { shape.vertexSegments[$0].map { $0.kind != .shoulder } ?? false }.map { polygon[$0] }
      }
      let ys = polygon.map(\.y)
      if let box = box(inNotch ?? polygon, top: ys.min(), bottom: ys.max()) {
        out.append(InspectorRow(label: "Notch", part: .notch, value: box))
      }
      let lower = pair(segmentRadius(shape, .corner, .left), segmentRadius(shape, .corner, .right))
      if let lower { out.append(InspectorRow(label: "Lower corners", part: .lowerCorners, value: lower)) }
      let shoulders = pair(segmentRadius(shape, .shoulder, .left), segmentRadius(shape, .shoulder, .right))
      if let shoulders { out.append(InspectorRow(label: "Shoulders", part: .shoulders, value: shoulders)) }
    }
    let corners = profile.panel?.corners
    if let top = screenCorners(corners?.topLeft, corners?.topRight) {
      out.append(InspectorRow(label: "Top corners", part: .screenCorners, value: top))
    }
    if let bottom = screenCorners(corners?.bottomLeft, corners?.bottomRight) {
      out.append(InspectorRow(label: "Bottom corners", part: .screenCorners, value: bottom))
    }
    return out
  }

  /// "370 × 64px": the width of `points` and the height from `top` to `bottom`, or of `points`, in whole pixels.
  private static func box(_ points: [Point<PanelPixels>], top: Double? = nil, bottom: Double? = nil) -> String? {
    guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
      let minY = top ?? points.map(\.y).min(), let maxY = bottom ?? points.map(\.y).max()
    else { return nil }
    return "\(whole(maxX - minX)) × \(whole(maxY - minY))px"
  }

  /// A left and a right radius as one value: "24px" when they round alike, "20 and 24px" when not, the one stated
  /// when only one is; nil when neither is.
  private static func pair(_ left: Double?, _ right: Double?) -> String? {
    switch (left.map(whole), right.map(whole)) {
    case (nil, nil): nil
    case (let one?, nil), (nil, let one?): "\(one)px"
    case (let l?, let r?): l == r ? "\(l)px" : "\(l) and \(r)px"
    }
  }

  /// A pair of the screen's corners: "R 76px" or "Square", both sides as one when alike, "R 76px and Square" when
  /// not; nil when neither is stated.
  private static func screenCorners(_ left: PanelCorner?, _ right: PanelCorner?) -> String? {
    func words(_ corner: PanelCorner) -> String { corner.curve == .square ? "Square" : "R \(whole(corner.radius))px" }
    switch (left.map(words), right.map(words)) {
    case (nil, nil): return nil
    case (let one?, nil), (nil, let one?): return one
    case (let l?, let r?): return l == r ? l : "\(l) and \(r)"
    }
  }

  /// `v` to a whole pixel.
  private static func whole(_ v: Double) -> String { String(Int(v.rounded())) }

  /// The lines the Inspector showed before this card: the profile's id, its status and how it was checked, its error,
  /// and who measured it how.
  static func details(_ p: Profile) -> [String] {
    [
      p.id,
      "Status \(p.status.rawValue)\(p.status.isAuthoritative ? "" : " (not authoritative)"); instrument verification \(p.instrumentVerification.rawValue); alignment \(p.alignment.rawValue)",
      "Error, 95th percentile: straight \(p.error.contourMax95Straight.map(fmt) ?? "not measured"), corner \(p.error.contourMax95Corner.map(fmt) ?? "not measured") px",
      p.measurements.map { "\($0.method.rawValue) \($0.date) by \($0.contributor)" }.joined(separator: "; "),
    ]
  }
}

/// The Inspector tab: the open profile's card, or the card that asks for one.
struct InspectorCard: View {
  @Bindable var model: AppModel
  /// Whether Details is open; a picture sets it.
  @State var detailsOpen = false

  var body: some View {
    let state = InspectorCardState(model: model)
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s3) {
      if let outline = state.outline {
        HStack(alignment: .center, spacing: RiggingNotched.Space.s3) {
          Text(state.title).partText(.title).lineLimit(1).truncationMode(.tail)
          Spacer(minLength: 0)
          if let chip = state.chip { Chip(text: chip.text, icon: chip.icon, tint: chip.tint) }
        }
        HStack(alignment: .center, spacing: RiggingNotched.Space.s5) {
          PartOutline(drawing: outline)
          VStack(spacing: 0) {
            ForEach(state.rows, id: \.label) { row in
              PartValueRow(label: row.label, part: row.part, value: row.value).frame(height: Look.inspectorRowPitch)
            }
          }
        }
        if detailsOpen { detailsBody(state) }
        failureLine(state)
        HStack(spacing: RiggingNotched.Space.s2) {
          Disclosure(title: "Details", isOpen: detailsOpen, hint: "Key Tab") { detailsOpen.toggle() }
            .background { KeyPress(key: "⇥") { detailsOpen.toggle() } }
          Spacer(minLength: 0)
          openButton(state)
        }
      } else {
        VStack(spacing: RiggingNotched.Space.s3) {
          Text(state.title).partText(.title)
          if let line = state.line { Text(line).font(.system(size: Size.body)).secondaryInk() }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, RiggingNotched.Space.s6 + RiggingNotched.Space.s4)
        failureLine(state)
        HStack {
          Spacer(minLength: 0)
          openButton(state)
        }
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }

  @ViewBuilder private func failureLine(_ state: InspectorCardState) -> some View {
    if let failure = state.failure {
      Text(failure).font(.system(size: Size.body)).foregroundStyle(Palette.onFailedTint)
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private func openButton(_ state: InspectorCardState) -> some View {
    ForEach(state.buttons, id: \.title) { button in
      CardKeyButton(button: button, keysLive: true, help: ButtonName.openProfile.help) { _ in model.inspect() }
    }
  }

  /// The lines the Inspector showed before, the id first and the rest in the secondary ink.
  private func detailsBody(_ state: InspectorCardState) -> some View {
    VStack(alignment: .leading, spacing: RiggingNotched.Space.s2) {
      ForEach(Array(state.details.enumerated()), id: \.offset) { index, line in
        Text(line).font(.system(size: Size.body, weight: index == 0 ? .semibold : .regular))
          .foregroundStyle(index == 0 ? Palette.paper : Palette.secondary)
          .fixedSize(horizontal: false, vertical: true)
      }
    }
    .frame(maxWidth: .infinity, alignment: .leading)
  }
}
