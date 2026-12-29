import Foundation
import Testing

/// Swift 6.0 refuses `#expect(a == (try b))`: "call can throw, but it is executed in a non-throwing autoclosure". A newer
/// compiler accepts it, so the line passes on the Macs that build Notched and fails the floor job later. These tests
/// fail the local run on such a line, in every Swift file under `Tests`, `apps`, and `Examples`.
@Suite struct TryInExpectTests {
  /// One refused line: where it stands in its file, and the `try` Swift 6.0 cannot place.
  struct Refusal: Equatable {
    let line: Int
    let text: String
  }

  /// The source with every comment, string, and character literal blanked to spaces, newlines kept, so offsets and
  /// line numbers stay those of the file and a `try` or a paren inside them is never read.
  static func blanked(_ source: String) -> [Character] {
    let c = Array(source)
    var out = c
    var i = 0
    func blank(_ range: Range<Int>) {
      for k in range where out[k] != "\n" { out[k] = " " }
    }
    while i < c.count {
      if c[i] == "/", i + 1 < c.count, c[i + 1] == "/" {
        var j = i
        while j < c.count, c[j] != "\n" { j += 1 }
        blank(i..<j)
        i = j
      } else if c[i] == "/", i + 1 < c.count, c[i + 1] == "*" {
        var depth = 1
        var j = i + 2
        while j < c.count, depth > 0 {
          if c[j] == "/", j + 1 < c.count, c[j + 1] == "*" {
            depth += 1
            j += 2
          } else if c[j] == "*", j + 1 < c.count, c[j + 1] == "/" {
            depth -= 1
            j += 2
          } else {
            j += 1
          }
        }
        blank(i..<j)
        i = j
      } else if c[i] == "\"" || c[i] == "#" {
        // a string: `#`s, then `"` or `"""`; it ends at the same quotes and `#`s
        var hashes = 0
        var j = i
        while j < c.count, c[j] == "#" {
          hashes += 1
          j += 1
        }
        guard j < c.count, c[j] == "\"" else {
          i += 1
          continue
        }
        let triple = j + 2 < c.count && c[j + 1] == "\"" && c[j + 2] == "\""
        let quotes = triple ? 3 : 1
        var k = j + quotes
        var end = c.count
        while k < c.count {
          if c[k] == "\\", hashes == 0 {
            k += 2
            continue
          }
          if c[k] == "\"", k + quotes <= c.count, (0..<quotes).allSatisfy({ c[k + $0] == "\"" }) {
            let after = k + quotes
            if after + hashes <= c.count, (0..<hashes).allSatisfy({ c[after + $0] == "#" }) {
              end = after + hashes
              break
            }
          }
          if !triple, c[k] == "\n" {
            end = k
            break
          }
          k += 1
        }
        blank(i..<min(end, c.count))
        i = max(end, i + 1)
      } else {
        i += 1
      }
    }
    return out
  }

  private static func isWordCharacter(_ ch: Character) -> Bool { ch.isLetter || ch.isNumber || ch == "_" }

  private static func hasWord(_ word: String, at i: Int, in c: [Character]) -> Bool {
    let w = Array(word)
    guard i + w.count <= c.count, Array(c[i..<(i + w.count)]) == w else { return false }
    if i > 0, isWordCharacter(c[i - 1]) || c[i - 1] == "." { return false }
    if i + w.count < c.count, isWordCharacter(c[i + w.count]) { return false }
    return true
  }

  /// Whether a comparison operator stands at `i`: `==`, `!=`, `<=`, `>=`, or a `<` or `>` set off by spaces.
  private static func isComparison(at i: Int, in c: [Character]) -> Bool {
    let ch = c[i]
    let next: Character = i + 1 < c.count ? c[i + 1] : " "
    let before: Character = i > 0 ? c[i - 1] : " "
    switch ch {
    case "=": return next == "=" && before != "=" && before != "!" && before != "<" && before != ">"
    case "!", "<", ">": return next == "=" && before != "="
    default: return false
    }
  }

  /// Each `#expect` or `#require` whose first argument has a `try` after a comparison and none before it. A `try` at the
  /// start of the argument covers the whole expression, as does one before the comparison.
  static func refusals(in source: String) -> [Refusal] {
    let c = blanked(source)
    let original = Array(source)
    var found: [Refusal] = []
    var i = 0
    while i < c.count {
      let macro = hasWord("#expect", at: i, in: c) ? "#expect" : hasWord("#require", at: i, in: c) ? "#require" : nil
      guard let macro, i + macro.count < c.count, c[i + macro.count] == "(" else {
        i += 1
        continue
      }
      let open = i + macro.count
      var depth = 0
      var comparison = false
      var tryAt: Int?
      var k = open
      scan: while k < c.count {
        switch c[k] {
        case "(", "[", "{": depth += 1
        case ")", "]", "}":
          depth -= 1
          if depth == 0 { break scan }
        case ",": if depth == 1 { break scan }
        default:
          if hasWord("try", at: k, in: c) {
            if !comparison { break scan }  // a `try` before any comparison covers what follows
            if tryAt == nil { tryAt = k }
          } else if isComparison(at: k, in: c) {
            comparison = true
          }
        }
        k += 1
      }
      if let tryAt {
        let line = original[..<tryAt].filter { $0 == "\n" }.count + 1
        found.append(Refusal(line: line, text: macro))
      }
      i = open
    }
    return found
  }

  // MARK: the scanner

  @Test func aTryToTheRightOfAComparisonIsRefused() {
    let source = "func f() throws {\n  #expect(a == (try b))\n}\n"
    #expect(Self.refusals(in: source) == [Refusal(line: 2, text: "#expect")])
  }

  @Test func theLineOf143IsReported() {
    let source = "  #expect(bytes == (try log.run.logBytes()))\n"
    #expect(Self.refusals(in: source).map(\.line) == [1])
    #expect(Self.refusals(in: "#require(x != (try y))").count == 1)
  }

  @Test func aLeadingTryCoversTheComparison() {
    #expect(Self.refusals(in: "#expect(try a == (try b))").isEmpty)
    #expect(Self.refusals(in: "#expect(try a == b)").isEmpty)
    #expect(Self.refusals(in: "#expect(x.map { try f($0) } == y)").isEmpty)
  }

  @Test func aTryInAStringOrACommentIsNotReported() {
    #expect(Self.refusals(in: "#expect(a == \"(try b)\")").isEmpty)
    #expect(Self.refusals(in: "#expect(a == b  // == (try c)\n)").isEmpty)
    #expect(Self.refusals(in: "#expect(a == b /* == (try c) */)").isEmpty)
    #expect(Self.refusals(in: "#expect(a == \"\"\"\n  (try c)\n  \"\"\")").isEmpty)
    #expect(Self.refusals(in: "#expect(a == #\"(try \"c)\"#)").isEmpty)
    #expect(Self.refusals(in: "#expect(a == \"\\(1)\", \"== (try c)\")").isEmpty)
  }

  @Test func aCallSplitOverSeveralLinesIsReadAsOne() {
    let source = "#expect(\n  a\n    == (try b),\n  \"why\")\n"
    #expect(Self.refusals(in: source) == [Refusal(line: 3, text: "#expect")])
  }

  @Test func aTryInTheMessageIsNotReported() {
    #expect(Self.refusals(in: "#expect(a == b, \"\\(try c)\")").isEmpty)
    #expect(Self.refusals(in: "#expect(a == b, Comment(rawValue: (try c)))").isEmpty)
  }

  @Test func otherTextNamedExpectIsLeftAlone() {
    #expect(Self.refusals(in: "expect(a == (try b))\n#expected(a == (try b))").isEmpty)
  }

  // MARK: the files

  @Test func noSwiftFileUnderTestsAppsOrExamplesHoldsOne() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    var report: [String] = []
    var files = 0
    for folder in ["Tests", "apps", "Examples"] {
      let base = root.appendingPathComponent(folder)
      guard
        let walk = FileManager.default.enumerator(
          at: base, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
      else { continue }
      for case let url as URL in walk where url.pathExtension == "swift" {
        if url.pathComponents.contains(".build") { continue }
        files += 1
        let source = try String(contentsOf: url, encoding: .utf8)
        for refusal in Self.refusals(in: source) {
          let path = url.path.replacingOccurrences(of: root.path + "/", with: "")
          report.append(
            "\(path):\(refusal.line): Swift 6.0 refuses a `try` to the right of a comparison in \(refusal.text); "
              + "write `try` first: #expect(try a == (try b))")
        }
      }
    }
    #expect(files > 0, "no Swift file found under Tests, apps, or Examples")
    #expect(report.isEmpty, Comment(rawValue: report.joined(separator: "\n")))
  }
}
