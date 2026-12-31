// Notch: a display's notch in one value. The outline comes from the most trusted profile measured or better, or is
// the rectangle macOS reports when there is none, as reported geometry that no profile stands behind, and the value
// knows where it lies on screen. A published seed, such as a hand fit, answers when nothing is measured, and a caller
// may opt in to its own seeds; a seed's status stays `seed`.
import CoreGraphics
import Foundation
import NotchedCore
import NotchedDesign
import NotchedProfiles

/// The data product an outline comes from.
public enum NotchSource: String, Sendable {
  /// A profile: measured outline data, with a status.
  case profile
  /// The rectangle macOS reports: reported geometry, never the real outline.
  case reportedGeometry = "reported-geometry"
}

/// A display's notch: its outline in panel pixels, how far to trust it, and where it lies on screen.
///
/// The outline comes from the most trusted profile for the display at `measured` or better, else a published seed.
/// Without one it is the rectangle macOS reports: `source` is `reportedGeometry`, `status` is `reported`, and no
/// profile is made from it. A `seed` is never presented as the real outline: its `status` stays `seed`, so every
/// result still says it is not authoritative. Without `allowSeed`, `builtIn` never reads the seeds saved on this Mac,
/// and a seed among `extraProfiles`, or an unpublished seed passed to `init(display:profiles:allowSeed:)`, is kept
/// apart in `seed` and does not give the outline. With `allowSeed`, the default for `builtIn`, those seeds count, and
/// the most trusted one gives the outline when no measured profile exists. A caller that wants measured profiles only
/// checks `status`.
@available(*, deprecated, message: "use ScreenShape from the Notched product; Notch is removed at 1.0")
public struct Notch: Sendable {
  /// The display the notch is on.
  public let display: DisplayFacts
  /// The profile the outline comes from: measured or better, or, when no measured profile exists, a published seed or,
  /// with `allowSeed`, any seed; nil when the outline is the reported rectangle.
  public let profile: Profile?
  /// The most trusted seed for the display, if any. Gives the outline only when `profile` is that seed.
  public let seed: Profile?
  /// Which data product the outline comes from: a profile, or the reported rectangle.
  public let source: NotchSource
  /// The profile's status, or `reported` when the outline is the reported rectangle.
  public let status: ProfileStatus
  /// The outline, in panel pixels: the profile's contour, or the reported rectangle.
  public let outline: DesignPath<PanelPixels>
  /// The outline's bounding rectangle, in panel pixels.
  public let bounds: Rect<PanelPixels>
  /// What the design operations work on: the profile, or the reported rectangle, which is never a profile.
  let shape: Shape

  enum Shape: Sendable {
    case profile(Profile)
    case rectangle(TopEdgeRectangle)
  }

  /// The notch on `display`, from the most trusted of `profiles` for it; nil when the display reports no notch, or
  /// the outline is empty, as from a profile that was never validated. Profiles for other displays are ignored, as
  /// is a profile whose cut-out is not a notch. Seeds give the outline only when no measured profile exists: one
  /// published with Notched either way, any other only with `allowSeed`.
  public init?(display: DisplayFacts, profiles: [Profile], allowSeed: Bool = false) {
    self.init(
      display: display, profiles: profiles, allowSeed: allowSeed, publishedDigests: BundledProfiles.publishedDigests)
  }

  /// `init(display:profiles:allowSeed:)`, with a seed counted as published when its digest is among
  /// `publishedDigests`.
  init?(display: DisplayFacts, profiles: [Profile], allowSeed: Bool, publishedDigests: Set<String>) {
    guard let reported = display.fingerprint.reportedNotch else { return nil }
    let notchProfiles = profiles.filter { $0.resolvedCutout.kind == .notch }
    let measured = mostTrusted(
      notchProfiles.filter { SeedsFolder.mayGiveOutline($0, allowSeed: allowSeed, published: publishedDigests) },
      for: display.key)
    let shape: Shape
    let outline: DesignPath<PanelPixels>
    if let measured {
      shape = .profile(measured)
      outline = DesignPath(loops: [measured.polygon])
    } else {
      let panel = Rect<PanelPixels>(
        x: 0, y: 0, width: Double(display.key.panelWidth), height: Double(display.key.panelHeight))
      guard let rect = reportedCutoutRectangle(notch: reported, geometry: display.geometry),
        let rectangle = try? TopEdgeRectangle(rect, panel: panel)
      else { return nil }
      shape = .rectangle(rectangle)
      outline = DesignPath(loops: [rectangle.corners])
    }
    guard let bounds = outline.bounds else { return nil }
    self.display = display
    profile = measured
    seed = mostTrusted(notchProfiles.filter { $0.status == .seed }, for: display.key)
    source = measured == nil ? .reportedGeometry : .profile
    status = measured?.status ?? .reported
    self.shape = shape
    self.outline = outline
    self.bounds = bounds
  }

  /// The seeds folder of Notched Measure and NotchFit, `~/Library/Application Support/Notched/seeds`. Reading it
  /// first moves a `Notched Measure/seeds` folder of 0.4 or earlier there, once.
  public static var seedsFolder: URL {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    _ = try? SeedsFolder.migrate(applicationSupport: support)
    return SeedsFolder.url(applicationSupport: support)
  }

  /// The valid profiles in `folder` that are current notch seeds: `<model>-<width>x<height>.previous.json` copies are
  /// left out, since they are the seed a newer one replaced, and so is any profile whose cut-out is not a notch, such
  /// as a `<model>-<width>x<height>.hole.json` hole fit, which is never the display's outline.
  public static func currentSeeds(in folder: URL) -> [Profile] { SeedsFolder.read(folder).seeds }

  /// The notch on the built-in display, from the profiles published with Notched and any valid profiles in
  /// `extraProfiles`; nil when no built-in display is active or it reports no notch.
  ///
  /// A published seed gives the outline when no measured profile exists, whatever `allowSeed` says. With `allowSeed`,
  /// the seeds in `seedsFolder` and any in `extraProfiles` count too, and the most trusted seed gives the outline when
  /// no measured profile exists. The newest seed wins among seeds, a seed wins over a published `seed`, and a published
  /// profile at `measured` or better wins over them. `allowSeed` defaults to `SeedsFolder.answersByDefault`, as in
  /// `ScreenShape` and the tools.
  @MainActor
  public static func builtIn(
    extraProfiles: URL? = nil, allowSeed: Bool = SeedsFolder.answersByDefault, seedsFolder: URL? = nil
  ) -> Notch? {
    guard let display = activeDisplayFacts().first(where: \.isBuiltIn) else { return nil }
    let extra = extraProfiles.map { validProfiles(in: $0.path) } ?? []
    let seeds = allowSeed ? currentSeeds(in: seedsFolder ?? Self.seedsFolder) : []
    return Notch(
      display: display, extra: extra, seeds: seeds, published: BundledProfiles.all, allowSeed: allowSeed)
  }

  /// The notch from `extra` and `published` profiles and `seeds`: with `allowSeed`, a seed wins over a profile at
  /// `seed` among the first two, and a profile at `measured` or better wins over a seed. Without it the seeds, and any
  /// seed among `extra`, are left out, and a seed among `published` still answers.
  init?(display: DisplayFacts, extra: [Profile], seeds: [Profile], published: [Profile], allowSeed: Bool) {
    self.init(
      display: display, profiles: addingSeeds(allowSeed ? seeds : [], to: extra + published), allowSeed: allowSeed,
      publishedDigests: Set(published.map(\.digest)))
  }

  /// The outline prepared for `NotchedDesign`: clearance, smooth unions, and fits. Its results carry `status`.
  /// - Throws: `profile` for reported geometry: the rectangle macOS reports is not a profile's contour.
  public func contour() throws -> NotchContour {
    switch shape {
    case .profile(let p): return try NotchContour(profile: p)
    case .rectangle:
      throw NotchedError(
        .profile, "the outline is reported geometry, not a profile's contour: no contour() for it")
    }
  }

  /// The outline grown by `distance` panel pixels, or shrunk when negative, clipped to the panel.
  public func offset(_ distance: Double) throws -> DesignPath<PanelPixels> {
    switch shape {
    case .profile: return try contour().offset(distance).path
    case .rectangle(let r): return try r.offset(distance)
    }
  }

  /// The band between the outline grown by `inner` and by `outer` panel pixels (inner < outer), clipped to the panel: a
  /// stroke around the notch. Fill it with the nonzero rule.
  public func ring(_ inner: Double, _ outer: Double) throws -> DesignPath<PanelPixels> {
    switch shape {
    case .profile: return try contour().ring(inner: inner, outer: outer).path
    case .rectangle(let r): return try r.ring(inner: inner, outer: outer)
    }
  }

  /// `bounds` grown by `padding` panel pixels on each side and cut to the panel: the part of the panel a view over the
  /// notch shows, for `DesignShape(_:frame:)`. Its top edge is the panel's.
  public func frame(padding: Double = 0) -> Rect<PanelPixels> {
    let g = display.geometry
    let x0 = max(0, bounds.minX - padding)
    let y0 = max(0, bounds.minY - padding)
    let x1 = min(Double(g.panelWidth), bounds.maxX + padding)
    let y1 = min(Double(g.panelHeight), bounds.maxY + padding)
    return Rect(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
  }

  /// `frame(padding:)` in AppKit global coordinates (origin at the main display's bottom-left, y up): the frame for a
  /// window over the notch, whose content shows exactly that part of the panel.
  public func screenRect(padding: Double = 0) -> CGRect {
    let r = display.geometry.panelToGlobal.apply(frame(padding: padding))
    return CGRect(x: r.x, y: r.y, width: r.width, height: r.height)
  }
}
