// The Inspector's card as the drawings draw it (docs/design/screens/inspector.svg, inspector-empty.svg): its title and
// chip, its rows by part, each left out when the profile does not state it, and a file that does not open.
import Foundation
import NotchFit
import NotchedCore
import NotchedDesign
import Testing

@testable import NotchedMeasure

@MainActor
@Suite struct InspectorCardTests {
  /// A model that knows no display, named as the catalogue names the made-up Mac, with `profile` open.
  private func model(_ profile: Profile? = nil) throws -> AppModel {
    let model = try withTemporaryStorageRoot { AppModel(readDisplay: { nil }, notifications: NotificationCenter()) }
    model.macName = ReportScenes.macName
    model.inspected = profile
    return model
  }

  /// A hand fit with the screen's corners has each row of the drawing, in its order and its part's colour: the notch's
  /// box, its lower corners' and its shoulders' radii as `notched compare-profiles` reads them, then R 76px and Square
  /// for the screen's top and bottom corners; the chip says Hand fit and the title names the Mac.
  @Test func aHandFitWithScreenCornersHasEachRow() throws {
    let profile = try ReportScenes.handFitWithCorners()
    let state = InspectorCardState(model: try model(profile))
    #expect(state.title == ReportScenes.macName)
    #expect(state.chip == MeasureChip(text: "Hand fit", icon: .tick, tint: .handFit))
    #expect(state.rows.map(\.label) == ["Notch", "Lower corners", "Shoulders", "Top corners", "Bottom corners"])
    #expect(state.rows.map(\.part) == [.notch, .lowerCorners, .shoulders, .screenCorners, .screenCorners])

    let shape = try #require(contourShape(profile))
    func whole(_ v: Double?) -> String { v.map { String(Int($0.rounded())) } ?? "none" }
    func pair(_ kind: CurveSegment.Kind) -> String {
      let (l, r) = (whole(segmentRadius(shape, kind, .left)), whole(segmentRadius(shape, kind, .right)))
      return l == r ? "\(l)px" : "\(l) and \(r)px"
    }
    #expect(state.rows[1].value == pair(.corner))
    #expect(state.rows[2].value == pair(.shoulder))
    #expect(state.rows[1].value != state.rows[2].value, "the corners and the shoulders differ in this notch")
    #expect(state.rows[3].value == "R 76px" && state.rows[4].value == "Square")

    // the notch's box leaves the shoulders out: as wide as its sides, as deep as the contour
    let polygon = profile.polygon
    let sides = polygon.indices.filter { shape.vertexSegments[$0]?.kind == .side }.map { polygon[$0].x }
    let ys = polygon.map(\.y)
    let width = try #require(sides.max()) - (try #require(sides.min()))
    let depth = try #require(ys.max()) - (try #require(ys.min()))
    #expect(state.rows[0].value == "\(whole(width)) × \(whole(depth))px")
    #expect(state.details.first == profile.id, "the old lines sit behind Details")
    #expect(state.buttons.map(\.title) == ["Open"] && state.buttons.first?.primary == true)
    #expect(state.action(isReturn: true, characters: nil) == .open, "Return opens a profile")

    // a profile that states no screen corners and has no shoulders has no row for them
    let bare = InspectorCardState(model: try model(try syntheticProfile()))
    #expect(bare.rows.map(\.label) == ["Notch", "Lower corners"])
    #expect(bare.rows.first?.value == "368 × 64px")
    #expect(bare.chip == MeasureChip(text: "Imported", icon: .tick, tint: .plain), "a row mask is imported")
  }

  /// A hole has its box and no notch rows: no lower corners and no shoulders.
  @Test func aHoleHasNoNotchRows() throws {
    let hole = try syntheticProfile("vectors/schema-0.4/profile-synthetic-hole.json")
    let state = InspectorCardState(model: try model(hole))
    #expect(state.rows.map(\.label) == ["Hole"])
    #expect(state.rows.first?.value.hasSuffix("px") == true)
  }

  /// A file that is not a valid profile leaves the open profile open, and the card says which file and why; a good
  /// file then clears the reason.
  @Test func anInvalidFileLeavesTheOpenProfileAndSaysWhy() throws {
    let profile = try ReportScenes.handFitWithCorners()
    let model = try model(profile)
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("inspect-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let junk = folder.appendingPathComponent("notes.json")
    try Data("{\"id\": 1}".utf8).write(to: junk)
    model.inspect(junk)
    #expect(model.inspected == profile, "the open profile stays open")
    let state = InspectorCardState(model: model)
    #expect(state.failure?.hasPrefix("notes.json is not a valid profile") == true, "\(state.failure ?? "no reason")")
    #expect(state.rows.count == 5, "the card still shows the open profile")

    model.inspect(folder.appendingPathComponent("gone.json"))
    #expect(model.inspected == profile && model.inspectFailure == "gone.json cannot be opened.")

    let good = folder.appendingPathComponent("seed.json")
    try FileManager.default.copyItem(at: try vector("vectors/profile-synthetic-seed.json"), to: good)
    model.inspect(good)
    #expect(model.inspected?.id == (try syntheticProfile()).id && model.inspectFailure == nil)
  }

  /// With no profile open, the card says so and offers the violet Open.
  @Test func noProfileOpenAsksForOne() throws {
    let state = InspectorCardState(model: try model())
    #expect(state.title == "No profile open" && state.line == "Open a profile to inspect it.")
    #expect(state.chip == nil && state.outline == nil && state.rows.isEmpty)
    #expect(state.action(isReturn: true, characters: nil) == .open)
  }

  /// The repository's file at `path`.
  private func vector(_ path: String) throws -> URL {
    URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
      .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent(path)
  }
}
