// The MCP server's loop, shared by `notched mcp` and `notched-mcp`.
import Foundation

/// Serves MCP over standard input and output until the input ends: one JSON-RPC message per line in, one response per
/// line out. With `roots`, a profile, image, or record path a call names must be inside them.
public func serveMCP(profileDirectories: [String], seeds: SeedSource = .default, roots: PathRoots? = nil) {
  var server = MCPServer(profileDirectories: profileDirectories, seeds: seeds, roots: roots)
  while let line = readLine(strippingNewline: true) {
    guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
    if let reply = server.handle(Array(line.utf8)) {
      FileHandle.standardOutput.write(Data(reply + [0x0a]))
    }
  }
}
