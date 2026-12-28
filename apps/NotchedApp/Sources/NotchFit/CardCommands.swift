// A keyboard path to the buttons of a card that is not the fit: the toast after a save never takes the keyboard, so its
// buttons, and an edge card's Open Displays Settings, are also items of the app's Card menu while the card is up.
import AppKit

@MainActor
public final class CardCommands: NSObject, NSMenuItemValidation {
  public static let shared = CardCommands()

  /// What each item does while its card is up; nil while it is not, and the item is dimmed.
  var openDisplaySettings: (() -> Void)?
  var showInFinder: (() -> Void)?
  var openMeasure: (() -> Void)?
  var dismiss: (() -> Void)?

  /// The menu's items in order: title, key (with ⌥⌘), and the action's name.
  static let items: [(title: String, key: String, action: Selector)] = [
    ("Open Displays Settings", "d", #selector(openDisplaySettingsItem)),
    ("Show Saved Seed in Finder", "f", #selector(showInFinderItem)),
    ("Open in Notched Measure", "m", #selector(openMeasureItem)),
    ("Close Card", "w", #selector(dismissItem)),
  ]

  /// The Card menu, for the app's menu bar.
  public func menuItem() -> NSMenuItem {
    let item = NSMenuItem(title: "Card", action: nil, keyEquivalent: "")
    let menu = NSMenu(title: "Card")
    for entry in Self.items {
      let row = NSMenuItem(title: entry.title, action: entry.action, keyEquivalent: entry.key)
      row.keyEquivalentModifierMask = [.command, .option]
      row.target = self
      menu.addItem(row)
    }
    item.submenu = menu
    return item
  }

  /// Hands the commands of a card that was just shown, and takes them back when `clear` runs.
  func set(
    openDisplaySettings: (() -> Void)? = nil, showInFinder: (() -> Void)? = nil, openMeasure: (() -> Void)? = nil,
    dismiss: (() -> Void)?
  ) {
    self.openDisplaySettings = openDisplaySettings
    self.showInFinder = showInFinder
    self.openMeasure = openMeasure
    self.dismiss = dismiss
  }

  func clear() { set(dismiss: nil) }

  public func validateMenuItem(_ item: NSMenuItem) -> Bool {
    switch item.action {
    case #selector(openDisplaySettingsItem): openDisplaySettings != nil
    case #selector(showInFinderItem): showInFinder != nil
    case #selector(openMeasureItem): openMeasure != nil
    case #selector(dismissItem): dismiss != nil
    default: false
    }
  }

  @objc func openDisplaySettingsItem() { openDisplaySettings?() }
  @objc func showInFinderItem() { showInFinder?() }
  @objc func openMeasureItem() { openMeasure?() }
  @objc func dismissItem() { dismiss?() }
}
