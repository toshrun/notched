import Foundation
import NotchedCore
import NotchedTools
import Testing

#if canImport(NotchedMac)
  import NotchedMac
#endif

/// `notched contribute` prepares the "Submit a profile" form: the digest, the validation line, and the display filled
/// in, the profile itself left to attach, and nothing about where the file lies.
@Suite struct ProfileContributionTests {
  private let seed = packageRoot.appendingPathComponent("vectors/profile-synthetic-seed.json")

  /// The address's fields by id, percent-decoded.
  private func fields(_ address: String) throws -> [String: String] {
    let items = try #require(URLComponents(string: address)?.queryItems)
    return Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value ?? "") })
  }

  /// The seed's key, and another Mac's: the same panel on another model.
  private func keys() throws -> (seed: ProfileKey, other: ProfileKey) {
    let key = try #require(try validateProfile(bytes: [UInt8](try Data(contentsOf: seed))).profile).key
    var other = key
    other.modelIdentifier = "Mac15,13"
    return (key, other)
  }

  @Test func theFormCarriesTheDigestTheValidationAndTheDisplay() throws {
    let bytes = [UInt8](try Data(contentsOf: seed))
    let identify = "Built-in Retina Display (1, main): Test1,1, panel 3024×1964\n  profile synthetic-seed"
    let k = try keys()
    let mac = ContributingMac(displays: [.init(key: k.seed, identify: identify)])
    let c = try Operations.profileContribution(bytes: bytes, fileName: "profile-synthetic-seed.json", mac: mac)
    #expect(c.displayLeftOut == nil)
    #expect(c.form.hasPrefix("https://github.com/toshrun/notched/issues/new?template=submit-profile.yml&"), "\(c.form)")
    let f = try fields(c.form)
    #expect(Set(f.keys) == ["template", "digest", "validate", "identify"], "\(f.keys)")
    #expect(f["digest"] == c.profile.digest && f["digest"]?.hasPrefix("sha256:") == true)
    #expect(f["validate"] == "profile-synthetic-seed.json: valid, status seed")
    #expect(f["identify"] == identify)
    // no field is the profile itself, and no space, newline or ampersand is left unencoded
    #expect(f["profile"] == nil)
    let query = try #require(c.form.split(separator: "?", maxSplits: 1).last)
    #expect(!query.contains(" ") && !query.contains("\n") && query.split(separator: "&").count == 4)
  }

  /// The form is public, so it carries the profile's display alone: another display's name can be one the person
  /// chose, and it says nothing about the profile's.
  @Test func onlyTheProfilesDisplayReachesTheForm() throws {
    let k = try keys()
    let own = "Built-in Retina Display (1, main): Test1,1, panel 3024×1964\n  profile synthetic-seed"
    let other = "Kitchen TV via AirPlay (2): Mac15,13, panel 3024×1964"
    let mac = ContributingMac(displays: [.init(key: k.other, identify: other), .init(key: k.seed, identify: own)])
    let c = try Operations.profileContribution(
      bytes: [UInt8](try Data(contentsOf: seed)), fileName: "seed.json", mac: mac)
    let filled = try #require(try fields(c.form)["identify"], "\(c.form)")
    #expect(filled == own)
    #expect(!filled.contains("Kitchen TV") && !filled.contains("Mac15,13"), "\(filled)")
    #expect(!c.form.contains("Kitchen"), "\(c.form)")
  }

  /// Off macOS, or with no display read, the display field is left out rather than filled with nothing, and the note
  /// says no display could be read here, naming the profile's model and panel.
  @Test func withNoDisplayTheFieldIsLeftOut() throws {
    let c = try Operations.profileContribution(
      bytes: [UInt8](try Data(contentsOf: seed)), fileName: "seed.json", mac: nil)
    let f = try fields(c.form)
    #expect(f["identify"] == nil && f["validate"] == "seed.json: valid, status seed")
    #expect(c.displayLeftOut == .noDisplayRead)
    #expect(
      Operations.displayLeftOutNote(c.profile, .noDisplayRead)
        == "display: left out, as no display could be read here; fill in the form's Display field with `notched identify` run on the profile's Mac (Test1,1, panel 3024×1964)"
    )
  }

  /// A Mac none of whose displays has the profile's key says nothing about the profile's display: the field is left
  /// for the person, and the note names the profile's model and panel.
  @Test func anotherMacsDisplayIsLeftOut() throws {
    let k = try keys()
    let mac = ContributingMac(displays: [.init(key: k.other, identify: "Built-in Retina Display (1, main): Mac15,13")])
    let c = try Operations.profileContribution(
      bytes: [UInt8](try Data(contentsOf: seed)), fileName: "seed.json", mac: mac)
    #expect(try fields(c.form)["identify"] == nil, "\(c.form)")
    #expect(c.displayLeftOut == .notThisMac)
    #expect(Operations.formDisplay(for: c.profile, on: mac) == nil)
    #expect(
      Operations.displayLeftOutNote(c.profile, .notThisMac)
        == "display: left out, as this Mac is not the profile's (Test1,1, panel 3024×1964); fill in the form's Display field with `notched identify` run on that Mac"
    )
  }

  /// A Mac with no display is no display read: the note must not say this Mac is not the profile's.
  @Test func aMacWithNoDisplayIsNoDisplayRead() throws {
    let c = try Operations.profileContribution(
      bytes: [UInt8](try Data(contentsOf: seed)), fileName: "seed.json", mac: ContributingMac(displays: []))
    #expect(try fields(c.form)["identify"] == nil, "\(c.form)")
    #expect(c.displayLeftOut == .noDisplayRead)
  }

  /// The form is public, so a path given as the file's name reaches it as the name alone.
  @Test func aPathReachesTheFormAsTheNameAlone() throws {
    let c = try Operations.profileContribution(
      bytes: [UInt8](try Data(contentsOf: seed)), fileName: "/Users/someone/Desktop/seed.json", mac: nil)
    let validate = try fields(c.form)["validate"]
    #expect(validate == "seed.json: valid, status seed")
    #expect(!c.form.contains("someone"), "\(c.form)")
  }

  #if canImport(NotchedMac)
    /// A display with `key`, as macOS reports it.
    private func display(_ id: UInt32, _ key: ProfileKey, name: String? = nil) -> DisplayFacts {
      DisplayFacts(
        displayID: id, isMain: id == 1, isBuiltIn: id == 1, name: name ?? "Display \(id)", key: key,
        fingerprint: Fingerprint(reportedNotch: nil, scale: 2),
        geometry: DisplayGeometry(
          panelWidth: key.panelWidth, panelHeight: key.panelHeight, framebufferWidth: key.panelWidth,
          framebufferHeight: key.panelHeight, pointWidth: Double(key.panelWidth) / 2,
          pointHeight: Double(key.panelHeight) / 2))
    }

    /// `contribute` reads each of this Mac's displays into its key and its `identify` lines, so the profile's display
    /// reaches the form and another display, named by the person, does not.
    @Test func thisMacsDisplaysReachTheForm() throws {
      let k = try keys()
      let displays = [display(1, k.other, name: "Kitchen TV via AirPlay"), display(2, k.seed)]
      let mac = try #require(Operations.contributingMac(displays, profiles: []))
      #expect(mac.displays.map(\.key) == [k.other, k.seed])
      let allLines = try Operations.identifyText(displays, profiles: [])
      #expect(mac.displays.map(\.identify).joined(separator: "\n") == allLines)
      let c = try Operations.profileContribution(
        bytes: [UInt8](try Data(contentsOf: seed)), fileName: "seed.json", mac: mac)
      let filled = try #require(try fields(c.form)["identify"], "\(c.form)")
      let ownLines = try Operations.identifyText([displays[1]], profiles: [])
      #expect(filled == ownLines)
      #expect(!filled.contains("Kitchen TV"), "\(filled)")
      #expect(c.displayLeftOut == nil)
    }

    /// With no display read there is no Mac to fill the field from.
    @Test func noDisplayIsNoMac() {
      #expect(Operations.contributingMac([], profiles: []) == nil)
    }
  #endif

  /// An invalid profile builds no address, and the error names every problem the validator finds, not the first few.
  @Test func anInvalidProfileNamesEveryProblem() throws {
    let bytes = Array(#"{"schema": "notched-profile/0.0", "status": "certain"}"#.utf8)
    let problems = try validateProfile(bytes: bytes).problems
    #expect(problems.count >= 6, "the fixture must have more problems than a short list shows: \(problems)")
    do {
      _ = try Operations.profileContribution(bytes: bytes, fileName: "bad.json", mac: nil)
      Issue.record("an invalid profile made a form")
    } catch let e as NotchedError {
      #expect(e.code == .profile)
      #expect(e.message.hasPrefix("bad.json is not a valid profile: "), "\(e.message)")
      for p in problems { #expect(e.message.contains(p), "missing: \(p)") }
      // the terminal text lists them one per line; the schema validator's order varies between runs
      let lines = try #require(e.brief).split(separator: "\n").map(String.init)
      #expect(lines.first == "bad.json is not a valid profile:")
      #expect(lines.dropFirst().sorted() == problems.map { "  \($0)" }.sorted(), "\(lines)")
    }
  }
}
