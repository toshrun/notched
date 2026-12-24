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
  /// True when this Mac's displays were read and none is the profile's, so the form's Display field is left for the
  /// person to fill in.
  public let displayLeftOut: Bool
}

/// The displays of the Mac a contribution is prepared on: each active display's key, and what `notched identify`
/// prints for them.
public struct ContributingMac: Sendable {
  public let displayKeys: [ProfileKey]
  public let identify: String

  public init(displayKeys: [ProfileKey], identify: String) {
    self.displayKeys = displayKeys
    self.identify = identify
  }
}

extension Operations {
  /// The page that opens a record contribution with the record and the version already filled in: the repository's
  /// "Submit a reported record" issue form. Opening it posts nothing; the person reviews and submits it.
  public static func contributionURL(record: ReportedGeometry, version: String) throws -> String {
    let text = String(decoding: try record.fileBytes(), as: UTF8.self)
    return formAddress(template: "submit-record.yml", [("record", text), ("version", version)])
  }

  /// `report --contribute --json`: the record's envelope with the file it was written to and the form's address.
  public static func reportContributionJSON(record: ReportedGeometry, file: String, form: String) -> JSONValue {
    var o = reportedGeometryJSON(record).objectValue ?? [:]
    o["file"] = .string(file)
    o["form"] = .string(form)
    return .object(o)
  }

  /// The form's Display field for `profile` from `mac`: its `identify` text when one of its displays has the profile's
  /// key, else nil, since another Mac's displays say nothing about the profile's.
  public static func formDisplay(for profile: Profile, on mac: ContributingMac) -> String? {
    mac.displayKeys.contains { !matchingProfiles(for: $0, in: [profile]).isEmpty } ? mac.identify : nil
  }

  #if canImport(NotchedMac)
    /// The Mac whose active displays are `displays`: each display's key, and what `notched identify` prints for them
    /// against `profiles`; nil when there is no display.
    public static func contributingMac(_ displays: [DisplayFacts], profiles: [Profile]) -> ContributingMac? {
      guard let text = try? identifyText(displays, profiles: profiles) else { return nil }
      return ContributingMac(displayKeys: displays.map(\.key), identify: text)
    }
  #endif

  /// The line that says the Display field was left out because this Mac is not `profile`'s.
  public static func displayLeftOutNote(_ profile: Profile) -> String {
    let k = profile.key
    return
      "display: left out, as this Mac is not the profile's (\(k.modelIdentifier), panel \(k.panelWidth)×\(k.panelHeight)); fill in the form's Display field with `notched identify` run on that Mac"
  }

  /// The "Submit a profile" form for the profile in `bytes`, with its digest, the validation line `notched validate`
  /// prints for it, and the display filled in: `mac`'s `identify` text when one of its displays is the profile's
  /// (``formDisplay(for:on:)``), else nothing. The profile itself is not in the address, which would pass GitHub's
  /// limit: the person attaches the file. `fileName` names it in the validation line; give the file's name alone,
  /// since the form is public and a folder can name the person. `mac` is nil when no display was read.
  /// - Throws: `profile`, naming every problem, when `bytes` is not a valid profile.
  public static func profileContribution(bytes: [UInt8], fileName: String, mac: ContributingMac?) throws
    -> ProfileContribution
  {
    let report = try validateProfile(bytes: bytes)
    guard report.ok, let p = report.profile else {
      throw NotchedError(
        .profile, "\(fileName) is not a valid profile: " + report.problems.joined(separator: "; "),
        brief: (["\(fileName) is not a valid profile:"] + report.problems.map { "  \($0)" }).joined(separator: "\n"))
    }
    var fields: [(id: String, value: String)] = [
      ("digest", p.digest), ("validate", "\(fileName): valid, status \(p.status.rawValue)"),
    ]
    let display = mac.flatMap { formDisplay(for: p, on: $0) }
    if let display { fields.append(("identify", display)) }
    return ProfileContribution(
      profile: p, form: formAddress(template: "submit-profile.yml", fields),
      displayLeftOut: mac != nil && display == nil)
  }

  /// What a contributed record holds, in one paragraph, so the person knows before it is sent.
  public static func contributionNotice(record: ReportedGeometry) -> String {
    let k = record.key
    return
      "The record holds the model (\(k.modelIdentifier)), the panel (\(k.panelWidth)×\(k.panelHeight)), the display's vendor and product ids, the macOS version and build (\(record.os.version), \(record.os.build)), the current display mode, and the cut-out rectangle macOS reports. It holds no serial number, host name, user name, path, or date. This tool posts nothing: the page it opens is a form to review and submit."
  }
}
