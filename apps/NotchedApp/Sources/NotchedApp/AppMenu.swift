// The app's menu: ⌘Q quits Notched from home and from any step; File and Edit serve the Measure window. Nothing is saved on the way out: a seed or hole file is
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
  // ⌘W closes the Measure window, which leaves the step; ⌘X ⌘C ⌘V ⌘A and ⌘Z work in its handle and path fields
  let fileItem = NSMenuItem()
  main.addItem(fileItem)
  let file = NSMenu(title: "File")
  file.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
  fileItem.submenu = file
  let editItem = NSMenuItem()
  main.addItem(editItem)
  let edit = NSMenu(title: "Edit")
  edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
  edit.addItem(.separator())
  edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
  edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
  edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
  edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
  editItem.submenu = edit
  main.addItem(CardCommands.shared.menuItem())
  return main
}
