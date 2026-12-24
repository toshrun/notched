import Foundation
import NotchedCore
import NotchedTools
import Testing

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
    let mac = ContributingMac(displayKeys: [k.other, k.seed], identify: identify)
    let c = try Operations.profileContribution(bytes: bytes, fileName: "profile-synthetic-seed.json", mac: mac)
    #expect(!c.displayLeftOut)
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

  /// Off macOS, or with no display read, the display field is left out rather than filled with nothing, and there is
  /// no other Mac to name.
  @Test func withNoDisplayTheFieldIsLeftOut() throws {
    let c = try Operations.profileContribution(
      bytes: [UInt8](try Data(contentsOf: seed)), fileName: "seed.json", mac: nil)
    let f = try fields(c.form)
    #expect(f["identify"] == nil && f["validate"] == "seed.json: valid, status seed")
    #expect(!c.displayLeftOut)
  }

  /// A Mac none of whose displays has the profile's key says nothing about the profile's display: the field is left
  /// for the person, and the note names the profile's model and panel.
  @Test func anotherMacsDisplayIsLeftOut() throws {
    let k = try keys()
    let mac = ContributingMac(displayKeys: [k.other], identify: "Built-in Retina Display (1, main): Mac15,13")
    let c = try Operations.profileContribution(
      bytes: [UInt8](try Data(contentsOf: seed)), fileName: "seed.json", mac: mac)
    #expect(try fields(c.form)["identify"] == nil, "\(c.form)")
    #expect(c.displayLeftOut)
    #expect(Operations.formDisplay(for: c.profile, on: mac) == nil)
    #expect(
      Operations.displayLeftOutNote(c.profile)
        == "display: left out, as this Mac is not the profile's (Test1,1, panel 3024×1964); fill in the form's Display field with `notched identify` run on that Mac"
    )
  }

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
