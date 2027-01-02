// The Measure window's tab bar, drawn by the app as the drawings in docs/design/screens/ draw it, in place of macOS's
// tab view and its frame; and the parts of the window a test reads (146.14).
import NotchFit
import Rigging
import SwiftUI

/// A part of the Measure window whose place a test measures and whose pixels it reads, in `windowSpace`.
enum WindowPart: Hashable, Sendable {
  /// The tab showing, in the tab bar.
  case selectedTab
  /// The session selected in the Report's list.
  case selectedRow
  /// The one violet button of the tab showing.
  case primaryButton
  /// A value row's dot, by the row's label.
  case dot(String)
}

/// Where the parts that report them sit, by part, in `windowSpace`.
struct WindowParts: PreferenceKey {
  static let defaultValue: [WindowPart: CGRect] = [:]
  static func reduce(value: inout [WindowPart: CGRect], nextValue: () -> [WindowPart: CGRect]) {
    value.merge(nextValue()) { $1 }
  }
}

/// The coordinate space of the window's whole content, its top left at the origin.
let windowSpace = "measure-window"

extension View {
  /// Reports this view's frame as `part` of the window (`WindowParts`).
  func windowPart(_ part: WindowPart) -> some View {
    background(
      GeometryReader { proxy in
        Color.clear.preference(key: WindowParts.self, value: [part: proxy.frame(in: .named(windowSpace))])
      })
  }
}

extension MeasureWindowTab {
  /// What the tab bar calls it.
  var title: String {
    switch self {
    case .measure: "Measure"
    case .report: "Report"
    case .inspector: "Inspector"
    }
  }

  /// The digit that, with Command, shows it: ⌘1, ⌘2 and ⌘3 in the bar's order.
  var key: Character {
    switch self {
    case .measure: "1"
    case .report: "2"
    case .inspector: "3"
    }
  }
}

/// The tabs on one row-fill pane rounded by `NotchedRadius.pane`: the tab showing in primary text, semibold, on
/// `Look.selection`, as a selected session is (146.3); the others in secondary text, regular, on nothing. Each is chosen by
/// a click or by its ⌘ key.
struct MeasureTabBar: View {
  @Binding var tab: MeasureWindowTab

  /// The pane's inset round the tabs.
  private static let inset = RiggingNotched.Space.s1
  /// A tab's height: the pane's, twice its radius, less the inset above and below.
  private static let tabHeight = 2 * NotchedRadius.pane - 2 * inset

  var body: some View {
    HStack(spacing: Self.inset) {
      ForEach(MeasureWindowTab.allCases, id: \.self) { item in
        tabButton(item)
      }
    }
    .padding(Self.inset)
    .background(RoundedRectangle(cornerRadius: NotchedRadius.pane, style: .continuous).fill(Look.rowFill))
    .fixedSize()
    .accessibilityElement(children: .contain)
    .accessibilityLabel("Tabs")
  }

  @ViewBuilder private func tabButton(_ item: MeasureWindowTab) -> some View {
    let selected = item == tab
    let label = Text(item.title).font(.system(size: Size.body, weight: selected ? .semibold : .regular))
      .padding(.horizontal, RiggingNotched.Space.s3)
      .frame(height: Self.tabHeight)
      .background {
        if selected { Capsule(style: .continuous).fill(Look.selection).windowPart(.selectedTab) }
      }
      .contentShape(Capsule(style: .continuous))
    Button {
      tab = item
    } label: {
      if selected { label.foregroundStyle(Palette.paper) } else { label.secondaryInk() }
    }
    .buttonStyle(.plain)
    .keyboardShortcut(KeyEquivalent(item.key), modifiers: .command)
    .accessibilityLabel(item.title)
    .accessibilityAddTraits(selected ? .isSelected : [])
  }
}
