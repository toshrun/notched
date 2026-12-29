// What `notched report --contribute` and `notched contribute` prepare: the pre-filled form addresses, and the notice of
// what a record holds.
import Foundation
import NotchedCore

#if canImport(NotchedMac)
  import NotchedMac
#endif

/// The repository's address for a new issue from one of its forms.
private let newIssue = "https://github.com/toshrun/notched/issues/new?template="

/// `value` percent-encoded for a query string: everything but the unreserved characters.
private func formValue(_ value: String) -> String {
  let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
  return value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
}

/// The address of the issue form `template` with `fields` filled in, in the order given.
private func formAddress(template: String, _ fields: [(id: String, value: String)]) -> String {
  newIssue + template + fields.map { "&\($0.id)=\(formValue($0.value))" }.joined()
}

/// A profile ready to contribute: the profile, validated, and the address of its pre-filled form.
public struct ProfileContribution: Sendable {
  public let profile: Profile
  /// The "Submit a profile" form with the digest and the validation filled in, and the display when this Mac is the
  /// profile's.
  public let form: String
  /// Why the form has no Display field, left for the person to fill in; nil when it is filled in.
  public let displayLeftOut: DisplayLeftOut?
}

/// Why a profile's form has no Display field.
public enum DisplayLeftOut: Sendable, Equatable {
  /// This Mac's displays were read, and none has the profile's key.
  case notThisMac
  /// No display could be read here: outside macOS, or with no active display.
  case noDisplayRead
}

/// The displays of the Mac a contribution is prepared on: each active display's key, and what `notched identify`
/// prints for it.
public struct ContributingMac: Sendable {
  /// One active display: its key, and its lines of `notched identify`.
  public struct Display: Sendable, Equatable {
    public let key: ProfileKey
    public let identify: String

    public init(key: ProfileKey, identify: String) {
      self.key = key
      self.identify = identify
    }
  }

  public let displays: [Display]

  public init(displays: [Display]) {
    self.displays = displays
  }
}

/// The "Submit a reported record" form for one record: its address, and whether the record was left out of it.
public struct RecordForm: Sendable, Equatable {
  /// The form's address, with the version and, unless `recordLeftOut`, the record filled in.
  public let address: String
  /// The record would have made the address longer than the limit, so the person pastes the file into the form.
  public let recordLeftOut: Bool
}

extension Operations {
  /// The longest form address that carries the record, in characters: under the 8,192 that servers commonly refuse,
  /// and far above a record with an outline (about 3,300).
  public static let formAddressLimit = 8000

  /// The page that opens a record contribution with the record and the version already filled in: the repository's
  /// "Submit a reported record" issue form. When the record would make the address longer than `limit` characters, the
  /// address carries the version alone and `recordLeftOut` is true. Opening it posts nothing; the person reviews and
  /// submits it.
  public static func contributionURL(record: ReportedGeometry, version: String, limit: Int = formAddressLimit) throws
    -> RecordForm
  {
    let text = String(decoding: try record.fileBytes(), as: UTF8.self)
    let full = formAddress(template: "submit-record.yml", [("record", text), ("version", version)])
    guard full.count > limit else { return RecordForm(address: full, recordLeftOut: false) }
    return RecordForm(address: formAddress(template: "submit-record.yml", [("version", version)]), recordLeftOut: true)
  }

  /// The line that says the record was left out of the form's address, and to paste the file at `file` instead.
  public static func recordLeftOutNote(file: String, limit: Int = formAddressLimit) -> String {
    "record: left out of the address, which would be over \(limit) characters; paste the contents of \(file) into the form's Record field"
  }

  /// `report --contribute`'s lines for standard error: the file written, what the record holds, the form's address,
  /// and, when the record is left out of the address, the line that says to paste the file at `file`.
  public static func contributionLines(record: ReportedGeometry, file: String, form: RecordForm) -> [String] {
    var lines = ["wrote \(file)", contributionNotice(record: record), "contribution form: \(form.address)"]
    if form.recordLeftOut { lines.append(recordLeftOutNote(file: file)) }
    return lines
  }

  /// `report --contribute --json`: the record's envelope with the file it was written to, the form's address, and
  /// whether the address carries the record (`recordInForm`).
  public static func reportContributionJSON(record: ReportedGeometry, file: String, form: RecordForm) -> JSONValue {
    var o = reportedGeometryJSON(record).objectValue ?? [:]
    o["file"] = .string(file)
    o["form"] = .string(form.address)
    o["recordInForm"] = .bool(!form.recordLeftOut)
    return .object(o)
  }

  /// The form's Display field for `profile` from `mac`: the `identify` lines of its displays with the profile's key
  /// alone, else nil. The form is public, and another display's name can be one the person chose (an AirPlay or
  /// Sidecar display), while it says nothing about the profile's.
  public static func formDisplay(for profile: Profile, on mac: ContributingMac) -> String? {
    let own = mac.displays.filter { !matchingProfiles(for: $0.key, in: [profile]).isEmpty }
    return own.isEmpty ? nil : own.map(\.identify).joined(separator: "\n")
  }

  #if canImport(NotchedMac)
    /// The Mac whose active displays are `displays`: each display's key, and what `notched identify` prints for it
    /// against `profiles`; nil when there is no display.
    public static func contributingMac(_ displays: [DisplayFacts], profiles: [Profile]) -> ContributingMac? {
      let read = displays.compactMap { d in
        (try? identifyText([d], profiles: profiles)).map { ContributingMac.Display(key: d.key, identify: $0) }
      }
      return read.isEmpty ? nil : ContributingMac(displays: read)
    }
  #endif

  /// The line that says the Display field was left out of `profile`'s form, why, and how to fill it in.
  public static func displayLeftOutNote(_ profile: Profile, _ reason: DisplayLeftOut) -> String {
    let k = profile.key
    let mac = "\(k.modelIdentifier), panel \(k.panelWidth)×\(k.panelHeight)"
    switch reason {
    case .notThisMac:
      return
        "display: left out, as this Mac is not the profile's (\(mac)); fill in the form's Display field with `notched identify` run on that Mac"
    case .noDisplayRead:
      return
        "display: left out, as no display could be read here; fill in the form's Display field with `notched identify` run on the profile's Mac (\(mac))"
    }
  }

  /// `FILE: valid, status STATUS`: the line `validate` prints for a valid profile, which `contribute` prints too and
  /// its form's validation field holds.
  public static func validationLine(_ p: Profile, file: String) -> String {
    "\(file): valid, status \(p.status.rawValue)"
  }

  /// The "Submit a profile" form for the profile in `bytes`, with its digest, the validation line `notched validate`
  /// prints for it, and the display filled in: the `identify` lines of `mac`'s displays that are the profile's
  /// (``formDisplay(for:on:)``), else nothing. The profile itself is not in the address, which would pass GitHub's
  /// limit: the person attaches the file. `fileName` names it in the validation line and the error; only the last
  /// path component of whatever is given is used, since the form is public and a folder can name the person. `mac` is
  /// nil, or holds no display, when no display was read.
  /// - Throws: `profile`, naming every problem, when `bytes` is not a valid profile.
  public static func profileContribution(bytes: [UInt8], fileName: String, mac: ContributingMac?) throws
    -> ProfileContribution
  {
    let fileName = URL(fileURLWithPath: fileName).lastPathComponent
    let report = try validateProfile(bytes: bytes)
    guard report.ok, let p = report.profile else {
      throw NotchedError(
        .profile, "\(fileName) is not a valid profile: " + report.problems.joined(separator: "; "),
        brief: (["\(fileName) is not a valid profile:"] + report.problems.map { "  \($0)" }).joined(separator: "\n"))
    }
    var fields: [(id: String, value: String)] = [
      ("digest", p.digest), ("validate", validationLine(p, file: fileName)),
    ]
    let read = mac.flatMap { $0.displays.isEmpty ? nil : $0 }
    let display = read.flatMap { formDisplay(for: p, on: $0) }
    if let display { fields.append(("identify", display)) }
    let leftOut: DisplayLeftOut? = display != nil ? nil : read == nil ? .noDisplayRead : .notThisMac
    return ProfileContribution(
      profile: p, form: formAddress(template: "submit-profile.yml", fields), displayLeftOut: leftOut)
  }

  /// What a contributed record holds, in one paragraph, so the person knows before it is sent.
  public static func contributionNotice(record: ReportedGeometry) -> String {
    let k = record.key
    return
      "The record holds the model (\(k.modelIdentifier)), the panel (\(k.panelWidth)×\(k.panelHeight)), the display's vendor and product ids, the macOS version and build (\(record.os.version), \(record.os.build)), the current display mode, the cut-out rectangle macOS reports, and, when macOS gives it, the outline's fitted corners and notch pieces and its scale: numbers only. It holds no serial number, host name, user name, path, or date. This tool posts nothing: the page it opens is a form to review and submit."
  }
}
