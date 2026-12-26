import Foundation
import NotchedCore
import NotchedTools
import Testing

private final class Marker {}

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

private func help(_ arguments: [String] = ["--help"]) throws -> String {
  #if os(macOS)
    let products = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
  #else
    let products = Bundle.main.bundleURL
  #endif
  let url = products.appendingPathComponent("notched")
  try #require(FileManager.default.isExecutableFile(atPath: url.path), "no notched at \(url.path)")
  let process = Process()
  process.executableURL = url
  process.arguments = arguments
  let out = Pipe()
  process.standardOutput = out
  try process.run()
  let data = out.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return String(decoding: data, as: UTF8.self)
}

/// The names the MCP server lists in `tools/list`.
private func toolNames() throws -> Set<String> {
  var server = MCPServer(profileDirectories: [])
  _ = server.handle(
    Array(#"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#.utf8))
  let handled = server.handle(Array(#"{"jsonrpc":"2.0","id":1,"method":"tools/list"}"#.utf8))
  let reply = try #require(handled)
  let tools = try #require(try JSONValue.parse(reply)["result"]?["tools"]?.arrayValue)
  return Set(tools.compactMap { $0["name"]?.stringValue })
}

/// The visible subcommands of `notched --help`: the first word of each row under a `... SUBCOMMANDS:` heading.
func subcommandNames(inHelp help: String) -> Set<String> {
  var names = Set<String>()
  var inSubcommands = false
  for line in help.split(separator: "\n", omittingEmptySubsequences: false) {
    if !line.hasPrefix(" ") && line.hasSuffix(":") {
      inSubcommands = line.hasSuffix("SUBCOMMANDS:")
      continue
    }
    if inSubcommands, line.hasPrefix("  "), !line.hasPrefix("   "), let word = line.split(separator: " ").first {
      names.insert(String(word))
    }
  }
  return names
}

/// The tool names the skill names: a bullet that opens with a snake_case name in backticks, in its MCP section, and a
/// name in backticks after "MCP tool " anywhere.
func toolNames(inSkill skill: String) -> Set<String> {
  var names = Set<String>()
  for part in skill.components(separatedBy: "MCP tool `").dropFirst() {
    let name = part.prefix { $0 != "`" }
    if !name.isEmpty { names.insert(String(name)) }
  }
  var inMCP = false
  for line in skill.split(separator: "\n", omittingEmptySubsequences: false) {
    if line.hasPrefix("#") { inMCP = line == "### MCP" }
    guard inMCP, line.hasPrefix("- `") else { continue }
    let name = line.dropFirst(3).prefix { $0 != "`" }
    if !name.isEmpty, name.allSatisfy({ $0.isLowercase || $0 == "_" }) { names.insert(String(name)) }
  }
  return names
}

/// Whether a span `notched NAME` (alone or followed by arguments) appears in backticks.
func namesCommand(_ name: String, inSkill skill: String) -> Bool {
  skill.contains("`notched \(name)`") || skill.contains("`notched \(name) ")
}

/// The options the skill names in backticks as `--option`, alone or with a value: the first word of each span that
/// starts with `--`, without a `=VALUE`.
func optionNames(inSkill skill: String) -> Set<String> {
  var names = Set<String>()
  let parts = skill.split(separator: "`", omittingEmptySubsequences: false)
  for index in parts.indices.dropFirst().filter({ $0 % 2 == 1 && $0 < parts.count - 1 }) {
    guard parts[index].hasPrefix("--"), let word = parts[index].split(separator: " ").first else { continue }
    names.insert(String(word.prefix { $0 != "=" }))
  }
  return names
}

/// The Notched skill names real commands, options and tools, and leaves no command or tool out. Each `notched ...`
/// span is also checked, with its options, by `GuideCommandTests`; the spans that hold only an option are checked here.
@Suite struct SkillTests {
  private let skill: String

  init() throws {
    skill = try String(contentsOf: packageRoot.appendingPathComponent("skills/notched/SKILL.md"), encoding: .utf8)
  }

  @Test func namesEveryCommand() throws {
    let commands = subcommandNames(inHelp: try help())
    #expect(commands.count >= 17, "only \(commands.count) commands found")
    for name in commands.sorted() {
      #expect(namesCommand(name, inSkill: skill), "the skill does not name the command `\(name)`")
    }
  }

  @Test func namesEveryToolAndOnlyReal() throws {
    let real = try toolNames()
    let named = toolNames(inSkill: skill)
    #expect(real.count >= 9, "only \(real.count) tools found")
    #expect(real.subtracting(named).isEmpty, "the skill does not name the tool(s) \(real.subtracting(named).sorted())")
    #expect(
      named.subtracting(real).isEmpty, "the skill names no-longer-existing tool(s) \(named.subtracting(real).sorted())")
  }

  @Test func namesOnlyRealOptions() throws {
    let root = try help()
    var known = GuideCommandTests.flags(in: root)
    for name in subcommandNames(inHelp: root) {
      known.formUnion(GuideCommandTests.flags(in: try help(["help", name])))
    }
    let named = optionNames(inSkill: skill)
    #expect(named.count >= 6, "only \(named.count) options found")
    #expect(
      named.subtracting(known).isEmpty,
      "the skill names no-longer-existing option(s) \(named.subtracting(known).sorted())")
  }

  @Test func statesTheTrustRules() {
    let labels =
      ProfileStatus.allCases.map(\.rawValue) + [
        "systemReported", "computed", "measured(errorPixels:)",
      ]
    #expect(labels.count >= 7)
    for label in labels {
      #expect(skill.contains("`\(label)`"), "no trust label `\(label)`")
    }
    #expect(skill.contains("Never present a seed as measured"))
  }

  @Test func hasFrontmatter() {
    #expect(skill.hasPrefix("---\nname: notched\ndescription: "))
  }

  @Test func theHelpersCatchDrift() {
    let help = "SUBCOMMANDS:\n  foo   Does foo.\n    wrapped line\n\nOTHER:\n  bar  not a command\n"
    #expect(subcommandNames(inHelp: help) == ["foo"])
    let doc = "### MCP\n\n- `get_x`: a.\n- `y`: b.\n\n## Next\n- `not_a_tool`: c.\n"
    #expect(toolNames(inSkill: doc) == ["get_x", "y"])
    #expect(toolNames(inSkill: "(MCP tool `doctor`) and `x`") == ["doctor"])
    #expect(!namesCommand("foo", inSkill: "`notched foobar`"))
    #expect(!namesCommand("doctor", inSkill: "- `doctor`: start here."))
    #expect(
      optionNames(inSkill: "`--a`, `--b=PX` and `--c X` but not `notched d --e` or `--f`") == [
        "--a", "--b", "--c", "--f",
      ])
    #expect(namesCommand("foo", inSkill: "`notched foo --json`"))
  }
}
