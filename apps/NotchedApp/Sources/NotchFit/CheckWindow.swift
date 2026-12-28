// The edge check's window: the whole built-in display, black, with the line as a picture of one image pixel per panel
// pixel, and the card over it. It takes the keys itself and turns them into the check's keys.
import AppKit
import Combine
import NotchFitCore
import NotchedCore
import NotchedMac
import Rigging
import SwiftUI

/// A borderless window AppKit leaves where it is put, over the menu bar included, that takes the keys.
final class CheckOverlayWindow: NSWindow {
  weak var controller: CheckWindowController?
  override var canBecomeKey: Bool { true }
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

  override func sendEvent(_ event: NSEvent) {
    switch event.type {
    case .keyDown, .keyUp, .flagsChanged:
      MainActor.assumeIsolated {
        if controller?.handle(event) == true { return }
        super.sendEvent(event)
      }
    default:
      super.sendEvent(event)
    }
  }
}

@MainActor
final class CheckWindowController {
  let model: CheckModel
  let window: CheckOverlayWindow
  /// The display the check was started on.
  let display: DisplayFacts
  /// The layer that shows the edge line: one image pixel on one panel pixel, no interpolation.
  let picture = CALayer()
  private var cancellable: AnyCancellable?
  private var drawn: VisualCheckSegment??
  /// Called when Return saves in the summary, and when the check closes.
  var onSave: (CheckMarking) -> Void = { _ in }
  var onClose: () -> Void = {}

  /// The display's frame in AppKit global points: the whole panel.
  static func frame(of geometry: DisplayGeometry) -> CGRect {
    let r = geometry.panelToGlobal.apply(
      Rect<PanelPixels>(x: 0, y: 0, width: Double(geometry.panelWidth), height: Double(geometry.panelHeight)))
    return CGRect(x: r.x, y: r.y, width: r.width, height: r.height)
  }

  /// Whether `show()` hid the cursor, so `close()` unhides it only then and the counts stay balanced.
  private(set) var cursorHidden = false

  init(display: DisplayFacts, model: CheckModel) {
    self.model = model
    self.display = display
    let frame = Self.frame(of: display.geometry)
    window = CheckOverlayWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
    window.controller = self
    window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
    window.isOpaque = true
    window.backgroundColor = NSColor(Palette.stage)
    window.hasShadow = false
    window.isReleasedWhenClosed = false
    window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]

    let root = NSView(frame: CGRect(origin: .zero, size: frame.size))
    root.wantsLayer = true
    root.layer?.backgroundColor = RiggingCG.cg(Palette.stage)
    // one image pixel on one panel pixel: the framebuffer is the panel at the default size, and no pixel is resampled
    picture.magnificationFilter = .nearest
    picture.minificationFilter = .nearest
    picture.frame = root.bounds
    picture.contentsScale = display.geometry.scale
    root.layer?.addSublayer(picture)
    let hosting = NSHostingView(rootView: CheckRootView(model: model))
    hosting.frame = root.bounds
    hosting.autoresizingMask = [.width, .height]
    root.addSubview(hosting)
    window.contentView = root
    window.setFrame(frame, display: true)
    model.perform = { [weak self] key in self?.apply(key) }
    cancellable = model.objectWillChange.sink { [weak self] in
      DispatchQueue.main.async { self?.redraw() }
    }
  }

  func show() {
    redraw()
    NSApp.activate(ignoringOtherApps: true)
    NSCursor.hide()
    cursorHidden = true
    window.makeKeyAndOrderFront(nil)
    window.makeFirstResponder(window.contentView)
  }

  func close() {
    if cursorHidden { NSCursor.unhide() }
    cursorHidden = false
    window.orderOut(nil)
  }

  /// Redraws the picture when the highlighted segment changes.
  func redraw() {
    let highlight = model.marking.current
    if let drawn, drawn == highlight { return }
    drawn = .some(highlight)
    let rgba = edgeCheckPicture(model.image, highlight: highlight)
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    picture.contents = makeImage(rgba: rgba, width: model.image.width, height: model.image.height)
    CATransaction.commit()
  }

  /// Whether the event was taken.
  func handle(_ event: NSEvent) -> Bool {
    switch event.type {
    case .keyDown:
      guard !event.modifierFlags.contains(.command) else { return false }
      apply(Self.key(for: event))
      return true
    case .keyUp, .flagsChanged:
      return true
    default:
      return false
    }
  }

  static func key(for event: NSEvent) -> CheckKey {
    switch event.keyCode {
    case 36, 76: return .confirm
    case 51, 117: return .back
    case 53: return .escape
    case 49: return .skip
    default:
      switch event.charactersIgnoringModifiers?.lowercased() {
      case "f": return .fits
      case "n": return .doesNotFit
      case "g": return .gap
      case "h": return .hidden
      case "d": return .doubled
      case "s": return .step
      default: return .other
      }
    }
  }

  func apply(_ key: CheckKey) {
    if model.result != nil {
      // the record is written or refused: Return or Esc ends the check
      if key == .confirm || key == .escape { onClose() }
      return
    }
    switch model.marking.press(key) {
    case .none: break
    case .save: onSave(model.marking)
    case .close: onClose()
    }
  }
}
