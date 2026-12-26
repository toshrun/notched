import Foundation
import NotchedCore
import NotchedTools
import Testing

private final class Marker {}

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

private func rootHelp() throws -> String {
  #if os(macOS)
    let products = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
  #else
    let products = Bundle.main.bundleURL
  #endif
  let url = products.appendingPathComponent("notched")
  try #require(FileManager.default.isExecutableFile(atPath: url.path), "no notched at \(url.path)")
  let process = Process()
  process.executableURL = url
  process.arguments = ["--help"]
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

/// The tool names the skill lists: a bullet that opens with a snake_case name in backticks, in its MCP section.
func toolNames(inSkill skill: String) -> Set<String> {
  var names = Set<String>()
  var inMCP = false
  for line in skill.split(separator: "\n", omittingEmptySubsequences: false) {
    if line.hasPrefix("#") { inMCP = line == "### MCP" }
    guard inMCP, line.hasPrefix("- `") else { continue }
    let name = line.dropFirst(3).prefix { $0 != "`" }
    if !name.isEmpty, name.allSatisfy({ $0.isLowercase || $0 == "_" }) { names.insert(String(name)) }
  }
  return names
}

/// Whether `notched NAME` appears in backticks, followed by a space, a backtick, or the end of the span.
func namesCommand(_ name: String, inSkill skill: String) -> Bool {
  skill.contains("`notched \(name)`") || skill.contains("`notched \(name) ")
    || skill.contains("`\(name)`") || skill.contains("`\(name)`,")
}

/// The Notched skill names real commands, options and tools (the options and `notched ...` commands it shows are
/// checked with the guides in `GuideCommandTests`), and leaves no command or tool out.
@Suite struct SkillTests {
  private let skill: String

  init() throws {
    skill = try String(contentsOf: packageRoot.appendingPathComponent("skills/notched/SKILL.md"), encoding: .utf8)
  }

  @Test func namesEveryCommand() throws {
    let commands = subcommandNames(inHelp: try rootHelp())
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

  @Test func statesTheTrustRules() {
    for label in ["reported", "seed", "measured", "corroborated", "systemReported", "computed"] {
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
    #expect(!namesCommand("foo", inSkill: "`notched foobar`"))
    #expect(namesCommand("foo", inSkill: "`notched foo --json`"))
  }
}
