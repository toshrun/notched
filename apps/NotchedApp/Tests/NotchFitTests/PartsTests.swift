import AppKit
import Foundation
import NotchFitCore
import Rigging
import SwiftUI
import Testing

@testable import NotchFit

/// The parts every card is drawn from, at the sizes docs/design/screens/README.md ("Parts") gives, each drawn once in
/// NotchFit's `Parts.swift`.
@Suite struct PartsTests {
  private static let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

  /// The size SwiftUI lays `view` out at, points.
  @MainActor private func size(_ view: some View) -> CGSize { NSHostingView(rootView: view.fixedSize()).fittingSize }

  /// Whether `a` and `b` are the same length to within the half point text layout may round to.
  private func same(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.51 }

  /// Whether `a` and `b` are one length, but for the float layout's rounding.
  private func equal(_ a: Double, _ b: Double) -> Bool { abs(a - b) < 0.01 }

  /// Whether `a` is `width` × `height`, but for the float layout's rounding.
  private func equal(_ a: CGSize, _ width: Double, _ height: Double) -> Bool {
    equal(a.width, width) && equal(a.height, height)
  }

  /// Every key a card shows as one glyph or letter, with the keys whose mark is drawn.
  private static let glyphs = ["←", "→", "↑", "↓", "⏎", "⌫", "⇧", "⇥"]
  private static let letters = ["A", "B", "D", "E", "F", "H", "O", "R", "S", "U", "W", "0"]

  @Test @MainActor func everyKeycapOfOneKeyIsOneSize() {
    #expect(KeyCap.width == 24 && KeyCap.height == 20, "the page's keycap is 24 × 20 pt")
    for onAccent in [false, true] {
      for key in Self.glyphs + Self.letters {
        let drawn = size(KeyCap(keys: key).environment(\.onAccent, onAccent))
        #expect(
          equal(drawn, KeyCap.width, KeyCap.height),
          "\(key)\(onAccent ? " on the accent" : ""): a keycap \(drawn), not 24 × 20 pt")
      }
      let word = size(KeyCap(keys: "esc").environment(\.onAccent, onAccent))
      #expect(word.width > KeyCap.width && equal(word.height, KeyCap.height), "esc, a word, is wider: \(word)")
      // a label of several keys keeps one keycap per key, the library's gap apart
      let pair = size(KeyCap(keys: "← →").environment(\.onAccent, onAccent))
      #expect(equal(pair, 2 * KeyCap.width + NotchedSpace.keycapGap, KeyCap.height), "\(pair)")
      let block = size(KeyCap(keys: "← → ↑ ↓").environment(\.onAccent, onAccent))
      #expect(equal(block.height, 2 * KeyCap.height + NotchedSpace.keycapGap), "the arrows' block is \(block)")
    }
  }

  /// A keycap's arrow, Return, Backspace, Shift and Tab are drawn marks, never a font's glyph, each wholly inside its
  /// 12 pt box with its line; a letter is written.
  @Test @MainActor func eachKeyGlyphIsADrawnMarkInsideItsBox() {
    for key in Self.glyphs {
      let mark = Mark(key: key)
      #expect(mark != nil, "\(key) is not drawn as a mark")
      guard let mark else { continue }
      #expect(mark.box == 12, "\(key): a \(mark.box) pt box")
      let bounds = mark.path(in: CGRect(x: 0, y: 0, width: mark.box, height: mark.box)).boundingRect
      #expect(!bounds.isEmpty, "\(key): an empty mark")
      let room = Icon.line / 2
      #expect(
        bounds.minX >= room && bounds.minY >= room && bounds.maxX <= mark.box - room && bounds.maxY <= mark.box - room,
        "\(key): its mark \(bounds) leaves its box")
    }
    for key in Self.letters + ["esc"] { #expect(Mark(key: key) == nil, "\(key) is written, not drawn") }
    // the chip's and the card's icons too
    for mark in [Mark.tick, .ring, .cross, .chevron, .chevronOpen, .x] {
      let bounds = mark.path(in: CGRect(x: 0, y: 0, width: mark.box, height: mark.box)).boundingRect
      #expect(!bounds.isEmpty && bounds.maxX <= mark.box && bounds.maxY <= mark.box, "\(mark): \(bounds)")
    }
  }

  @Test @MainActor func everyChipIsOneHeightPaddingAndIconSize() {
    #expect(Chip.height == 22 && Chip.padding == 8 && Chip.gap == 6, "the page's chip")
    for tint in ChipTint.allCases {
      for text in ["Done", "Not measured"] {
        let words = size(Text(text).partText(.chip(tint))).width
        let bare = size(Chip(text: text, tint: tint))
        #expect(equal(bare.height, Chip.height), "\(tint) \(text): \(bare.height) pt high")
        #expect(same(bare.width, words + 2 * Chip.padding), "\(tint) \(text): \(bare.width) pt for \(words) of words")
        for icon in [Mark.tick, .ring, .cross] {
          #expect(icon.box == 12, "\(icon): a \(icon.box) pt icon")
          let marked = size(Chip(text: text, icon: icon, tint: tint))
          #expect(equal(marked.height, Chip.height), "\(tint) \(text) with \(icon): \(marked.height) pt high")
          #expect(
            same(marked.width, bare.width + icon.box + Chip.gap),
            "\(tint) \(text) with \(icon): \(marked.width) pt, not \(bare.width) and the icon")
        }
      }
    }
    // the state chip, the tag and the choice are the one chip in their colours
    let text = "fitted"
    let wrappers: [(String, CGSize, ChipTint)] = [
      ("state", size(StateChip(text)), .plain),
      ("selected state", size(StateChip(text, standing: .selected)), .selected),
      ("unselected state", size(StateChip(text, standing: .unselected)), .unselected),
      ("tag", size(TagPill(text: text)), .notice), ("filled tag", size(TagPill(text: text, filled: true)), .filled),
      ("choice", size(ChoiceChip(chip: HUDChip(title: text, selected: false))), .choice),
      ("selected choice", size(ChoiceChip(chip: HUDChip(title: text, selected: true))), .filled),
    ]
    for (name, drawn, tint) in wrappers {
      let chip = size(Chip(text: text, tint: tint))
      #expect(equal(drawn, chip.width, chip.height), "the \(name) chip is \(drawn), not the chip part's \(chip)")
    }
  }

  @Test @MainActor func everyButtonIs32HighWithTheDrawnSides() {
    #expect(CardButtonStyle.height == 32 && CardButtonStyle.wordSide == 14 && CardButtonStyle.keySide == 8)
    for (primary, dimmed) in [(false, false), (true, false), (false, true)] {
      let role: PartText = dimmed ? .dimmedButton : primary ? .primaryButton : .button
      let words = size(Text("Next").partText(role)).width
      let plain = size(Button("Next") {}.buttonStyle(CardButtonStyle(primary: primary, dimmed: dimmed)))
      #expect(equal(plain.height, 32), "\(role): \(plain.height) pt high")
      #expect(same(plain.width, words + 2 * 14), "\(role): \(plain.width) pt for \(words) of words")
      for (keys, cap) in [("⏎", KeyCap.width), ("esc", size(KeyCap(keys: "esc")).width)] {
        let keyed = size(Button("Next") {}.buttonStyle(CardButtonStyle(primary: primary, dimmed: dimmed, keys: keys)))
        #expect(equal(keyed.height, 32), "\(role) with \(keys): \(keyed.height) pt high")
        #expect(
          same(keyed.width, 14 + words + Double(RiggingNotched.Space.s2) + cap + 8),
          "\(role) with \(keys): \(keyed.width) pt, not 14 to the word and 8 to the keycap")
      }
    }
    let close = size(CardCloseButton(label: "Close", help: "Close") {})
    #expect(equal(close, 24, 24), "the x is \(close)")
    let tile = size(IconTile(.tick, colour: Palette.passed, fill: Palette.passedTint))
    #expect(equal(tile, 28, 28), "the icon tile is \(tile)")
  }

  /// No screen draws its own part: outside `Parts.swift`, no source of the app's home, Results and fit draws a
  /// capsule, declares a button style, or rounds by the keycap's radius; `Parts.swift` draws each.
  @Test func eachPartIsDrawnOnce() throws {
    let parts = "apps/NotchedApp/Sources/NotchFit/Parts.swift"
    var read = 0
    for folder in ["apps/NotchedApp/Sources/NotchFit", "apps/NotchedApp/Sources/NotchedApp"] {
      let base = Self.root.appendingPathComponent(folder)
      for name in try FileManager.default.contentsOfDirectory(atPath: base.path) where name.hasSuffix(".swift") {
        let place = "\(folder)/\(name)"
        guard place != parts else { continue }
        read += 1
        let text = try String(contentsOf: base.appendingPathComponent(name), encoding: .utf8)
        for (i, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
        where !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
          for part in ["Capsule(", ": ButtonStyle", "Radius.code"] {
            #expect(!line.contains(part), "\(place):\(i + 1) draws its own part (\(part)): \(line)")
          }
        }
      }
    }
    #expect(read > 15, "the app's sources are read: \(read) files")
    let text = try String(contentsOf: Self.root.appendingPathComponent(parts), encoding: .utf8)
    for part in ["Capsule(", ": ButtonStyle", "Radius.code"] {
      #expect(text.contains(part), "Parts.swift draws no \(part)")
    }
  }
}
