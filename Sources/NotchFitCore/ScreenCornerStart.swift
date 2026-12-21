// The values the Screen corners stage (#110) starts on. The stage itself is not part of this change; this is the data it
// reads, so it starts on the display's own corners and not on a circle that is 30 px too small.
import Foundation
import NotchedDesign

/// A screen corner's start: the shape and radius the stage opens on.
public struct ScreenCornerStart: Equatable, Sendable {
  public var topLeft: OutlineShape
  public var topRight: OutlineShape
  public var bottomLeft: OutlineShape
  public var bottomRight: OutlineShape

  /// The corners of a display whose outline macOS does not report: a superellipse of exponent 4 and radius 70 px on
  /// all four, close to what the screen corners of the notched MacBook Pros are.
  public static let fallback = ScreenCornerStart(
    topLeft: .superellipse(radius: 70, exponent: 4), topRight: .superellipse(radius: 70, exponent: 4),
    bottomLeft: .superellipse(radius: 70, exponent: 4), bottomRight: .superellipse(radius: 70, exponent: 4))

  /// The four corners as `outline` fitted them, or `fallback` when there is no outline.
  public init(outline: ScreenOutline?) {
    guard let outline else {
      self = .fallback
      return
    }
    self.init(
      topLeft: outline.topLeft.shape, topRight: outline.topRight.shape, bottomLeft: outline.bottomLeft.shape,
      bottomRight: outline.bottomRight.shape)
  }

  public init(topLeft: OutlineShape, topRight: OutlineShape, bottomLeft: OutlineShape, bottomRight: OutlineShape) {
    self.topLeft = topLeft
    self.topRight = topRight
    self.bottomLeft = bottomLeft
    self.bottomRight = bottomRight
  }
}
