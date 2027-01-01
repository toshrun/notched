import Foundation
import NotchFitCore
import NotchedCore
import Testing

/// The handle made for an observer: from the model identifier alone, valid under the schema, and never holding a name
/// of a person, an account, a computer or a folder.
@Suite(.serialized) struct MadeHandleTests {
  /// The model identifiers of every Mac in the catalogue.
  private func catalogueIdentifiers() throws -> [String] {
    let url = packageRoot.appendingPathComponent("Sources/NotchedProfiles/Catalogue/models.json")
    let object = try JSONSerialization.jsonObject(with: try Data(contentsOf: url)) as? [String: Any]
    let models = try #require(object?["models"] as? [[String: Any]])
    return models.compactMap { $0["modelIdentifier"] as? String }
  }

  /// The pattern the profile schema gives a handle.
  private func schemaHandlePattern() throws -> String {
    let url = packageRoot.appendingPathComponent("schema/profile.schema.json")
    func find(_ value: Any) -> String? {
      if let object = value as? [String: Any] {
        if let handle = object["handle"] as? [String: Any], let pattern = handle["pattern"] as? String {
          return pattern
        }
        return object.values.lazy.compactMap(find).first
      }
      if let array = value as? [Any] { return array.lazy.compactMap(find).first }
      return nil
    }
    return try #require(find(try JSONSerialization.jsonObject(with: try Data(contentsOf: url))))
  }

  @Test func aHandleIsTheModelIdentifierInLowerCaseAndFourRandomCharacters() {
    var generator = SplitMix64(seed: 1)
    let handle = madeHandle(modelIdentifier: "Mac17,2", using: &generator)
    #expect(handle.range(of: #"^mac17-2-[a-z0-9]{4}$"#, options: .regularExpression) != nil, "\(handle)")
    var again = SplitMix64(seed: 1)
    #expect(madeHandle(modelIdentifier: "Mac17,2", using: &again) == handle, "the generator alone picks the four")
    #expect(madeHandle(modelIdentifier: "Mac17,2", using: &again) != handle)
  }

  @Test func noIdentifierStartsWithMac() {
    var generator = SplitMix64(seed: 2)
    for identifier in [nil, "", ",,", "--"] as [String?] {
      let handle = madeHandle(modelIdentifier: identifier, using: &generator)
      #expect(handle.range(of: #"^mac-[a-z0-9]{4}$"#, options: .regularExpression) != nil, "\(handle)")
    }
  }

  @Test func everyCatalogueModelMakesAHandleTheSchemaAccepts() throws {
    let identifiers = try catalogueIdentifiers()
    try #require(identifiers.count > 10)
    let pattern = try schemaHandlePattern()
    #expect(pattern == #"^[A-Za-z0-9][A-Za-z0-9_-]{0,38}$"#)
    var generator = SplitMix64(seed: 3)
    for identifier in identifiers + ["  Odd, Mac (2030) ", String(repeating: "MacBookPro99,9", count: 4)] {
      let handle = madeHandle(modelIdentifier: identifier, using: &generator)
      #expect(handle.range(of: pattern, options: .regularExpression) != nil, "\(identifier): \(handle)")
      #expect(isValidHandle(handle), "\(identifier): \(handle)")
    }
  }

  /// Made-up names of an account, a person, a computer and a home folder, and this machine's own account and host
  /// names, each set in the environment where it can be: no handle of a thousand holds any part of them. The made-up
  /// names' parts of three characters or more are checked; of the machine's, only parts of five or more, which no
  /// handle's four random characters after its `-` can hold by chance, so the test passes alike on any host.
  @Test func noHandleHoldsAnAccountComputerOrFolderName() {
    let made = ["someone", "Dana Someone", "Someones-MacBook-Air", "/Users/someone"]
    let machine = [
      NSUserName(), NSFullUserName(), ProcessInfo.processInfo.hostName, NSHomeDirectory(),
      FileManager.default.homeDirectoryForCurrentUser.lastPathComponent,
    ]
    let before = ["USER", "LOGNAME"].map { ($0, ProcessInfo.processInfo.environment[$0]) }
    setenv("USER", "someone", 1)
    setenv("LOGNAME", "someone", 1)
    defer {
      for (name, value) in before {
        if let value { setenv(name, value, 1) } else { unsetenv(name) }
      }
    }
    let identifier = "Mac17,2"
    let prefix = "mac17-2"
    func parts(of names: [String], atLeast length: Int) -> Set<String> {
      Set(
        names.flatMap { name in
          name.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init)
        }
      ).filter { $0.count >= length && !prefix.contains($0) }
    }
    let parts = parts(of: made, atLeast: 3).union(parts(of: machine, atLeast: 5))
    #expect(parts.isSuperset(of: ["someone", "dana", "someones", "macbook", "air", "users"]))
    var generator = SplitMix64(seed: 4)
    for _ in 0..<1000 {
      let handle = madeHandle(modelIdentifier: identifier, using: &generator)
      for part in parts { #expect(!handle.contains(part), "\(handle) holds \(part)") }
    }
  }
}
