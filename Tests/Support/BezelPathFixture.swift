// Apple's real display outline: the element dump of `NSScreen.bezelPath` on the owner's 14-inch MacBook Pro (Mac17,2,
// macOS 27.3, build 26C62), 25 elements, taken by corner-probe.swift on 2026-12-21 (issue #109, owner's comment) and
// transcribed exactly, the trailing move after the close included (AppKit leaves it there).
//
// The frame is 1512 x 982 pt at 2x. The path's bounds are 0 to 1512 by 0 to 982 already: scale 1.0, no inset, y up.
// The auxiliary areas put the notch's sides at 663.5 and 848.5 pt, which the path agrees with.
//
// The numbers in `corner`, `lowerCorner` and `shoulder` are this repository's own fit (CornerFit, via ScreenOutline)
// of this path, panel px, recorded to two decimals; the tests hold the pipeline to them within 0.05 px. They agree in
// order of magnitude with the issue's table (screen corners n 4, R 71; lower corners n 3, R 29; shoulders n 3, R 14).
// The table came from another build (25F80, macOS 26.5.1) on the same model. The extents agree (74.0, 28.9 and 13.6
// px) and the screen corners' fit agrees; the lower corners (R 23.5, n 2.4) and shoulders (R 16.7, n 3.7) fit about
// 20% off the table's. Either Apple's path changed between builds or the table came from another fitter; the owner
// ruled this dump the fixture, so the tests hold the repository's fit of it, not the table.
import Foundation
import NotchedDesign

/// A 14-inch MacBook Pro's display outline as `NSScreen.bezelPath` reports it: 1512 x 982 pt at 2x (panel
/// 3024 x 1964), y up.
public enum BezelPathFixture {
  public static let frame = (width: 1512.0, height: 982.0)
  public static let panelScale = 2.0
  public static let osBuild = "26C62"

  /// The sides of the notch as `auxiliaryTopLeftArea` and `auxiliaryTopRightArea` give them, points.
  public static let auxiliaryNotch = (left: 663.5, right: 848.5)

  /// This repository's fit of each piece of the path, panel px.
  public struct Row: Sendable {
    public var radius: Double
    public var exponent: Double
    public var deviation: Double
    public var extent: Double
    public var circleRadius: Double
    public var circleDeviation: Double
  }
  public static let corner = Row(
    radius: 71.21, exponent: 4.03, deviation: 0.13, extent: 74.0, circleRadius: 39.92, circleDeviation: 0.85)
  public static let lowerCorner = Row(
    radius: 23.55, exponent: 2.36, deviation: 0.05, extent: 28.87, circleRadius: 20.75, circleDeviation: 0.18)
  public static let shoulder = Row(
    radius: 16.74, exponent: 3.7, deviation: 0.02, extent: 13.63, circleRadius: 10.13, circleDeviation: 0.21)

  public static let elements: [BezelPathElement] = [
    .move(BezelPoint(x: 0.0028, y: 944.9973)),
    .curve(
      control1: BezelPoint(x: 0.0028, y: 947.9379), control2: BezelPoint(x: -0.0733, y: 959.0340),
      end: BezelPoint(x: 0.5722, y: 964.4291)),
    .curve(
      control1: BezelPoint(x: 1.2459, y: 970.0470), control2: BezelPoint(x: 2.8869, y: 973.5447),
      end: BezelPoint(x: 5.6719, y: 976.3298)),
    .curve(
      control1: BezelPoint(x: 8.4570, y: 979.1149), control2: BezelPoint(x: 11.9537, y: 980.7559),
      end: BezelPoint(x: 17.5709, y: 981.4278)),
    .curve(
      control1: BezelPoint(x: 22.9659, y: 982.0733), control2: BezelPoint(x: 34.0638, y: 981.9972),
      end: BezelPoint(x: 37.0027, y: 981.9972)),
    .line(BezelPoint(x: 656.6867, y: 981.9972)),
    .curve(
      control1: BezelPoint(x: 661.9740, y: 981.9972), control2: BezelPoint(x: 663.5000, y: 980.4712),
      end: BezelPoint(x: 663.5000, y: 975.1840)),
    .line(BezelPoint(x: 663.5000, y: 964.4344)),
    .curve(
      control1: BezelPoint(x: 663.5000, y: 959.8758), control2: BezelPoint(x: 663.3002, y: 956.2331),
      end: BezelPoint(x: 666.5185, y: 953.0147)),
    .curve(
      control1: BezelPoint(x: 669.7368, y: 949.7964), control2: BezelPoint(x: 673.3795, y: 949.9980),
      end: BezelPoint(x: 677.9382, y: 949.9980)),
    .line(BezelPoint(x: 834.0634, y: 949.9980)),
    .curve(
      control1: BezelPoint(x: 838.6221, y: 949.9980), control2: BezelPoint(x: 842.2648, y: 949.7964),
      end: BezelPoint(x: 845.4831, y: 953.0147)),
    .curve(
      control1: BezelPoint(x: 848.7014, y: 956.2331), control2: BezelPoint(x: 848.4998, y: 959.8758),
      end: BezelPoint(x: 848.4998, y: 964.4344)),
    .line(BezelPoint(x: 848.4998, y: 975.1840)),
    .curve(
      control1: BezelPoint(x: 848.4998, y: 980.4712), control2: BezelPoint(x: 850.0259, y: 981.9972),
      end: BezelPoint(x: 855.3149, y: 981.9972)),
    .line(BezelPoint(x: 1474.9971, y: 981.9972)),
    .curve(
      control1: BezelPoint(x: 1477.9378, y: 981.9972), control2: BezelPoint(x: 1489.0339, y: 982.0733),
      end: BezelPoint(x: 1494.4290, y: 981.4278)),
    .curve(
      control1: BezelPoint(x: 1500.0487, y: 980.7559), control2: BezelPoint(x: 1503.5446, y: 979.1149),
      end: BezelPoint(x: 1506.3297, y: 976.3298)),
    .curve(
      control1: BezelPoint(x: 1509.1147, y: 973.5447), control2: BezelPoint(x: 1510.7557, y: 970.0470),
      end: BezelPoint(x: 1511.4277, y: 964.4291)),
    .curve(
      control1: BezelPoint(x: 1512.0749, y: 959.0340), control2: BezelPoint(x: 1511.9971, y: 947.9379),
      end: BezelPoint(x: 1511.9971, y: 944.9973)),
    .line(BezelPoint(x: 1511.9971, y: 0.0000)),
    .line(BezelPoint(x: 0.0028, y: 0.0000)),
    .line(BezelPoint(x: 0.0028, y: 944.9973)),
    .close,
    .move(BezelPoint(x: 0.0028, y: 944.9973)),
  ]
}

extension BezelPathFixture {
  /// The path as a polyline in points, y down from the top-left: each cubic sampled at 256 points. The path's bounds
  /// are the frame already, so flipping y is the whole normalisation.
  public static let polyline: [(x: Double, y: Double)] = {
    var out: [(x: Double, y: Double)] = []
    var current = BezelPoint(x: 0, y: 0)
    func add(_ p: BezelPoint) { out.append((p.x, frame.height - p.y)) }
    for element in elements {
      switch element {
      case .move(let p), .line(let p):
        add(p)
        current = p
      case .curve(let a, let b, let c):
        for k in 1...256 {
          let t = Double(k) / 256
          let u = 1 - t
          add(
            BezelPoint(
              x: u * u * u * current.x + 3 * u * u * t * a.x + 3 * u * t * t * b.x + t * t * t * c.x,
              y: u * u * u * current.y + 3 * u * u * t * a.y + 3 * u * t * t * b.y + t * t * t * c.y))
        }
        current = c
      case .close: break
      }
    }
    return out
  }()

  /// How far the point (`x`, `y`), in points y down from the top-left, lies from the path.
  public static func distanceToPath(x: Double, y: Double) -> Double {
    zip(polyline, polyline.dropFirst()).map { a, b in
      let dx = b.x - a.x
      let dy = b.y - a.y
      let length = dx * dx + dy * dy
      let t = length == 0 ? 0 : max(0, min(1, ((x - a.x) * dx + (y - a.y) * dy) / length))
      return hypot(x - (a.x + t * dx), y - (a.y + t * dy))
    }.min() ?? .infinity
  }
}
