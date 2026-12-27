import Foundation
import Testing

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

/// A target of the package as `swift package dump-package` states it: its name, the targets it names, and its folder.
private struct PackageTarget {
  let name: String
  let dependencies: [String]
  let folder: URL
}

private func dumpedTargets() throws -> [PackageTarget] {
  let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("notched-dump-\(UUID().uuidString)")
  defer { try? FileManager.default.removeItem(at: scratch) }
  let process = Process()
  process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
  process.arguments = [
    "swift", "package", "--package-path", packageRoot.path, "--scratch-path", scratch.path, "dump-package",
  ]
  let out = Pipe()
  process.standardOutput = out
  process.standardError = FileHandle.nullDevice
  try process.run()
  let data = out.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  guard process.terminationStatus == 0,
    let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
    let targets = root["targets"] as? [[String: Any]]
  else { throw CocoaError(.fileReadCorruptFile) }
  return targets.map { target in
    let name = target["name"] as! String
    let dependencies = (target["dependencies"] as? [[String: Any]] ?? []).compactMap { dependency -> String? in
      if let by = dependency["byName"] as? [Any] { return by.first as? String }
      return (dependency["target"] as? [Any])?.first as? String
    }
    let path = (target["path"] as? String) ?? "Sources/\(name)"
    return PackageTarget(name: name, dependencies: dependencies, folder: packageRoot.appendingPathComponent(path))
  }
}

/// `root` and every target it reaches, through any depth of dependencies.
private func reached(from root: String, in targets: [PackageTarget]) -> [PackageTarget] {
  var seen: [String] = []
  var queue = [root]
  while let name = queue.popLast() {
    guard !seen.contains(name), let target = targets.first(where: { $0.name == name }) else { continue }
    seen.append(name)
    queue += target.dependencies
  }
  return seen.compactMap { name in targets.first { $0.name == name } }
}

/// The lines of the Swift files in `folder` that are not comments.
private func codeLines(in folder: URL) -> [String] {
  let files =
    FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
  return files.filter { $0.pathExtension == "swift" }.flatMap { file -> [String] in
    ((try? String(contentsOf: file, encoding: .utf8)) ?? "").components(separatedBy: "\n")
      .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
  }
}

/// An app that adds `Notched` for `ScreenShape` carries no private selector it never calls: the reader of
/// `NSScreen.bezelPath` is `NotchedOutline`, which `Notched` does not reach.
@Suite struct PrivateSelectorTests {
  @Test func notchedDoesNotReachNotchedOutline() throws {
    let targets = try dumpedTargets()
    #expect(targets.contains { $0.name == "NotchedOutline" })
    let names = reached(from: "Notched", in: targets).map(\.name)
    #expect(names.contains("NotchedMac"), "the walk must see Notched's own dependencies: \(names)")
    #expect(!names.contains("NotchedOutline"), "Notched reaches NotchedOutline: \(names)")
  }

  /// The selector's name, as a whole word (the schema's `bezelPathFits` is a different name), is in the code of no target
  /// `Notched` or `NotchedMac` reaches, and is in `NotchedOutline`'s, so the check cannot pass by looking at nothing.
  @Test func onlyNotchedOutlineNamesTheSelector() throws {
    let targets = try dumpedTargets()
    let selector = try Regex(#"\bbezelPath\b"#)
    func names(_ target: PackageTarget) -> Bool { codeLines(in: target.folder).contains { $0.contains(selector) } }
    for root in ["Notched", "NotchedMac"] {
      let holders = reached(from: root, in: targets).filter(names).map(\.name)
      #expect(holders.isEmpty, "\(root) reaches code that names bezelPath: \(holders)")
    }
    let outline = try #require(targets.first { $0.name == "NotchedOutline" })
    #expect(names(outline))
  }
}
