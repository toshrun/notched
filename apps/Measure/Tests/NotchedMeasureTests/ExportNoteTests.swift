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
  @Test func theNoteNamesTheFolderAndTheCommand() {
    #expect(exportFolder(path: "/Users/a/profile.json") == "/Users/a")
    #expect(contributeCommand(path: "/Users/a/profile.json") == "notched contribute '/Users/a/profile.json'")
  }

  /// A path with a space and a comma, as a profile's id has, stays one shell word, and its folder is the path up to
  /// the file's name.
  @Test func aPathWithASpaceAndACommaIsQuoted() {
    let path = "/Users/a/My Profiles/Mac17,2-3024x1964.json"
    #expect(contributeCommand(path: path) == "notched contribute '/Users/a/My Profiles/Mac17,2-3024x1964.json'")
    #expect(exportFolder(path: path) == "/Users/a/My Profiles")
  }

  /// A file at the root of the disk is in the root folder, never in a folder with no name.
  @Test func aFileAtTheRootIsInTheRoot() {
    #expect(exportFolder(path: "/profile.json") == "/")
  }

  /// A single quote in the path closes the quotes, is escaped, and opens them again.
  @Test func aSingleQuoteIsEscapedTheShellsWay() {
    #expect(shellQuoted("/Users/a/it's.json") == #"'/Users/a/it'\''s.json'"#)
    #expect(contributeCommand(path: "/x/o'k.json") == #"notched contribute '/x/o'\''k.json'"#)
  }

  /// Copy leaves the command alone on the pasteboard, as plain text, in place of everything it held: a rich-text copy
  /// left beside it would be what a rich editor pastes.
  @Test func copyPutsTheCommandAloneOnThePasteboard() throws {
    let pasteboard = NSPasteboard(name: NSPasteboard.Name("notched-measure-test-\(UUID().uuidString)"))
    defer { pasteboard.releaseGlobally() }
    pasteboard.clearContents()
    pasteboard.setString("held before", forType: .string)
    pasteboard.setData(Data(#"{\rtf1 held before}"#.utf8), forType: .rtf)
    let command = contributeCommand(path: "/Users/a/My Profiles/p.json")
    #expect(copyText(command, to: pasteboard))
    #expect(pasteboard.string(forType: .string) == command)
    #expect(pasteboard.data(forType: .rtf) == nil, "\(pasteboard.types ?? [])")
  }

  /// The note appears under the buttons only once a save has happened.
  @Test @MainActor func theNoteShowsOnlyAfterASave() throws {
    try withTemporaryStorageRoot {
      let model = AppModel()
      let profile = try seedVectorProfile()
      @MainActor func pixels() throws -> Data {
        let rep = try render(
          ReportActions(model: model, profile: profile).frame(
            maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading
          ).measureLook(), size: CGSize(width: 600, height: 120))
        let image = try #require(rep.cgImage)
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
