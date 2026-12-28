import Foundation
import NotchedCore
import NotchedProfiles
import NotchedTestSupport
import NotchedTools
import Testing

#if canImport(NotchedMac)
  import NotchedMac

  /// A built-in display of a model no catalogue or profile knows, reporting a notch, so no profile is a failure.
  private func facts(builtIn: Bool = true, model: String = "Test1,1") -> DisplayFacts {
    let key = ProfileKey(
      modelIdentifier: model, panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)
    let inputs = ReportedInputs(
      key: key, osVersion: "0.0", osBuild: "0A0", framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
      pointHeight: 982, backingScale: 2, refreshRate: 60, screenFrame: Rect(x: 0, y: 0, width: 1512, height: 982),
      visibleFrame: Rect(x: 0, y: 0, width: 1512, height: 950),
      safeAreaInsets: ReportedGeometry.Insets(top: 32, left: 0, bottom: 0, right: 0),
      auxiliaryTopLeftArea: Rect(x: 0, y: 950, width: 664, height: 32),
      auxiliaryTopRightArea: Rect(x: 848, y: 950, width: 664, height: 32))
    return DisplayFacts(inputs, displayID: 1, isMain: true, isBuiltIn: builtIn, name: "Test display")
  }

  /// No profile, answered the same way on every Mac. The `notched` commands read the display through macOS and have no
  /// seam for fake display facts, so a command line cannot be forced to no profile deterministically (the shipped
  /// profiles may cover the Mac running the test); these cases drive the operations the commands print and exit from:
  /// `chosenProfile` (show, compare, export, design, validate-shape with no PROFILE) throws what `builtInProfile` throws,
  /// and the command prints its `json` and exits with its `exitStatus`; `identify` prints `identifyDocument` and exits
  /// with its failure's status. `doctor` is driven end to end with `--record` in DoctorCommandTests.
  @Suite struct NoProfileAnswerTests {
    @Test func theBuiltInProfileWithNoneIsExitFourAndTheSharedJSONShape() throws {
      let error = try #require(
        thrownError {
          _ = try Operations.builtInProfile([facts()], profiles: [])
        })
      #expect(error.code == .noProfile && error.exitStatus == 4)
      let doc = error.json
      #expect(doc["ok"] == .bool(false) && doc["error"] == .string("no-profile"))
      let message = try #require(doc["message"]?.stringValue)
      #expect(message.hasPrefix("no profile for the built-in display (Test1,1) among"), "\(message)")
    }

    /// `identify` says in one line that a source describes a hole and a hole fit is next, for a catalogued hole Mac
    /// with a reported rectangle and no profile; a Mac the catalogue does not state gets the plain no-profile line.
    @Test func identifyNamesTheStatedHoleOfAMacWithAReportedRectangle() throws {
      let hole = try Operations.identifyText(
        [facts(model: "Mac17,10")], profiles: [], catalogue: BundledCatalogue.catalogue)
      #expect(
        hole.contains(
          "cut-out kind unknown: a source describes a hole (sixcolors-review) and a hole fit is the next step"),
        "\(hole)")
      let plain = try Operations.identifyText([facts()], profiles: [], catalogue: BundledCatalogue.catalogue)
      #expect(!plain.contains("describes a hole") && plain.contains("no published profile for Test1,1"), "\(plain)")
    }

    @Test func noBuiltInDisplayIsADisplayFailureNotNoProfile() throws {
      let error = try #require(
        thrownError {
          _ = try Operations.builtInProfile([facts(builtIn: false)], profiles: [])
        })
      #expect(error.code == .display && error.exitStatus == 1)
    }

    @Test func identifyKeepsTheListingAndAddsTheFailureWithExitFour() throws {
      let (document, failure) = try Operations.identifyDocument([facts()], profiles: [])
      #expect(failure?.exitStatus == 4)
      #expect(document["ok"] == .bool(false) && document["error"] == .string("no-profile"))
      #expect(document["message"] == .string("no profile published for Test1,1"))
      #expect(document["displays"]?.arrayValue?.count == 1)
    }

    @Test func aMatchingProfileIsNoFailureAnywhere() throws {
      let seed = try loadProfile(atPath: packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json").path)
      #expect(try Operations.builtInProfile([facts()], profiles: [seed]).id == seed.id)
      let (document, failure) = try Operations.identifyDocument([facts()], profiles: [seed])
      #expect(failure == nil && document["ok"] == .bool(true) && document["error"] == nil)
    }
  }
#endif
