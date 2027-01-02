// The contributor's handle, made once from the Mac's model identifier and remembered, as Measure keeps it.
import Foundation
import NotchFitCore

/// Where the contributor's handle is kept between launches: the `handle` setting, which Measure reads too.
struct HandleStore {
  static let key = "handle"
  let defaults: UserDefaults

  init(defaults: UserDefaults = .standard) { self.defaults = defaults }

  /// The remembered handle when it is valid (`isValidHandle`); nil otherwise.
  var stored: String? {
    defaults.string(forKey: Self.key).flatMap { isValidHandle($0) ? $0 : nil }
  }

  func remember(_ handle: String) { defaults.set(handle, forKey: Self.key) }

  /// The remembered handle, or one made from `modelIdentifier` (`madeHandle`) and remembered. Asks nothing.
  func resolve(modelIdentifier: String?) -> String {
    if let stored { return stored }
    var generator = SystemRandomNumberGenerator()
    let made = madeHandle(modelIdentifier: modelIdentifier, using: &generator)
    remember(made)
    return made
  }
}

/// The handle a save records: `override` remembered first when it is a valid handle, then the remembered handle, or
/// one made from `modelIdentifier`, the fit display's, and remembered.
@MainActor
public func contributorHandle(
  remembering override: String?, modelIdentifier: String?, defaults: UserDefaults = .standard
) -> String {
  let store = HandleStore(defaults: defaults)
  if let override, isValidHandle(override) { store.remember(override) }
  return store.resolve(modelIdentifier: modelIdentifier)
}
