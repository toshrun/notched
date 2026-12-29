// ModelCoverage: which catalogued Mac models have profiles and records. Computed once from a catalogue, profiles, and
// records, then written as JSON or Markdown from the same value, so the two cannot disagree. The catalogue is
// documentary: its expected kind and panel size never reach a profile's kind, and nothing here draws an outline.

/// Which catalogued models have profiles and records: computed once, rendered as JSON or Markdown.
///
/// A profile or record belongs to a catalogue row when its model identifier is the row's and the row has no panel
/// or the panel size is the same. Records are counted by distinct id, OS build, and mode, never by device: a record
/// holds no device identity.
public struct ModelCoverage: Equatable, Sendable {
  /// How many records a group holds, counted by what they say and never by who made them.
  public struct RecordCounts: Equatable, Sendable {
    /// Distinct record ids: two files of one record count once.
    public let records: Int
    /// Distinct `os.build` values.
    public let osBuilds: Int
    /// Distinct `mode` objects, compared in canonical compact JSON.
    public let modes: Int
    /// Distinct ids among the records whose outline was read: a record that holds only the reason carries none.
    public let withOutline: Int

    init(_ group: [ReportedGeometry]) {
      records = Set(group.map(\.id)).count
      osBuilds = Set(group.map(\.os.build)).count
      modes = Set(group.map { (try? $0.json["mode"]?.canonicalCompact()) ?? [] }).count
      withOutline = Set(group.filter { $0.outline?.isRead == true }.map(\.id)).count
    }

    var json: JSONValue {
      .object([
        "records": .integer(records), "osBuilds": .integer(osBuilds), "modes": .integer(modes),
        "withOutline": .integer(withOutline),
      ])
    }
  }

  /// The most trusted profile of a group, and how many profiles the group holds.
  public struct ProfileSummary: Equatable, Sendable {
    public let id: String
    public let digest: String
    public let status: ProfileStatus
    public let scope: ProfileScope
    /// The profile's own cut-out kind (`resolvedCutout`), never the catalogue's expected kind.
    public let kind: CutoutKind
    public let count: Int

    init?(_ group: [Profile]) {
      guard let best = mostTrusted(group) else { return nil }
      id = best.id
      digest = best.digest
      status = best.status
      scope = best.scope
      kind = best.resolvedCutout.kind
      count = group.count
    }

    var json: JSONValue {
      .object([
        "id": .string(id), "digest": .string(digest), "status": .string(status.rawValue),
        "authoritative": .bool(status.isAuthoritative), "scope": .string(scope.rawValue),
        "kind": .string(kind.rawValue), "count": .integer(count),
      ])
    }
  }

  /// One catalogue model with the records and profiles that belong to it.
  public struct Row: Equatable, Sendable {
    public let model: ModelCatalogue.Model
    public let records: RecordCounts
    public let profile: ProfileSummary?

    /// Nobody has recorded this model's cut-out: the catalogue states no expected kind and no profile gives one. Apart
    /// from having no profile, which says nothing about whether the model has a cut-out.
    public var cutoutUnknown: Bool { model.expectedCutout == nil && profile == nil }
  }

  /// The figures over the catalogue's rows: how much of it is covered. Counted from `rows`, so they cannot disagree
  /// with the table.
  public struct Summary: Equatable, Sendable {
    /// Catalogue models.
    public let models: Int
    /// Models with a profile of any status.
    public let withProfile: Int
    /// Models whose best profile is authoritative (`measured` or above).
    public let authoritative: Int
    /// Models with at least one record.
    public let withRecords: Int
    /// Models whose catalogue row states an expected cut-out kind.
    public let expectedCutoutStated: Int

    init(_ rows: [Row]) {
      models = rows.count
      withProfile = rows.filter { $0.profile != nil }.count
      authoritative = rows.filter { $0.profile?.status.isAuthoritative == true }.count
      withRecords = rows.filter { $0.records.records > 0 }.count
      expectedCutoutStated = rows.filter { $0.model.expectedCutout != nil }.count
    }

    var json: JSONValue {
      .object([
        "models": .integer(models), "withProfile": .integer(withProfile), "authoritative": .integer(authoritative),
        "withRecords": .integer(withRecords), "expectedCutoutStated": .integer(expectedCutoutStated),
      ])
    }
  }

  /// Why a group of profiles and records matches no catalogue row.
  public enum Reason: String, Equatable, Sendable {
    case notInTheCatalogue = "not in the catalogue"
    case panelDiffers = "panel differs from the catalogue"
  }

  /// Profiles and records of one model identifier and panel size that match no catalogue row.
  public struct Uncatalogued: Equatable, Sendable {
    public let modelIdentifier: String
    public let panelWidth: Int
    public let panelHeight: Int
    public let reason: Reason
    public let records: RecordCounts
    public let profile: ProfileSummary?
  }

  /// The words the output carries about what its columns are.
  public static let note =
    "expected kind and catalogue panel are documentary; records count OS builds and modes, never devices"

  public let catalogue: ModelCatalogue
  /// `sha256:` and the hex SHA-256 of the catalogue's file bytes.
  public let catalogueDigest: String
  /// Profiles read, and records read.
  public let profileCount: Int
  public let recordCount: Int
  /// One row per catalogue model, in catalogue order.
  public let rows: [Row]
  /// Sorted by model identifier, then panel width, then panel height.
  public let uncatalogued: [Uncatalogued]

  /// The figures over `rows`.
  public var summary: Summary { Summary(rows) }

  public init(
    catalogue: ModelCatalogue, catalogueDigest: String, profiles: [Profile], records: [ReportedGeometry]
  ) {
    self.catalogue = catalogue
    self.catalogueDigest = catalogueDigest
    profileCount = profiles.count
    recordCount = records.count

    func row(_ id: String, _ width: Int, _ height: Int) -> Int? {
      catalogue.models.firstIndex {
        $0.modelIdentifier == id && ($0.panel.map { $0.width == width && $0.height == height } ?? true)
      }
    }
    struct Panel: Hashable {
      let id: String
      let width: Int
      let height: Int
    }
    var rowProfiles = [Int: [Profile]]()
    var rowRecords = [Int: [ReportedGeometry]]()
    var otherProfiles = [Panel: [Profile]]()
    var otherRecords = [Panel: [ReportedGeometry]]()
    for p in profiles {
      let k = p.key
      if let i = row(k.modelIdentifier, k.panelWidth, k.panelHeight) {
        rowProfiles[i, default: []].append(p)
      } else {
        otherProfiles[Panel(id: k.modelIdentifier, width: k.panelWidth, height: k.panelHeight), default: []].append(p)
      }
    }
    for r in records {
      let k = r.key
      if let i = row(k.modelIdentifier, k.panelWidth, k.panelHeight) {
        rowRecords[i, default: []].append(r)
      } else {
        otherRecords[Panel(id: k.modelIdentifier, width: k.panelWidth, height: k.panelHeight), default: []].append(r)
      }
    }
    rows = catalogue.models.enumerated().map { i, model in
      Row(
        model: model, records: RecordCounts(rowRecords[i] ?? []), profile: ProfileSummary(rowProfiles[i] ?? []))
    }
    let panels = Set(otherProfiles.keys).union(otherRecords.keys).sorted {
      ($0.id, $0.width, $0.height) < ($1.id, $1.width, $1.height)
    }
    uncatalogued = panels.map { k in
      Uncatalogued(
        modelIdentifier: k.id, panelWidth: k.width, panelHeight: k.height,
        reason: catalogue.model(k.id) == nil ? .notInTheCatalogue : .panelDiffers,
        records: RecordCounts(otherRecords[k] ?? []), profile: ProfileSummary(otherProfiles[k] ?? []))
    }
  }

  // MARK: JSON

  /// `{"ok": true, ...}`: the catalogue's digest and sources, the inputs read, a row for every catalogue model, and what
  /// matches none. `null` stands for an absent value only here, never in the catalogue file.
  public var json: JSONValue {
    func ids(_ x: [String]) -> JSONValue { .array(x.map(JSONValue.string)) }
    func model(_ r: Row) -> JSONValue {
      let m = r.model
      return .object([
        "modelIdentifier": .string(m.modelIdentifier), "name": .string(m.name),
        "identifierSources": ids(m.identifierSources),
        "panel": m.panel.map {
          .object(["width": .integer($0.width), "height": .integer($0.height), "sources": ids($0.sources)])
        } ?? .null,
        "expectedCutout": m.expectedCutout.map {
          .object(["kind": .string($0.kind.rawValue), "sources": ids($0.sources)])
        }
          ?? .null,
        "cutoutUnknown": .bool(r.cutoutUnknown),
        "records": r.records.json, "profile": r.profile?.json ?? .null,
      ])
    }
    func other(_ u: Uncatalogued) -> JSONValue {
      .object([
        "modelIdentifier": .string(u.modelIdentifier), "panelWidth": .integer(u.panelWidth),
        "panelHeight": .integer(u.panelHeight), "reason": .string(u.reason.rawValue), "records": u.records.json,
        "profile": u.profile?.json ?? .null,
      ])
    }
    return .object([
      "ok": .bool(true),
      "catalogue": .object([
        "digest": .string(catalogueDigest), "models": .integer(catalogue.models.count),
        "sources": .array(catalogue.sources.map(\.json)),
      ]),
      "inputs": .object(["profiles": .integer(profileCount), "records": .integer(recordCount)]),
      "summary": summary.json,
      "models": .array(rows.map(model)), "uncatalogued": .array(uncatalogued.map(other)),
      "note": .string(Self.note),
    ])
  }
}
