// Profile: one display cut-out, schema 0.3 by default, 0.4 when it states a cut-out kind or panel construction, 0.5
// when it states panel corners or a cut-out of kind none, 0.6 with a macos-bezel-path measurement, and 0.7 when it
// states a square corner, leaves a corner out, or states a panel without its technology (0.2 profiles still decode).
// See schema/profile.schema.json and docs/definition.md.

/// How far a profile's geometry can be trusted. Ordered: each level implies the ones before it.
public enum ProfileStatus: String, Sendable, CaseIterable, Comparable {
  /// Only what macOS reports: a rectangle, never the real outline.
  case reported
  /// A starting point: a probe on the panel, an imported mask, or any shape not measured by a validated method.
  case seed
  /// One session of a measurement method, with its error.
  case measured
  /// Two independent sessions or methods that agree within their errors. By camera methods: sessions on two or more
  /// dates, or both camera methods; `validate` checks the dates and methods, not the agreement.
  case corroborated
  /// Corroborated, and the method's error confirmed against an artefact of known shape: `instrumentVerification` is
  /// `artefact`.
  case validated

  private var rank: Int { ProfileStatus.allCases.firstIndex(of: self)! }
  public static func < (a: ProfileStatus, b: ProfileStatus) -> Bool { a.rank < b.rank }

  /// Whether geometry at this status may be presented as the real outline: `measured` or better.
  public var isAuthoritative: Bool { self >= .measured }
}

public enum ProfileScope: String, Sendable, CaseIterable {
  /// Holds for every unit of the model and panel.
  case model
  /// Measured on one unit only.
  case device
}

/// Which display a profile describes.
public struct ProfileKey: Equatable, Hashable, Sendable {
  public var modelIdentifier: String
  public var panelWidth: Int
  public var panelHeight: Int
  public var displayVendor: Int
  public var displayProduct: Int

  public init(modelIdentifier: String, panelWidth: Int, panelHeight: Int, displayVendor: Int, displayProduct: Int) {
    self.modelIdentifier = modelIdentifier
    self.panelWidth = panelWidth
    self.panelHeight = panelHeight
    self.displayVendor = displayVendor
    self.displayProduct = displayProduct
  }

  /// The display in words: `model Mac17,2, panel 3024×1964, vendor 1552, product 41227`.
  public var described: String {
    "model \(modelIdentifier), panel \(panelWidth)×\(panelHeight), vendor \(displayVendor), product \(displayProduct)"
  }
}

/// What macOS reported when the profile was made, for matching it to a display.
public struct Fingerprint: Equatable, Sendable {
  /// The reported notch in points from the display's top-left, y down; nil when macOS reports none.
  public var reportedNotch: Rect<DisplayPoints>?
  /// Framebuffer pixels per point in the mode it was read in.
  public var scale: Double

  public init(reportedNotch: Rect<DisplayPoints>?, scale: Double) {
    self.reportedNotch = reportedNotch
    self.scale = scale
  }
}

public struct ContourVertex: Equatable, Sendable {
  public var x: Double
  public var y: Double
  /// One standard deviation of the vertex's position along the contour normal, in panel pixels; nil when not measured,
  /// as for a hand fit.
  public var sigma: Double?

  public init(x: Double, y: Double, sigma: Double?) {
    self.x = x
    self.y = y
    self.sigma = sigma
  }

  public var point: Point<PanelPixels> { Point(x: x, y: y) }
}

public struct CoveragePixel: Equatable, Sendable {
  public var x: Int
  public var y: Int
  /// The fraction of the pixel occluded, 0 to 1.
  public var value: Double
  public var sigma: Double

  public init(x: Int, y: Int, value: Double, sigma: Double) {
    self.x = x
    self.y = y
    self.value = value
    self.sigma = sigma
  }
}

public struct ProfileError: Equatable, Sendable {
  public var contourMax95Straight: Double?
  public var contourMax95Corner: Double?
  public var coverageRMS: Double?

  public init(contourMax95Straight: Double? = nil, contourMax95Corner: Double? = nil, coverageRMS: Double? = nil) {
    self.contourMax95Straight = contourMax95Straight
    self.contourMax95Corner = contourMax95Corner
    self.coverageRMS = coverageRMS
  }
}

public struct Parallax: Equatable, Sendable {
  /// Depth of the occluding edge above the pixel plane, in millimetres.
  public var d: Double
  public var sigma: Double

  public init(d: Double, sigma: Double) {
    self.d = d
    self.sigma = sigma
  }
}

public enum MeasurementMethod: String, Sendable, CaseIterable {
  case reported
  case rowMask = "row-mask"
  case probe
  case edgeIntegration = "edge-integration"
  case photometry
  case observerVernier = "observer-vernier"
  case observerMatching = "observer-matching"
  /// A shape set by eye against the housing, with no camera and no reduction. Schema 0.3.
  case handFit = "hand-fit"
  /// The display outline macOS reports as `NSScreen.bezelPath`, read and fitted: what macOS reports, not an observation
  /// of the glass. Schema 0.6, with the macOS build and the normalisation scale it was read at.
  case macosBezelPath = "macos-bezel-path"

  /// Methods that reduce evidence to a measured contour.
  public var isReduction: Bool { [.edgeIntegration, .photometry, .observerVernier, .observerMatching].contains(self) }
  public var isObserver: Bool { self == .observerVernier || self == .observerMatching }
}

/// How the observer's line of sight was held square to the glass.
public enum Alignment: String, Sendable, CaseIterable {
  /// The open eye's reflection centred in a ring at the region measured, before each block.
  case reflection
  /// The head at a fixed, measured position.
  case fixed
  case none
}

/// What checked the measuring instrument itself: `none` for the observer method, whose only check is the observer's
/// own calibration against on-screen shapes of known geometry.
public enum InstrumentVerification: String, Sendable, CaseIterable {
  case none
  /// The method's error confirmed against a physical artefact of known shape.
  case artefact
}

/// A value with its 95% interval.
public struct Interval: Equatable, Sendable {
  public var value: Double
  public var lower: Double
  public var upper: Double
  public init(value: Double, lower: Double, upper: Double) {
    self.value = value
    self.lower = lower
    self.upper = upper
  }
}

/// The observer's calibration against the virtual housing (V0), for one window geometry.
public struct VernierCalibration: Equatable, Sendable {
  /// The V0 sample point, such as `V0-side-left`.
  public var configuration: String
  /// Point of subjective alignment minus the known edge, outward positive, px.
  public var bias: Interval
  /// The fitted psychometric spread, px.
  public var sigma: Double
  public init(configuration: String, bias: Interval, sigma: Double) {
    self.configuration = configuration
    self.bias = bias
    self.sigma = sigma
  }
}

/// The observer's matching calibration (M0): `known = offset + gain × matched` over the visible fractions tested.
public struct MatchingCalibration: Equatable, Sendable {
  public var offset: Double
  public var gain: Double
  /// The largest |matched − known| visible fraction before correction.
  public var maxBias: Double
  public init(offset: Double, gain: Double, maxBias: Double) {
    self.offset = offset
    self.gain = gain
    self.maxBias = maxBias
  }
}

/// Who measured by the observer method and how well they did on known shapes.
public struct ObserverSummary: Equatable, Sendable {
  /// A pseudonymous handle.
  public var handle: String
  public var vernier: [VernierCalibration]
  public var matching: MatchingCalibration
  /// Notch width at the side sample points' mean height, px: free of lateral parallax to first order.
  public var width: Interval?
  /// Notch centre, px from the panel's left edge: affected by lateral head offset.
  public var centre: Interval?
  /// Whether this observer's calibration allows the profile to count towards `corroborated`.
  public var canCorroborate: Bool
  public init(
    handle: String, vernier: [VernierCalibration], matching: MatchingCalibration, width: Interval?, centre: Interval?,
    canCorroborate: Bool
  ) {
    self.handle = handle
    self.vernier = vernier
    self.matching = matching
    self.width = width
    self.centre = centre
    self.canCorroborate = canCorroborate
  }
}

public struct Measurement: Equatable, Sendable {
  public var method: MeasurementMethod
  /// The tool version that reduced it.
  public var version: String
  /// YYYY-MM-DD.
  public var date: String
  /// A handle; never a real name, email, or host.
  public var contributor: String
  /// The macOS build (`kern.osversion`, such as `25F80`) the display outline was read on. Set for `macos-bezel-path`
  /// and for no other method.
  public var osBuild: String?
  /// The scale that normalised the outline to the display's frame. Set for `macos-bezel-path` and for no other method.
  public var scale: Double?
  /// How each piece of the display outline was fitted. Set for `macos-bezel-path` and for no other method.
  public var fits: BezelPathFits?

  public init(
    method: MeasurementMethod, version: String, date: String, contributor: String, osBuild: String? = nil,
    scale: Double? = nil, fits: BezelPathFits? = nil
  ) {
    self.method = method
    self.version = version
    self.date = date
    self.contributor = contributor
    self.osBuild = osBuild
    self.scale = scale
    self.fits = fits
  }
}

/// One piece of the display outline macOS reports, fitted: its curve, its radius and the largest distance from the
/// reported path to the curve, sides included. Panel pixels.
public struct BezelPieceFit: Equatable, Sendable {
  public enum Curve: Equatable, Sendable {
    /// Two straight runs meet at a point.
    case square
    /// A quarter circle.
    case circular
    /// `|x/r|^n + |y/r|^n = 1`, 2 < n <= 8.
    case superellipse(exponent: Double)
  }

  public var curve: Curve
  /// Greater than 0; 0 for a square piece, which has none.
  public var radius: Double
  /// At least 0.
  public var deviation: Double

  public init(curve: Curve, radius: Double, deviation: Double) {
    self.curve = curve
    self.radius = radius
    self.deviation = deviation
  }
}

/// The eight pieces of the display outline, fitted: the four screen corners, the notch's two shoulders and its two lower
/// corners. What macOS reports, not an observation of the glass.
public struct BezelPathFits: Equatable, Sendable {
  public var topLeft: BezelPieceFit
  public var topRight: BezelPieceFit
  public var bottomLeft: BezelPieceFit
  public var bottomRight: BezelPieceFit
  public var leftShoulder: BezelPieceFit
  public var rightShoulder: BezelPieceFit
  public var leftLowerNotchCorner: BezelPieceFit
  public var rightLowerNotchCorner: BezelPieceFit

  public init(
    topLeft: BezelPieceFit, topRight: BezelPieceFit, bottomLeft: BezelPieceFit, bottomRight: BezelPieceFit,
    leftShoulder: BezelPieceFit, rightShoulder: BezelPieceFit, leftLowerNotchCorner: BezelPieceFit,
    rightLowerNotchCorner: BezelPieceFit
  ) {
    self.topLeft = topLeft
    self.topRight = topRight
    self.bottomLeft = bottomLeft
    self.bottomRight = bottomRight
    self.leftShoulder = leftShoulder
    self.rightShoulder = rightShoulder
    self.leftLowerNotchCorner = leftLowerNotchCorner
    self.rightLowerNotchCorner = rightLowerNotchCorner
  }

  /// The pieces by their name in a document, in a fixed order.
  public var named: [(name: String, fit: BezelPieceFit)] {
    [
      ("topLeft", topLeft), ("topRight", topRight), ("bottomLeft", bottomLeft), ("bottomRight", bottomRight),
      ("leftShoulder", leftShoulder), ("rightShoulder", rightShoulder), ("leftLowerNotchCorner", leftLowerNotchCorner),
      ("rightLowerNotchCorner", rightLowerNotchCorner),
    ]
  }
}

/// What kind of cut-out a profile outlines. Physical geometry only: never the reported geometry of a display.
public enum CutoutKind: String, Sendable, CaseIterable {
  /// An opening with a flat lower edge and shoulders where it meets the panel. Its attachment says where it lies.
  case notch
  /// A closed rounded opening, such as a circle or a stadium. Its attachment says where it lies.
  case hole
  /// No opening: the profile states that the display has none, and has no contour. Valid from schema 0.5. Written `none`; the Swift name
  /// avoids `none`, which on an optional `Cutout` or `CutoutKind` would read as nil.
  case noCutout = "none"
}

/// How a cut-out meets the panel.
public enum CutoutAttachment: String, Sendable, CaseIterable {
  /// The cut-out opens onto the panel's top edge.
  case topEdge = "top-edge"
  /// The cut-out lies inside the panel, clear of every edge.
  case interior
}

/// The cut-out a profile outlines. `attachment` is nil exactly when `kind` is `noCutout`. Schema 0.4; kind `none` from
/// schema 0.5.
public struct Cutout: Equatable, Sendable {
  public let kind: CutoutKind
  public let attachment: CutoutAttachment?

  private init(kind: CutoutKind, attachment: CutoutAttachment?) {
    self.kind = kind
    self.attachment = attachment
  }

  public static func notch(_ attachment: CutoutAttachment = .topEdge) -> Cutout {
    Cutout(kind: .notch, attachment: attachment)
  }

  public static func hole(_ attachment: CutoutAttachment = .interior) -> Cutout {
    Cutout(kind: .hole, attachment: attachment)
  }

  /// A display with no cut-out. Not named `none`: `profile.cutout == .none` would compile as a nil check.
  public static let noOpening = Cutout(kind: .noCutout, attachment: nil)
}

public enum PanelTechnology: String, Sendable, CaseIterable {
  case lcd
  case miniLEDLCD = "mini-led-lcd"
  case oled
}

/// How a stated subpixel layout was checked.
public enum SubpixelVerification: Equatable, Sendable {
  /// Not checked.
  case none
  /// Checked against a photo of the panel; only the photo's digest is kept, never the photo.
  case photo(digest: String)
}

/// The subpixel layout a profile states, by name, and how it was checked. Not the observer's stripe model
/// (`SubpixelLayout`), which is a measurement aid.
public struct PanelSubpixelLayout: Equatable, Sendable {
  /// A lowercase name such as `rgb-stripe`.
  public var name: String
  public var verification: SubpixelVerification

  public init(name: String, verification: SubpixelVerification) {
    self.name = name
    self.verification = verification
  }

  /// The names of the two stripe layouts the reduction models.
  static let rgbStripe = "rgb-stripe"
  static let bgrStripe = "bgr-stripe"

  /// Whether this layout can lift the cap on an observer profile's status: one of the two stripe layouts the
  /// reduction models, verified by a photo. The status caps and the `observer-layout-unverified` rule both read it.
  var liftsObserverCap: Bool {
    guard case .photo = verification else { return false }
    return name == Self.rgbStripe || name == Self.bgrStripe
  }
}

/// One outer corner of the panel: a curve and its radius in panel pixels. Schema 0.5; `square` from schema 0.7.
public struct PanelCorner: Equatable, Sendable {
  public enum Curve: Equatable, Sendable {
    /// A quarter circle.
    case circular
    /// `|x/r|^n + |y/r|^n = 1` with exponent `n`, 2 < n <= 8.
    case superellipse(exponent: Double)
    /// The two edges meet at a point: no curve and no radius. Schema 0.7.
    case square
  }

  public var curve: Curve
  /// Panel pixels, greater than 0: how far the curve reaches along the top or bottom edge. For a circular corner, and a
  /// superellipse with no `radiusY`, also how far it reaches along the side edge. 0 for a square corner, which has
  /// none.
  public var radius: Double
  /// Panel pixels, greater than 0: how far a superellipse reaches along the side edge. Nil means equal to `radius`;
  /// a circular corner ignores it and is never written with one.
  public var radiusY: Double?

  public init(curve: Curve, radius: Double, radiusY: Double? = nil) {
    self.curve = curve
    self.radius = radius
    self.radiusY = radiusY
  }

  /// How far the curve reaches along the side edge: `radiusY`, else `radius`.
  public var verticalRadius: Double {
    if case .circular = curve { return radius }
    return radiusY ?? radius
  }

  public static func circular(radius: Double) -> PanelCorner { PanelCorner(curve: .circular, radius: radius) }

  /// A square corner: radius 0, no `radiusY`.
  public static let square = PanelCorner(curve: .square, radius: 0)

  public static func superellipse(radius: Double, radiusY: Double? = nil, exponent: Double) -> PanelCorner {
    PanelCorner(curve: .superellipse(exponent: exponent), radius: radius, radiusY: radiusY)
  }
}

/// The panel's outer corners: each one stated, or nil when nobody measured it. Schema 0.5 states all four, none square;
/// from schema 0.7 a corner may be square or left out, and at least one is stated. The values are hand-fit and carry
/// no error of their own: the profile's `error` does not cover them, whatever its status.
public struct PanelCorners: Equatable, Sendable {
  public var topLeft: PanelCorner?
  public var topRight: PanelCorner?
  public var bottomLeft: PanelCorner?
  public var bottomRight: PanelCorner?

  public init(
    topLeft: PanelCorner? = nil, topRight: PanelCorner? = nil, bottomLeft: PanelCorner? = nil,
    bottomRight: PanelCorner? = nil
  ) {
    self.topLeft = topLeft
    self.topRight = topRight
    self.bottomLeft = bottomLeft
    self.bottomRight = bottomRight
  }

  /// The corners by their name in a document, in a fixed order; nil for a corner nobody measured.
  public var named: [(name: String, corner: PanelCorner?)] {
    [("topLeft", topLeft), ("topRight", topRight), ("bottomLeft", bottomLeft), ("bottomRight", bottomRight)]
  }

  /// Whether no corner is stated, which no schema allows.
  var isEmpty: Bool { named.allSatisfy { $0.corner == nil } }

  /// Whether a corner is left out, as nobody measured it. Schema 0.7.
  var leavesACornerOut: Bool { named.contains { $0.corner == nil } }

  /// Whether a corner is square. Schema 0.7.
  var hasASquareCorner: Bool { named.contains { $0.corner?.curve == .square } }
}

/// How the panel is built. Schema 0.4; `corners` from schema 0.5; corners without `technology` from schema 0.7.
public struct PanelConstruction: Equatable, Sendable {
  /// Nil when the profile does not state it, as a hand fit of the corners does not know it. Schema 0.7.
  public var technology: PanelTechnology?
  public var subpixelLayout: PanelSubpixelLayout?
  public var corners: PanelCorners?

  public init(
    technology: PanelTechnology? = nil, subpixelLayout: PanelSubpixelLayout? = nil, corners: PanelCorners? = nil
  ) {
    self.technology = technology
    self.subpixelLayout = subpixelLayout
    self.corners = corners
  }

  /// Whether the block uses what only schema 0.7 allows: no technology, a corner left out, or a square corner.
  var needsCornerKindsSchema: Bool {
    technology == nil || corners.map { $0.leavesACornerOut || $0.hasASquareCorner } == true
  }
}

/// A display cut-out profile. Immutable once published: derived geometry never changes it. `digest` covers every
/// other field; `Profile.sealed` computes it.
public struct Profile: Equatable, Sendable {
  /// The schema version new profiles are written in.
  public static let schemaVersion = "0.3"
  /// The first schema version that allows `cutout` and `panel`. A profile that uses either is written in it; one that
  /// uses neither stays in `schemaVersion`.
  public static let cutoutSchemaVersion = "0.4"
  /// The first schema version that allows `panel.corners` and a cut-out of kind `none`. A profile that uses either is
  /// written in it.
  public static let cornersSchemaVersion = "0.5"
  /// The first schema version that allows a `macos-bezel-path` measurement. A profile that has one is written in it.
  public static let bezelPathSchemaVersion = "0.6"
  /// The first schema version that allows a square corner, a corner left out of `panel.corners`, and a panel without
  /// its technology. A profile that uses any of them is written in it.
  public static let cornerKindsSchemaVersion = "0.7"
  /// The schema versions `decode` accepts, oldest first.
  public static let supportedSchemaVersions = ["0.2", "0.3", "0.4", "0.5", "0.6", "0.7"]
  /// The first schema version that allows a hand-fit measurement and a vertex without a sigma.
  public static let handFitSchemaVersion = "0.3"
  public static let definition = "orthographic-occlusion/1"

  /// The schema version the profile is written in; part of the digest.
  public var schema: String
  public var id: String
  public var key: ProfileKey
  public var fingerprint: Fingerprint
  /// What `contour` outlines; nil in a profile that does not state it, which `resolvedCutout` reads as a notch on the
  /// top edge. Schema 0.4.
  public var cutout: Cutout?
  /// How the panel is built; nil when the profile does not state it. Schema 0.4.
  public var panel: PanelConstruction?
  /// Empty only when `cutout` is `none`; `semanticProblems` reports it otherwise.
  public var contour: [ContourVertex]
  public var coverage: [CoveragePixel]?
  public var status: ProfileStatus
  public var scope: ProfileScope
  public var error: ProfileError
  public var parallax: Parallax?
  public var measurements: [Measurement]
  public var evidenceDigest: String?
  /// For the observer method: the observer's handle and calibration; nil otherwise.
  public var observer: ObserverSummary?
  public var alignment: Alignment
  public var instrumentVerification: InstrumentVerification
  public var digest: String

  public init(
    schema: String? = nil, id: String, key: ProfileKey, fingerprint: Fingerprint,
    contour: [ContourVertex], coverage: [CoveragePixel]? = nil, status: ProfileStatus, scope: ProfileScope,
    error: ProfileError = ProfileError(), parallax: Parallax? = nil, measurements: [Measurement] = [],
    evidenceDigest: String? = nil, observer: ObserverSummary? = nil, alignment: Alignment = .none,
    instrumentVerification: InstrumentVerification = .none, cutout: Cutout? = nil, panel: PanelConstruction? = nil,
    digest: String = ""
  ) {
    if let schema {
      self.schema = schema
    } else if panel?.needsCornerKindsSchema == true {
      self.schema = Profile.cornerKindsSchemaVersion
    } else if measurements.contains(where: { $0.method == .macosBezelPath }) {
      self.schema = Profile.bezelPathSchemaVersion
    } else if panel?.corners != nil || cutout?.kind == .noCutout {
      self.schema = Profile.cornersSchemaVersion
    } else {
      self.schema = cutout != nil || panel != nil ? Profile.cutoutSchemaVersion : Profile.schemaVersion
    }
    self.id = id
    self.key = key
    self.fingerprint = fingerprint
    self.contour = contour
    self.coverage = coverage
    self.status = status
    self.scope = scope
    self.error = error
    self.parallax = parallax
    self.measurements = measurements
    self.evidenceDigest = evidenceDigest
    self.observer = observer
    self.alignment = alignment
    self.instrumentVerification = instrumentVerification
    self.cutout = cutout
    self.panel = panel
    self.digest = digest
  }

  /// The cut-out the profile describes: `cutout`, or a notch on the top edge when it is absent.
  public var resolvedCutout: Cutout { cutout ?? .notch(.topEdge) }

  /// The contour as panel points.
  public var polygon: [Point<PanelPixels>] { contour.map(\.point) }
}
