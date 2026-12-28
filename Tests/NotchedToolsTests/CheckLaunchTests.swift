import Foundation
import NotchFitCore
import NotchedCore
import Testing

@testable import NotchedTools

private let installed = URL(fileURLWithPath: "/Applications/Notched.app")

/// Every call the launch made to its opener: the link, then the app.
private final class Opened {
  var calls: [(link: URL, app: URL)] = []
  func open(_ link: URL, _ app: URL) { calls.append((link, app)) }
}

private struct Refused: Error, LocalizedError {
  var errorDescription: String? { "the application is damaged" }
}

@Suite struct CheckLaunchTests {
  @Test func withNoOptionsTheAppIsOpenedAtTheBareCheckLink() throws {
    let opened = Opened()
    var asked: [String] = []
    let launch = try CheckLauncher.run(
      CheckRequest(),
      locate: { id in
        asked.append(id)
        return installed
      }, open: opened.open)
    #expect(asked == ["com.iamramtin.notched"])
    #expect(launch == .opened(app: installed))
    #expect(opened.calls.map(\.link.absoluteString) == ["notched://check"])
    #expect(opened.calls.map(\.app) == [installed])
    let text = launch.text(openedNote: CheckLauncher.openedNote)
    #expect(
      text.stdout
        == "opened /Applications/Notched.app: Notched starts the edge check at once, unless a step is running\n")
    #expect(text.stderr.isEmpty)
  }

  @Test func everyOptionIsInTheLinkAndTheAppReadsThemBack() throws {
    let request = CheckRequest(profile: "/p/x.json", profiles: "/p", checks: "/c", style: "glow")
    let link = try CheckLauncher.link(for: request)
    #expect(link.absoluteString == "notched://check?profile=/p/x.json&profiles=/p&checks=/c&style=glow")
    let items = try #require(URLComponents(url: link, resolvingAgainstBaseURL: false)?.queryItems)
    #expect(
      try CheckOptions(queryItems: items)
        == CheckOptions(profile: "/p/x.json", profiles: "/p", checks: "/c", style: .glow))
  }

  @Test func aStyleThatIsNeitherCrispNorGlowIsAUsageErrorAndNothingIsLookedFor() {
    for style in ["soft", "Crisp", ""] {
      var looked = false
      do {
        _ = try CheckLauncher.run(
          CheckRequest(style: style),
          locate: { _ in
            looked = true
            return installed
          }, open: { _, _ in })
        Issue.record("\(style) was accepted")
      } catch let e as NotchedError {
        #expect(e.code == .usage && e.exitStatus == 2 && e.message.contains("crisp or glow"))
        #expect(!looked)
      } catch {
        Issue.record("\(error)")
      }
    }
    #expect(throws: Never.self) { try CheckLauncher.checkStyle("crisp") }
    #expect(throws: Never.self) { try CheckLauncher.checkStyle("glow") }
    #expect(throws: Never.self) { try CheckLauncher.checkStyle(nil) }
  }

  @Test func aMissingAppIsExitThreeWithTheBuildCommand() throws {
    let opened = Opened()
    let launch = try CheckLauncher.run(CheckRequest(), locate: { _ in nil }, open: opened.open)
    #expect(launch == .missing && launch.exitStatus == 3 && opened.calls.isEmpty)
    #expect(launch.text(openedNote: CheckLauncher.openedNote).stderr.contains(FitLaunch.buildCommand))
  }

  @Test func anAppThatDoesNotOpenFailsWithTheSystemsReason() throws {
    let launch = try CheckLauncher.run(CheckRequest(), locate: { _ in installed }, open: { _, _ in throw Refused() })
    #expect(launch == .failed(app: installed, reason: "the application is damaged") && launch.exitStatus == 1)
  }

  @Test func pathsBecomeAbsoluteAndAnIdStaysAsTyped() {
    let existing: Set<String> = ["/work/mine.json"]
    let request = CheckRequest(profile: "mine.json", profiles: "seeds/../seeds", checks: "~/checks")
    let resolved = CheckLauncher.resolved(request, workingDirectory: "/work", exists: { existing.contains($0) })
    #expect(resolved.profile == "/work/mine.json")
    #expect(resolved.profiles == "/work/seeds")
    #expect(resolved.checks == (NSHomeDirectory() as NSString).appendingPathComponent("checks"))
    let id = CheckLauncher.resolved(
      CheckRequest(profile: "Mac17,2-3024x1964-hand-fit-2026-11-07"), workingDirectory: "/work", exists: { _ in false })
    #expect(id.profile == "Mac17,2-3024x1964-hand-fit-2026-11-07", "an id is not a path")
    #expect(CheckLauncher.resolved(CheckRequest(), workingDirectory: "/work", exists: { _ in true }) == CheckRequest())
  }
}
