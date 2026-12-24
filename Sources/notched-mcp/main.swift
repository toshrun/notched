// notched-mcp: the geometry MCP server, over standard input and output. One JSON-RPC message per line in, one
// response per line out; diagnostics go to standard error. It ends when its input does.
//
//   notched-mcp [--profiles DIR]... [--root DIR]... [--seeds DIR | --no-seeds]
//
// Profile directories and the published profiles are searched for profiles by id and for the built-in display's
// profile, the most trusted first. Seeds are read from `~/Library/Application Support/Notched/seeds`, or `--seeds DIR`,
// or not at all with `--no-seeds`; a seed is labelled `seed` and is never authoritative. No tool captures the screen, so the server needs no Screen Recording permission.
// With `--root DIR`, a profile, image, or record path a tool call names must be inside one of those folders once `..`
// and symbolic links are resolved; without it, any readable path.
import Foundation
import NotchedCore
import NotchedTools

var directories: [String] = []
var roots: [String] = []
var seedsFolder: String?
var noSeeds = false
var args = CommandLine.arguments.dropFirst()
while let a = args.popFirst() {
  switch a {
  case "--profiles":
    guard let dir = args.popFirst() else {
      FileHandle.standardError.write(Data("notched-mcp: --profiles needs a directory\n".utf8))
      exit(2)
    }
    directories.append(dir)
  case "--root":
    guard let dir = args.popFirst() else {
      FileHandle.standardError.write(Data("notched-mcp: --root needs a directory\n".utf8))
      exit(2)
    }
    roots.append(dir)
  case "--seeds":
    guard let dir = args.popFirst() else {
      FileHandle.standardError.write(Data("notched-mcp: --seeds needs a directory\n".utf8))
      exit(2)
    }
    seedsFolder = dir
  case "--no-seeds":
    noSeeds = true
  case "--version":
    print(Notched.version)
    exit(0)
  case "--help", "-h":
    print(
      "usage: notched-mcp [--profiles DIR]... [--root DIR]... [--seeds DIR | --no-seeds]\nThe Notched geometry MCP server, over standard input and output."
    )
    exit(0)
  default:
    FileHandle.standardError.write(Data("notched-mcp: unknown argument \(a)\n".utf8))
    exit(2)
  }
}

do {
  serveMCP(
    profileDirectories: directories, seeds: try SeedSource.choose(folder: seedsFolder, disabled: noSeeds),
    roots: roots.isEmpty ? nil : try PathRoots(roots))
} catch {
  FileHandle.standardError.write(Data("notched-mcp: \(error)\n".utf8))
  exit(2)
}
