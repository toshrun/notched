// The display outline macOS reports as `NSScreen.bezelPath`, read behind a selector check and a type check, and handed
// to NotchedDesign's `ScreenOutline`. `bezelPath` is private API: it is present on macOS 26.5 and may go away, so every
// way it can be absent or wrong is a named `OutlineFailure`, and none of them crashes or throws. Nothing is cached.
import AppKit
import Foundation
import NotchedCore
import NotchedDesign
import NotchedMac
import ObjectiveC

/// The outline of `display`, read from its screen. `noPath` when the screen is gone or has no `bezelPath`.
///
/// The path is normalised to the screen's frame and scaled by the display's panel pixels per point, so it is in the
/// panel pixels of the mode `display` was captured in; NotchFit and `notched doctor` read the default mode.
@MainActor
public func readScreenOutline(of display: DisplayFacts) -> Result<ScreenOutline, OutlineFailure> {
  guard let screen = screen(for: CGDirectDisplayID(display.displayID)) else { return .failure(.noPath) }
  return readScreenOutline(
    from: screen, frame: screen.frame.size, geometry: display.geometry, osBuild: operatingSystemBuild())
}

/// The outline `object` answers to `bezelPath`: the seam a test stands a stub behind.
///
/// - Parameters:
///   - object: the screen, or a stand-in.
///   - frame: the display's size, points.
///   - geometry: the display's mode; the outline is scaled by its panel pixels per point, not its framebuffer's.
///   - osBuild: kern.osversion.
public func readScreenOutline(
  from object: NSObject, frame: CGSize, geometry: DisplayGeometry, osBuild: String
) -> Result<ScreenOutline, OutlineFailure> {
  let selector = NSSelectorFromString("bezelPath")
  guard object.responds(to: selector) else { return .failure(.noPath) }
  // value(forKey:) on a method that returns nothing, or a struct, raises an Objective-C exception Swift cannot catch
  guard returnsObject(selector, of: object) else { return .failure(.notBezierPath) }
  guard let value = object.value(forKey: "bezelPath") else { return .failure(.noPath) }
  guard let path = value as? NSBezierPath else { return .failure(.notBezierPath) }
  guard let elements = elements(of: path) else { return .failure(.notClosed) }
  return ScreenOutline.read(
    elements: elements, frame: (Double(frame.width), Double(frame.height)), panelScale: geometry.panelScale,
    osBuild: osBuild)
}

/// Whether `selector` on `object` returns an object (type encoding `@`).
func returnsObject(_ selector: Selector, of object: NSObject) -> Bool {
  guard let method = class_getInstanceMethod(type(of: object), selector) else { return false }
  let encoding = method_copyReturnType(method)
  defer { free(encoding) }
  return encoding.pointee == CChar(UInt8(ascii: "@"))
}

/// The path's elements, or nil for a kind of element this reader does not know.
func elements(of path: NSBezierPath) -> [BezelPathElement]? {
  var out: [BezelPathElement] = []
  var current = NSPoint.zero
  var points = [NSPoint](repeating: .zero, count: 3)
  func point(_ p: NSPoint) -> BezelPoint { BezelPoint(x: Double(p.x), y: Double(p.y)) }
  for i in 0..<path.elementCount {
    let kind = path.element(at: i, associatedPoints: &points)
    switch kind {
    case .moveTo:
      out.append(.move(point(points[0])))
      current = points[0]
    case .lineTo:
      out.append(.line(point(points[0])))
      current = points[0]
    case .closePath:
      out.append(.close)
    default:
      // 2 is a cubic curve (`curveTo`, `cubicCurveTo`), 4 a quadratic curve, which becomes the cubic with the same shape
      switch kind.rawValue {
      case 2:
        out.append(.curve(control1: point(points[0]), control2: point(points[1]), end: point(points[2])))
        current = points[2]
      case 4:
        let c = points[0]
        let end = points[1]
        let c1 = NSPoint(x: current.x + 2 / 3 * (c.x - current.x), y: current.y + 2 / 3 * (c.y - current.y))
        let c2 = NSPoint(x: end.x + 2 / 3 * (c.x - end.x), y: end.y + 2 / 3 * (c.y - end.y))
        out.append(.curve(control1: point(c1), control2: point(c2), end: point(end)))
        current = end
      default:
        return nil
      }
    }
  }
  return out
}
