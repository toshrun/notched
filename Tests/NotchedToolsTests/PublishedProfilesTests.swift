import Foundation
import NotchedCore
import NotchedProfiles
import NotchedTools
import Testing

#if canImport(NotchedMac)
  import NotchedMac
#endif

/// The synthetic seed promoted to `status` in memory, with the fields that status needs, and sealed again. For tests
/// only: the geometry is the synthetic seed's, not a measurement.
private func promoted(to status: ProfileStatus, id: String, date: String = "2026-11-04") throws -> Profile {
  var p = try loadProfile(atPath: seedVector)
  p.id = id
  p.status = status
  p.error = ProfileError(contourMax95Straight: 0.1, contourMax95Corner: 0.3)
  p.measurements = [Measurement(method: .edgeIntegration, version: "0.0.0", date: date, contributor: "test")]
  p.evidenceDigest = SHA256.hash(Array("evidence".utf8)).prefixed
  return try p.sealed()
}

/// The published profiles are searched with any profile directories: by id, for the built-in display, and for each
/// display `identify` and `list_displays` report.
@Suite struct PublishedProfilesTests {
  let vectors = packageRoot.appendingPathComponent("vectors").path

  @Test func publishedProfilesJoinTheDirectoriesOnce() throws {
    let measured = try promoted(to: .measured, id: "synthetic-measured")
    let seed = try loadProfile(atPath: seedVector)
    #expect(Operations.profiles(in: [], published: [measured]).map(\.id) == ["synthetic-measured"])
    #expect(Operations.profiles(in: [vectors], published: []).map(\.id) == ["synthetic-seed"])
    // a published profile also in a directory is listed once
    #expect(
      Operations.profiles(in: [vectors], published: [seed, measured]).map(\.id) == [
        "synthetic-seed", "synthetic-measured",
      ])
  }

  @Test func aPublishedProfileResolvesByID() throws {
    let measured = try promoted(to: .measured, id: "synthetic-measured")
    #expect(
      try Operations.resolveProfile("synthetic-measured", directories: [vectors], published: [measured]) == measured)
    #expect(throws: NotchedError.self) {
      try Operations.resolveProfile("synthetic-measured", directories: [vectors], published: [])
    }
  }

  /// get_profile with a profile id finds a published profile the server's directories lack.
  @Test func theMCPServerSearchesThePublishedProfiles() throws {
    let measured = try promoted(to: .measured, id: "synthetic-measured")
    let initialize = #"{"jsonrpc":"2.0","id":0,"method":"initialize","params":{"protocolVersion":"2025-11-25"}}"#
    var s = MCPServer(profileDirectories: [], publishedProfiles: [measured])
    _ = try call(&s, initialize)
    let r = try tool(&s, "get_profile", #"{"profile":"synthetic-measured"}"#)
    #expect(r["result"]?["structuredContent"]?["status"]?.stringValue == "measured", "\(r)")
    var none = MCPServer(profileDirectories: [], publishedProfiles: [])
    _ = try call(&none, initialize)
    #expect(try tool(&none, "get_profile", #"{"profile":"synthetic-measured"}"#)["result"]?["isError"] == .bool(true))
  }

  #if canImport(NotchedMac)
    /// The synthetic profile's built-in display, and an external one.
    let facts: [DisplayFacts] = {
      let geometry = DisplayGeometry(
        panelWidth: 3024, panelHeight: 1964, framebufferWidth: 3024, framebufferHeight: 1964, pointWidth: 1512,
        pointHeight: 982)
      let key = ProfileKey(
        modelIdentifier: "Test1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1552, displayProduct: 41227)
      return [
        DisplayFacts(
          displayID: 1, isMain: true, isBuiltIn: true, name: "Built-in", key: key,
          fingerprint: Fingerprint(reportedNotch: Rect(x: 664, y: 0, width: 184, height: 32), scale: 2),
          geometry: geometry),
        DisplayFacts(
          displayID: 2, isMain: false, isBuiltIn: false, name: "External",
          key: ProfileKey(
            modelIdentifier: "external", panelWidth: 3024, panelHeight: 1964, displayVendor: 1, displayProduct: 2),
          fingerprint: Fingerprint(reportedNotch: nil, scale: 2), geometry: geometry),
      ]
    }()

    /// What `show` with no argument and `doctor` pick for the built-in display: the person's own seed before a
    /// published seed, and a published measured profile before the own seed.
    @Test func theBuiltInDisplaysProfileIsTheOwnSeedBeforeAPublishedSeed() throws {
      var published = try loadProfile(atPath: seedVector)
      published.id = "published-seed"
      published = try published.sealed()
      var own = try loadProfile(atPath: seedVector)
      own.id = "own-seed"
      own = try own.sealed()
      let both = Operations.profiles(in: [], published: [published], ownSeeds: [own])
      #expect(try Operations.builtInProfile(facts, profiles: both).id == "own-seed")
      let measured = try promoted(to: .measured, id: "published-measured")
      let over = Operations.profiles(in: [], published: [measured], ownSeeds: [own])
      #expect(try Operations.builtInProfile(facts, profiles: over).id == "published-measured")
    }

    @Test func theBuiltInDisplaysProfileIsTheMostTrusted() throws {
      let seed = try loadProfile(atPath: seedVector)
      let measured = try promoted(to: .measured, id: "synthetic-measured")
      let corroborated = try promoted(to: .corroborated, id: "synthetic-corroborated")
      #expect(try Operations.builtInProfile(facts, profiles: [seed, measured]).id == "synthetic-measured")
      #expect(
        try Operations.builtInProfile(facts, profiles: [corroborated, seed, measured]).id == "synthetic-corroborated")
      #expect(try Operations.builtInProfile(facts, profiles: [seed]).id == "synthetic-seed")
      // no profile for the built-in display is its own code (exit 4); no built-in display at all is `display` (exit 1)
      do {
        _ = try Operations.builtInProfile(facts, profiles: [])
        Issue.record("expected a failure")
      } catch let e as NotchedError {
        #expect(e.code == .noProfile && e.exitStatus == 4 && e.message.contains("Test1,1"), "\(e)")
      }
      do {
        _ = try Operations.builtInProfile(Array(facts.dropFirst()), profiles: [seed])
        Issue.record("expected a failure")
      } catch let e as NotchedError {
        #expect(e.code == .display && e.exitStatus == 1, "\(e)")
      }
    }

    /// `identify` ends with the no-profile failure for the first display that has a cut-out and no profile.
    @Test func identifyFailsWithNoProfileOnlyForADisplayWithACutout() throws {
      let seed = try loadProfile(atPath: seedVector)
      let missing = try #require(Operations.noProfileFailure(facts, profiles: []))
      #expect(missing.code == .noProfile && missing.exitStatus == 4)
      #expect(missing.message == "no profile published for Test1,1")
      #expect(missing.json["error"] == .string("no-profile") && missing.json["ok"] == .bool(false))
      // a profile for the display with the cut-out, or only a display with none, leaves nothing missing
      #expect(Operations.noProfileFailure(facts, profiles: [seed]) == nil)
      #expect(Operations.noProfileFailure(Array(facts.dropFirst()), profiles: []) == nil)
      #expect(Operations.noProfileFailure([], profiles: []) == nil)
    }

    /// `identify --json` prints the whole listing with the failure's keys merged in, and `list_displays` the listing alone.
    @Test func identifyDocumentMergesTheFailureIntoTheListing() throws {
      let seed = try loadProfile(atPath: seedVector)
      let listing = try #require(try Operations.displays(facts, profiles: []).objectValue)
      let missing = try #require(try Operations.identifyDocument(facts, profiles: []).failure)
      let doc = try #require(try Operations.identifyDocument(facts, profiles: []).document.objectValue)
      #expect(missing.exitStatus == 4)
      #expect(doc["ok"] == .bool(false) && doc["error"] == .string("no-profile"))
      #expect(doc["message"] == .string(missing.message) && doc["displays"] == listing["displays"])
      // with a profile nothing is merged: the document is the listing, and no status
      let ok = try Operations.identifyDocument(facts, profiles: [seed])
      let plain = try Operations.displays(facts, profiles: [seed])
      #expect(ok.failure == nil && ok.document == plain)
      #expect(ok.document.objectValue?["error"] == nil)
    }

    /// `identify` lists each display's profiles most trusted first, and a next step under a display without one.
    @Test func identifyListsTheMostTrustedFirst() throws {
      let seed = try loadProfile(atPath: seedVector)
      let older = try promoted(to: .measured, id: "synthetic-older", date: "2026-01-01")
      let measured = try promoted(to: .measured, id: "synthetic-measured")
      let text = try Operations.identifyText(facts, profiles: [seed, older, measured])
      #expect(
        text == """
          Built-in (1, main): Test1,1, panel 3024×1964, vendor 1552, product 41227, mode 3024×1964, reported rectangle 184.0×32.0 pt at (664.0, 0.0)
            profile synthetic-measured: measured
            profile synthetic-older: measured
            profile synthetic-seed: seed (not authoritative)
          External (2): external, panel 3024×1964, vendor 1, product 2, mode 3024×1964
            no cut-out (systemReported); nothing to profile
          """)
      #expect(
        try Operations.identifyText(facts, profiles: [])
          == "Built-in (1, main): Test1,1, panel 3024×1964, vendor 1552, product 41227, mode 3024×1964, reported rectangle 184.0×32.0 pt at (664.0, 0.0)\n  no published profile for Test1,1; outline falls back to the reported rectangle. Make one: docs/check-a-mac.md\nExternal (2): external, panel 3024×1964, vendor 1, product 2, mode 3024×1964\n  no cut-out (systemReported); nothing to profile"
      )
      #expect(throws: NotchedError.self) { try Operations.identifyText([], profiles: [seed]) }
    }

    /// A built-in display macOS reports no cut-out for, with no profile and no catalogue row, is "cut-out unknown" in the
    /// text and `cutout.unknown` in the JSON; an external display with the same facts is not.
    @Test func aBuiltInDisplayWithNoCutoutStatementIsUnknown() throws {
      let geometry = facts[0].geometry
      func display(builtIn: Bool) -> DisplayFacts {
        DisplayFacts(
          displayID: 3, isMain: false, isBuiltIn: builtIn, name: "Other",
          key: ProfileKey(
            modelIdentifier: "Unlisted1,1", panelWidth: 3024, panelHeight: 1964, displayVendor: 1, displayProduct: 2),
          fingerprint: Fingerprint(reportedNotch: nil, scale: 2), geometry: geometry)
      }
      let text = try Operations.identifyText([display(builtIn: true)], profiles: [])
      #expect(text.hasSuffix("\n  cut-out unknown (macOS reports none; no catalogue statement); nothing to profile"))
      let external = try Operations.identifyText([display(builtIn: false)], profiles: [])
      #expect(external.hasSuffix("\n  no cut-out (systemReported); nothing to profile"))
      for builtIn in [true, false] {
        let json = try Operations.displays([display(builtIn: builtIn)], profiles: [])
        #expect(json["displays"]?[0]?["cutout"]?["unknown"] == .bool(builtIn))
      }
    }

    /// `identify` answers a display that reports no cut-out, for a model the catalogue states a notch for, as `doctor`
    /// does: no cut-out reported, needs a profile, no reported rectangle named. `identify` has no exit status of its own.
    @Test func identifyAsksForAProfileWhereMacOSReportsNoCutoutButTheCatalogueStatesOne() throws {
      let source = ModelCatalogue.Source(
        id: "s1", publisher: "P", title: "T", dated: nil, read: "2026-12-01", supports: "x", url: "https://example.com")
      let catalogue = ModelCatalogue(
        sources: [source],
        models: [
          ModelCatalogue.Model(
            modelIdentifier: "Test1,1", name: "One", identifierSources: ["s1"],
            expectedCutout: .init(kind: .notch, sources: ["s1"]))
        ])
      let display = DisplayFacts(
        displayID: 3, isMain: false, isBuiltIn: true, name: "Other", key: facts[0].key,
        fingerprint: Fingerprint(reportedNotch: nil, scale: 2), geometry: facts[0].geometry)
      let text = try Operations.identifyText([display], profiles: [], catalogue: catalogue)
      #expect(
        text.hasSuffix(
          "\n  no cut-out reported by macOS, but the catalogue states one for Test1,1; needs a profile. Make one: docs/check-a-mac.md"
        ))
      #expect(!text.contains("nothing to profile") && !text.contains("falls back"))
    }

    /// `identify --json` and `list_displays` give the same order, with each profile's status.
    @Test func theDisplayListGivesTheMostTrustedFirst() throws {
      let seed = try loadProfile(atPath: seedVector)
      let measured = try promoted(to: .measured, id: "synthetic-measured")
      let doc = try Operations.displays(facts, profiles: [seed, measured])
      let listed = doc["displays"]?[0]?["profiles"]?.arrayValue ?? []
      #expect(listed.compactMap { $0["id"]?.stringValue } == ["synthetic-measured", "synthetic-seed"])
      #expect(listed.compactMap { $0["authoritative"] } == [.bool(true), .bool(false)])
      #expect(doc["displays"]?[1]?["profiles"] == .array([]))
    }
  #endif
}
