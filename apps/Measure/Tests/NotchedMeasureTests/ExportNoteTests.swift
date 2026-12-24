import AppKit
import Foundation
import NotchedCore
import SwiftUI
import Testing

@testable import NotchedMeasure

/// The published seed vector, for a view that needs a profile to show.
func seedVectorProfile() throws -> Profile {
  let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
  let data = try Data(contentsOf: root.appendingPathComponent("vectors/profile-synthetic-seed.json"))
  return try #require(try validateProfile(bytes: [UInt8](data)).profile)
}

/// After Export profile… the report says where the file went and gives the command that sends it, ready to paste.
struct ExportNoteTests {
  @Test func theNoteNamesThePathAndTheCommand() {
    #expect(
      exportedNote(path: "/Users/a/profile.json")
        == "Saved to /Users/a/profile.json. To send it for review: notched contribute '/Users/a/profile.json'")
  }

  /// A path with a space and a comma, as a profile's id has, stays one shell word.
  @Test func aPathWithASpaceAndACommaIsQuoted() {
    let path = "/Users/a/My Profiles/Mac17,2-3024x1964.json"
    #expect(exportedNote(path: path).hasSuffix("notched contribute '/Users/a/My Profiles/Mac17,2-3024x1964.json'"))
  }

  /// A single quote in the path closes the quotes, is escaped, and opens them again.
  @Test func aSingleQuoteIsEscapedTheShellsWay() {
    #expect(shellQuoted("/Users/a/it's.json") == #"'/Users/a/it'\''s.json'"#)
    #expect(exportedNote(path: "/x/o'k.json").hasSuffix(#"notched contribute '/x/o'\''k.json'"#))
  }

  /// The note appears under the buttons only once a save has happened.
  @Test @MainActor func theNoteShowsOnlyAfterASave() throws {
    try withTemporaryStorageRoot {
      let model = AppModel()
      let profile = try seedVectorProfile()
      @MainActor func pixels() throws -> Data {
        let image = try render(
          ReportActions(model: model, profile: profile).frame(
            maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading
          ).measureLook(), size: CGSize(width: 600, height: 80))
        return try #require(image.dataProvider?.data as Data?)
      }
      let before = try pixels()
      model.exportedPath = "/Users/a/profile.json"
      let after = try pixels()
      #expect(before != after)
      model.exportedPath = nil
      #expect(try pixels() == before)
    }
  }
}
