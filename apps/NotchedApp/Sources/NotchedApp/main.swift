// Notched: the one Mac app. It runs the NotchFit module's hand fit of this Mac's notch, set pixel by pixel in a window
// over it and saved as a seed for Notched Measure.
//
//   Notched [--handle NAME] [--seeds DIR]
import AppKit
import NotchFit

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

app.mainMenu = makeMainMenu()
let controller = AppController(arguments: Array(CommandLine.arguments.dropFirst()))
controller.start()
app.run()
