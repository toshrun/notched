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

  /// The modifiers of every item's key: no system shortcut uses ⌃⌥⌘ with these letters.
  static let modifiers: NSEvent.ModifierFlags = [.control, .option, .command]

  /// The menu's items in order: title, key (with ⌃⌥⌘; ⌥⌘D is macOS's Dock shortcut), and the action.
  static let items: [(title: String, key: String, action: Selector)] = [
    ("Open Displays Settings", "d", #selector(openDisplaySettingsItem)),
    ("Show Saved File in Finder", "f", #selector(showInFinderItem)),
    ("Open in Notched Measure", "m", #selector(openMeasureItem)),
    ("Close Card", "w", #selector(dismissItem)),
  ]

  /// The Card menu, for the app's menu bar.
  public func menuItem() -> NSMenuItem {
    let item = NSMenuItem(title: "Card", action: nil, keyEquivalent: "")
    let menu = NSMenu(title: "Card")
    for entry in Self.items {
      let row = NSMenuItem(title: entry.title, action: entry.action, keyEquivalent: entry.key)
      row.keyEquivalentModifierMask = Self.modifiers
      row.target = self
      menu.addItem(row)
    }
    item.submenu = menu
    return item
  }

  /// Hands the commands of a card that was just shown, and takes them back when `clear` runs.
  @discardableResult
  func set(
    openDisplaySettings: (() -> Void)? = nil, showInFinder: (() -> Void)? = nil, openMeasure: (() -> Void)? = nil,
    dismiss: (() -> Void)?
  ) -> Int {
    generation += 1
    self.openDisplaySettings = openDisplaySettings
    self.showInFinder = showInFinder
    self.openMeasure = openMeasure
    self.dismiss = dismiss
    return generation
  }

  /// Takes the commands back, but only those `token` (from `set`) handed out: a card that closes after another card's
  /// commands replaced its own leaves the newer ones.
  func clear(token: Int) {
    if token == generation { set(dismiss: nil) }
  }

  /// Takes every command back.
  func clear() { set(dismiss: nil) }

  private var generation = 0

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
