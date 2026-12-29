// The app's menu: ⌘Q quits Notched from home and from any step. Nothing is saved on the way out: a seed or hole file is
// written only by Return in Review.
import AppKit
import NotchFit

@MainActor
func makeAppMenu() -> NSMenu {
  let main = NSMenu()
  let appItem = NSMenuItem()
  main.addItem(appItem)
  let menu = NSMenu()
  menu.addItem(withTitle: "Quit Notched", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
  appItem.submenu = menu
  main.addItem(CardCommands.shared.menuItem())
  return main
}
