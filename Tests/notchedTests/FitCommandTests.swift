import Foundation
import NotchedCore
import NotchedTools
import Testing

private final class Marker {}

private let packageRoot = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
  .deletingLastPathComponent()

private func help(_ subcommand: String) throws -> String {
  #if os(macOS)
    let products = Bundle(for: Marker.self).bundleURL.deletingLastPathComponent()
  #else
    let products = Bundle.main.bundleURL
  #endif
  let process = Process()
  process.executableURL = products.appendingPathComponent("notched")
  process.arguments = ["help", subcommand]
  let out = Pipe()
  process.standardOutput = out
  try process.run()
  let data = out.fileHandleForReading.readDataToEndOfFile()
  process.waitUntilExit()
  return String(decoding: data, as: UTF8.self)
}

/// The app's place on disk, found by its bundle id, as LaunchServices would.
private let installed = URL(fileURLWithPath: "/Applications/Notched.app")

/// Every call the launch made to its opener: the link, then the app.
private final class Opened {
  var calls: [(link: URL, app: URL)] = []
  func open(_ link: URL, _ app: URL) { calls.append((link, app)) }
}

private struct Refused: Error, LocalizedError {
  var errorDescription: String? { "the application is damaged" }
}

/// `notched fit`: finds Notched.app by its bundle id and opens it at the fit, or says how to build it.
@Suite struct FitCommandTests {
  @Test func aFoundAppIsOpenedAtTheFit() throws {
    let opened = Opened()
    var asked: [String] = []
    let launch = FitLaunch.run(
      locate: { id in
        asked.append(id)
        return id == "com.iamramtin.notched" ? installed : nil
      }, open: opened.open)
    #expect(asked == ["com.iamramtin.notched"])
    #expect(launch == .opened(app: installed))
    #expect(opened.calls.count == 1)
    #expect(opened.calls.first?.link.absoluteString == "notched://fit")
    #expect(opened.calls.first?.app == installed)
    #expect(launch.exitStatus == 0)
    #expect(
      launch.text.stdout
        == "opened /Applications/Notched.app: Notched starts the notch fit from its home screen, unless a step is "
        + "running or the home screen names something to fix first\n")
    #expect(launch.text.stderr.isEmpty)
    #expect(
      launch.json
        == .object([
          "app": .string("/Applications/Notched.app"), "build": .string(FitLaunch.buildCommand), "ok": .bool(true),
          "opened": .bool(true),
        ]))
  }

  @Test func aMissingAppIsNotOpenedAndSaysHowToBuildIt() throws {
    let opened = Opened()
    let launch = FitLaunch.run(locate: { _ in nil }, open: opened.open)
    #expect(launch == .missing)
    #expect(opened.calls.isEmpty)
    #expect(launch.exitStatus == 3)
    #expect(FitLaunch.appMissingExitStatus == 3)
    let text = launch.text
    #expect(text.stdout.isEmpty)
    #expect(
      text.stderr.contains(#"(cd apps/NotchedApp && NOTCHED_SIGN_IDENTITY="…" sh scripts/build-app.sh)"#),
      "\(text.stderr)")
    #expect(text.stderr.contains("docs/checking.md#build-notched"), "\(text.stderr)")
    #expect(text.stderr.hasPrefix("notched: "), "\(text.stderr)")
    #expect(
      launch.json
        == .object([
          "app": .null, "build": .string(FitLaunch.buildCommand), "ok": .bool(false), "opened": .bool(false),
        ]))
  }

  @Test func anAppThatDoesNotOpenFailsWithTheSystemsReason() throws {
    let launch = FitLaunch.run(locate: { _ in installed }, open: { _, _ in throw Refused() })
    #expect(launch == .failed(app: installed, reason: "the application is damaged"))
    #expect(launch.exitStatus == 1)
    #expect(launch.text.stdout.isEmpty)
    #expect(
      launch.text.stderr == "notched: /Applications/Notched.app did not open: the application is damaged\n",
      "\(launch.text.stderr)")
    #expect(launch.json["app"] == .string("/Applications/Notched.app"))
    #expect(launch.json["opened"] == .bool(false))
    #expect(launch.json["ok"] == .bool(false))
  }

  /// The build command the message names is the script that builds the app.
  @Test func theBuildCommandRunsTheAppsBuildScript() throws {
    let script = packageRoot.appendingPathComponent("apps/NotchedApp/scripts/build-app.sh")
    #expect(FileManager.default.fileExists(atPath: script.path))
    let body = try String(contentsOf: script, encoding: .utf8)
    #expect(body.contains("build/Notched.app"))
    #expect(FitLaunch.buildCommand.contains("cd apps/NotchedApp && "))
    #expect(FitLaunch.buildCommand.hasSuffix(" sh scripts/build-app.sh)"))
  }

  /// The guide the message names is a heading of that page, by the anchor GitHub gives it.
  @Test func theBuildGuideIsASectionOfItsPage() throws {
    let parts = FitLaunch.buildGuide.split(separator: "#").map(String.init)
    try #require(parts.count == 2)
    let page = try String(contentsOf: packageRoot.appendingPathComponent(parts[0]), encoding: .utf8)
    let anchors = page.split(separator: "\n").filter { $0.hasPrefix("#") }.map { line in
      String(
        line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces).lowercased()
          .filter { $0.isLetter || $0.isNumber || $0 == " " || $0 == "-" }
          .map { $0 == " " ? "-" : $0 })
    }
    #expect(anchors.contains(parts[1]), "\(parts[0]) has no heading for #\(parts[1])")
  }

  @Test func notchedListsFitWithItsJSONFlag() throws {
    let text = try help("fit")
    #expect(text.contains("Open Notched.app at the notch fit"), "\(text)")
    #expect(text.contains("--json"), "\(text)")
    #expect(text.contains("com.iamramtin.notched"), "\(text)")
  }
}
