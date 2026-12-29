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

  /// The source with every comment and string blanked to spaces, newlines kept, so offsets and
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
        let end = stringEnd(from: i, in: c)
        if end > i {
          blank(i..<end)
          i = end
        } else {
          i += 1
        }
      } else {
        i += 1
      }
    }
    return out
  }

  /// Where the string literal starting at `start` ends, or `start` when none starts there. A literal is `#`s, then `"`
  /// or `"""`, and ends at the same quotes and `#`s; an interpolation inside it may hold strings of its own.
  static func stringEnd(from start: Int, in c: [Character]) -> Int {
    var hashes = 0
    var j = start
    while j < c.count, c[j] == "#" {
      hashes += 1
      j += 1
    }
    guard j < c.count, c[j] == "\"" else { return start }
    let triple = j + 2 < c.count && c[j + 1] == "\"" && c[j + 2] == "\""
    let quotes = triple ? 3 : 1
    var k = j + quotes
    while k < c.count {
      if c[k] == "\\", (0..<hashes).allSatisfy({ k + 1 + $0 < c.count && c[k + 1 + $0] == "#" }) {
        let open = k + 1 + hashes
        if open < c.count, c[open] == "(" {
          k = interpolationEnd(from: open, in: c)
        } else {
          k = open + 1
        }
        continue
      }
      if c[k] == "\"", k + quotes <= c.count, (0..<quotes).allSatisfy({ c[k + $0] == "\"" }) {
        let after = k + quotes
        if after + hashes <= c.count, (0..<hashes).allSatisfy({ c[after + $0] == "#" }) { return after + hashes }
      }
      if !triple, c[k] == "\n" { return k }
      k += 1
    }
    return c.count
  }

  /// Where the interpolation whose `(` stands at `open` ends: after its matching `)`, skipping strings inside it.
  private static func interpolationEnd(from open: Int, in c: [Character]) -> Int {
    var depth = 0
    var k = open
    while k < c.count {
      if c[k] == "\"" || c[k] == "#", case let end = stringEnd(from: k, in: c), end > k {
        k = end
        continue
      }
      if c[k] == "(" { depth += 1 }
      if c[k] == ")" {
        depth -= 1
        if depth == 0 { return k + 1 }
      }
      k += 1
    }
    return c.count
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
    case "!", "<", ">":
      if next == "=" { return before != "=" }
      return ch != "!" && before == " " && next == " "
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
            if !comparison {
              // a `try` at the top of the argument covers what follows; one inside a closure or call does not
              if depth == 1 { break scan }
            } else if tryAt == nil {
              tryAt = k
            }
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

  @Test func aSpacedAngleBracketIsAComparison() {
    #expect(Self.refusals(in: "#expect(a < (try b))").count == 1)
    #expect(Self.refusals(in: "#expect(a > (try b))").count == 1)
    #expect(Self.refusals(in: "#expect(a <= (try b))").count == 1)
    #expect(Self.refusals(in: "#expect(Array<Int>(try b) == c)").isEmpty)
  }

  @Test func aTryInAClosureLeftOfTheComparisonDoesNotCoverTheRight() {
    #expect(Self.refusals(in: "#expect(x.map { try f($0) } == (try y))").count == 1)
    #expect(Self.refusals(in: "#expect(try x.map { try f($0) } == (try y))").isEmpty)
  }

  @Test func aStringInsideAnInterpolationIsBlankedWhole() {
    #expect(Self.refusals(in: "#expect(a == \"\\(f(\"(try b)\"))\")").isEmpty)
    #expect(Self.refusals(in: "#expect(a == #\"\\#(f(\"(try b)\"))\"#)").isEmpty)
    #expect(Self.refusals(in: "#expect(a == \"\\(f(\"x\")) (try b)\")").isEmpty)
    #expect(Self.refusals(in: "#expect(a == \"\\(f(\"(\")) (try b)\")").isEmpty)
    #expect(Self.refusals(in: "#expect(a == #\"\\#(f(\"x\")) (try b)\"#)").isEmpty)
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

  /// The refused lines of every Swift file under `folders` of `root`, each as `path:line: ...` with the fix, and how many
  /// files were read.
  static func report(root: URL, folders: [String]) throws -> (files: Int, lines: [String]) {
    var lines: [String] = []
    var files = 0
    for folder in folders {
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
          let path = url.resolvingSymlinksInPath().path.replacingOccurrences(
            of: root.resolvingSymlinksInPath().path + "/", with: "")
          lines.append(
            "\(path):\(refusal.line): Swift 6.0 refuses a `try` to the right of a comparison in \(refusal.text); "
              + "write `try` first: #expect(try a == (try b))")
        }
      }
    }
    return (files, lines)
  }

  @Test func theReportNamesTheFileAndTheLine() throws {
    let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
      .appendingPathComponent("try-in-expect-\(UUID().uuidString)")
    let folder = root.appendingPathComponent("Tests/Some")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try "func f() throws {\n  #expect(bytes == (try log.run.logBytes()))\n}\n"
      .write(to: folder.appendingPathComponent("A.swift"), atomically: true, encoding: .utf8)
    let result = try Self.report(root: root, folders: ["Tests"])
    #expect(result.files == 1)
    #expect(result.lines.count == 1)
    #expect(result.lines.first?.hasPrefix("Tests/Some/A.swift:2: ") == true)
    #expect(result.lines.first?.contains("#expect(try a == (try b))") == true)
  }

  @Test func noSwiftFileUnderTestsAppsOrExamplesHoldsOne() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent()
    let result = try Self.report(root: root, folders: ["Tests", "apps", "Examples"])
    #expect(result.files > 0, "no Swift file found under Tests, apps, or Examples")
    #expect(result.lines.isEmpty, Comment(rawValue: result.lines.joined(separator: "\n")))
  }
}
