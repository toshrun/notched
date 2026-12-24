// Notched: the one Mac app. It opens on a home screen that names this Mac, its profile and its trust, and runs the
// NotchFit module's hand fit of the notch from there, alone or at its screen corners; every step comes back home.
//
//   Notched [--handle NAME] [--seeds DIR]
import AppKit

let app = NSApplication.shared
app.setActivationPolicy(.regular)
app.mainMenu = makeAppMenu()
let delegate = AppDelegate(options: LaunchOptions(arguments: Array(CommandLine.arguments.dropFirst())))
app.delegate = delegate
app.run()
