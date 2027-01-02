// What caps the status an observer reduction gives. The evidence decides the status it supports (`eligibleStatus`);
// each cap names a reason the profile is held lower, so a reader sees why and not only that.
import Foundation

/// Why observer evidence is held below the status it supports.
public enum StatusCapReason: String, Sendable, CaseIterable {
  /// The answers came from a simulated observer.
  case simulatedObserver = "simulated-observer"
}

/// A reason the status is held at or below `status`, with a sentence saying why.
public struct StatusCap: Equatable, Sendable {
  public let reason: StatusCapReason
  public let status: ProfileStatus
  public let detail: String

  public init(reason: StatusCapReason, status: ProfileStatus, detail: String) {
    self.reason = reason
    self.status = status
    self.detail = detail
  }

  public var json: JSONValue {
    .object(["reason": .string(reason.rawValue), "status": .string(status.rawValue), "detail": .string(detail)])
  }
}

/// The caps observer evidence places on a status; pure. A simulated log caps at `seed`. The panel's stripe order is
/// assumed, not checked, and caps nothing: the stated error allows for the other order
/// (`SubpixelLayout.stripeOrderAllowance`).
func observerStatusCaps(_ logs: [TrialLog]) -> [StatusCap] {
  guard logs.contains(where: { $0.header.simulated }) else { return [] }
  return [StatusCap(reason: .simulatedObserver, status: .seed, detail: "the answers came from a simulated observer")]
}
