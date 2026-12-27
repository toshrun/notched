import Foundation
import Testing

private final class Marker {}

private func notched(_ arguments: [String]) throws -> (status: Int32, output: String) {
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
  process.standardError = out
  try process.run()
  let data = out.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return (process.terminationStatus, String(decoding: data, as: UTF8.self))
}

/// One rule for every command: a seed answers by default, so each command that resolves a profile id takes
/// `--seeds DIR` and `--no-seeds`. The commands are read from `notched --help` and `notched COMMAND --help`, so a new
/// command with a profile argument fails here until it is listed and takes the options.
@Suite struct ProfileCommandsTakeSeedOptionsTests {
  /// Every command whose first argument is a profile file or id.
  static let profileCommands: Set<String> = ["compare", "show", "export", "design", "validate-shape"]

  /// The commands `notched --help` lists: the two-space-indented names under the group headings.
  static func listedCommands() throws -> [String] {
    let help = try notched(["--help"]).output
    return help.split(separator: "\n").compactMap { line in
      let parts = line.split(separator: " ", omittingEmptySubsequences: true)
      guard line.hasPrefix("  "), !line.hasPrefix("   "), let name = parts.first,
        name.allSatisfy({ $0.isLowercase || $0 == "-" })
      else { return nil }
      return String(name)
    }
  }

  static func takesProfile(_ command: String) throws -> Bool {
    try notched([command, "--help"]).output.contains("[<profile>]")
  }

  @Test func theListedCommandsAreFound() throws {
    let listed = try Self.listedCommands()
    #expect(listed.contains("show") && listed.contains("contribute") && listed.contains("validate-shape"), "\(listed)")
  }

  @Test(arguments: profileCommands.sorted())
  func eachProfileCommandTakesSeedOptions(command: String) throws {
    let help = try notched([command, "--help"])
    #expect(help.status == 0, "\(help.output)")
    #expect(help.output.contains("[<profile>]"), "\(command) takes no profile argument: \(help.output)")
    #expect(help.output.contains("--seeds <seeds>"), "\(command) lacks --seeds: \(help.output)")
    #expect(help.output.contains("--no-seeds"), "\(command) lacks --no-seeds: \(help.output)")
  }

  @Test func noCommandWithAProfileArgumentIsLeftOutOfTheList() throws {
    let withProfile = Set(try Self.listedCommands().filter { try Self.takesProfile($0) })
    #expect(withProfile == Self.profileCommands, "update profileCommands and give the new command SeedOptions")
  }
}
