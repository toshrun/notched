// What `notched report --contribute` and `notched contribute` prepare: the pre-filled form addresses, and the notice of
// what a record holds.
import Foundation
import NotchedCore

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
  /// The "Submit a profile" form with the digest, the validation, and the display filled in.
  public let form: String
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

  /// The "Submit a profile" form for the profile in `bytes`, with its digest, the validation line `notched validate`
  /// prints for it, and `identify` (the output of `notched identify`, when there is one) filled in. The profile itself
  /// is not in the address, which would pass GitHub's limit: the person attaches the file. `fileName` names it in the
  /// validation line; give the file's name alone, since the form is public and a folder can name the person.
  /// - Throws: `profile`, naming every problem, when `bytes` is not a valid profile.
  public static func profileContribution(bytes: [UInt8], fileName: String, identify: String?) throws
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
    if let identify { fields.append(("identify", identify)) }
    return ProfileContribution(profile: p, form: formAddress(template: "submit-profile.yml", fields))
  }

  /// What a contributed record holds, in one paragraph, so the person knows before it is sent.
  public static func contributionNotice(record: ReportedGeometry) -> String {
    let k = record.key
    return
      "The record holds the model (\(k.modelIdentifier)), the panel (\(k.panelWidth)×\(k.panelHeight)), the display's vendor and product ids, the macOS version and build (\(record.os.version), \(record.os.build)), the current display mode, and the cut-out rectangle macOS reports. It holds no serial number, host name, user name, path, or date. This tool posts nothing: the page it opens is a form to review and submit."
  }
}
