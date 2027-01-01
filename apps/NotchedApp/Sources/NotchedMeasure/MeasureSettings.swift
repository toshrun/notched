// The settings the app of Notched Measure kept in its own preferences domain, carried into the Notched app's.
import Foundation

enum MeasureSettings {
  /// The preferences domain of the old Notched Measure app.
  static let oldDomain = "com.iamramtin.notched.measure"
  /// The settings the step keeps: the observer's handle and glass, the mask file path, and whether Details are open.
  static let keys = ["handle", "glass", "maskFilePath", "reportDetailsOpen"]

  /// Copies each setting `defaults` lacks from the preferences domain `old`, once: a value already in `defaults`, such
  /// as a handle the fit asked for, is never replaced.
  static func carryOver(from old: String, into defaults: UserDefaults) {
    guard let saved = UserDefaults.standard.persistentDomain(forName: old) else { return }
    for key in keys where defaults.object(forKey: key) == nil {
      if let value = saved[key] { defaults.set(value, forKey: key) }
    }
  }

  /// The setting `key` as the step reads it once its settings are carried over: `defaults`' own, else the old
  /// domain's; nil when neither has one. Writes nothing.
  static func value(_ key: String, in defaults: UserDefaults, old: String = oldDomain) -> Any? {
    defaults.object(forKey: key) ?? UserDefaults.standard.persistentDomain(forName: old)?[key]
  }
}
