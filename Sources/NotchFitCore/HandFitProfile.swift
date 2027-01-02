// The saved result: a hand fit as a seed profile, schema 0.3, 0.6 when it started from the display outline, or 0.7 when
// it states screen corners.
import Foundation
import NotchedCore
import NotchedDesign

extension HandFit {
  /// A sealed seed profile for this fit: status `seed`, scope `device`, one `hand-fit` measurement, no sigma, error,
  /// parallax, evidence, or observer, alignment and instrument verification `none`. Never a probe or a row mask. It
  /// is schema 0.3 with no cut-out statement, and records `notchFitVersion` when the sides are mirrored (what the
  /// first release drew) and `handFitVersion` when they differ, and `outlineFitVersion` when it started from the display outline or its shoulders are
  /// superellipses; `filledFitVersion` in place of each when a part was filled in from another profile (`filledIn`).
  ///
  /// A fit that started from the display outline macOS reports (`outline`) also carries a `macos-bezel-path`
  /// measurement with the macOS build and the normalisation scale, which makes the profile schema 0.6. That measurement
  /// is where the start came from; the status stays `seed`: a person set the shape, and macOS only reported it.
  ///
  /// - Parameters:
  ///   - key: the display the fit is for.
  ///   - fingerprint: what macOS reported for it.
  ///   - date: YYYY-MM-DD.
  ///   - contributor: the contributor's handle.
  ///   - outline: where the outline the fit started from was read, or nil when it started from anything else.
  ///   - panel: the screen corners the person set, or nil for none; stating any makes the profile schema 0.7.
  ///   - filledIn: whether a part of the notch came from another profile and nobody confirmed it: the measurement then
  ///     records `filledFitVersion` in place of any other version, and the `macos-bezel-path` one is as above.
  public func profile(
    key: ProfileKey, fingerprint: Fingerprint, date: String, contributor: String, outline: ScreenOutline.Source? = nil,
    panel: PanelConstruction? = nil, filledIn: Bool = false
  ) throws -> Profile {
    guard key.panelWidth == panelWidth, key.panelHeight == panelHeight else {
      throw NotchedError(
        .profile, "the fit is for a \(panelWidth)×\(panelHeight) panel, not \(key.panelWidth)×\(key.panelHeight)")
    }
    let shape = shape
    // an outline start, or superellipse shoulders, reopen only by the outline reading; mirrored fits keep their bytes
    let fromOutline = outline != nil || shoulderExponent != Self.roundExponent
    let version =
      filledIn
      ? filledFitVersion : (fromOutline ? outlineFitVersion : (shape.isMirrored ? notchFitVersion : handFitVersion))
    return try handFitProfile(
      contour: shape.contour(), cutout: nil, idSuffix: "", version: version, key: key, fingerprint: fingerprint,
      date: date, contributor: contributor, outline: outline, panel: panel)
  }
}

extension HoleFit {
  /// A sealed seed profile for this hole: schema 0.4 with `cutout` hole and attachment interior, otherwise as a notch
  /// fit's: status `seed`, scope `device`, one `hand-fit` measurement of version `handFitVersion`.
  public func profile(
    key: ProfileKey, fingerprint: Fingerprint, date: String, contributor: String, panel: PanelConstruction? = nil
  ) throws -> Profile {
    guard key.panelWidth == panelWidth, key.panelHeight == panelHeight else {
      throw NotchedError(
        .profile, "the fit is for a \(panelWidth)×\(panelHeight) panel, not \(key.panelWidth)×\(key.panelHeight)")
    }
    return try handFitProfile(
      contour: outline(), cutout: .hole(.interior), idSuffix: "-hole", version: handFitVersion, key: key,
      fingerprint: fingerprint, date: date, contributor: contributor, panel: panel)
  }
}

/// The profile both kinds of hand fit write: the contour rounded to thousandths, and the one hand-fit measurement. Its
/// id is `<model>-<width>x<height>-hand-fit-<date>` plus `idSuffix`, so a notch and a hole fit of one day differ.
private func handFitProfile(
  contour: [Point<PanelPixels>], cutout: Cutout?, idSuffix: String, version: String, key: ProfileKey,
  fingerprint: Fingerprint,
  date: String, contributor: String, outline: ScreenOutline.Source? = nil, panel: PanelConstruction? = nil
) throws -> Profile {
  var measurements = [Measurement(method: .handFit, version: version, date: date, contributor: contributor)]
  if let outline {
    measurements.append(
      Measurement(
        method: .macosBezelPath, version: outlineReadVersion, date: date, contributor: contributor,
        osBuild: outline.osBuild, scale: (outline.scale * 1000).rounded() / 1000, fits: outline.fits))
  }
  return try Profile(
    id: "\(key.modelIdentifier)-\(key.panelWidth)x\(key.panelHeight)-hand-fit-\(date)\(idSuffix)", key: key,
    fingerprint: fingerprint,
    contour: contour.map { ContourVertex(x: thousandths($0.x), y: thousandths($0.y), sigma: nil) }, status: .seed,
    scope: .device,
    measurements: measurements, cutout: cutout, panel: panel
  ).sealed()
}

extension Profile {
  /// This seed with its screen corners replaced by `corners`, and nothing of the notch changed: the contour, status,
  /// scope, fingerprint, id, and the measurements it had are kept, and one `hand-fit` measurement of version
  /// `screenCornersFitVersion` dates the corners (one an earlier save of the corners alone added is replaced). The
  /// panel's technology and subpixel layout are kept; nil `corners` states none.
  ///
  /// - Parameters:
  ///   - corners: the corners the person set, or nil for none stated.
  ///   - date: YYYY-MM-DD.
  ///   - contributor: the contributor's handle.
  public func savingScreenCorners(_ corners: PanelCorners?, date: String, contributor: String) throws -> Profile {
    var panel = self.panel ?? PanelConstruction()
    panel.corners = corners
    let stated = panel.technology != nil || panel.subpixelLayout != nil || panel.corners != nil
    var measurements = self.measurements.filter { !$0.isScreenCornersSave }
    measurements.append(
      Measurement(method: .handFit, version: screenCornersFitVersion, date: date, contributor: contributor))
    return try Profile(
      id: id, key: key, fingerprint: fingerprint, contour: contour, coverage: coverage, status: status, scope: scope,
      error: error, parallax: parallax, measurements: measurements, evidenceDigest: evidenceDigest,
      observer: observer, alignment: alignment, instrumentVerification: instrumentVerification, cutout: cutout,
      panel: stated ? panel : nil
    ).sealed()
  }
}

extension NotchedCore.Measurement {
  /// Whether a save of the screen corners alone added it.
  var isScreenCornersSave: Bool { method == .handFit && version == screenCornersFitVersion }
}

/// Whether `handle` is a valid contributor handle: letters, digits, `-` and `_`, starting with a letter or digit, at
/// most 39 characters.
public func isValidHandle(_ handle: String) -> Bool {
  handle.range(of: #"^[A-Za-z0-9][A-Za-z0-9_-]{0,38}$"#, options: .regularExpression) != nil
}

/// A contributor handle made from the Mac's model identifier and nothing else: the identifier in lower case, each run of
/// characters other than `a`-`z` and `0`-`9` as one `-`, then `-` and four letters or digits drawn from `generator`,
/// such as `mac17-2-k4f7` for `Mac17,2`. With no identifier, or one with no letter or digit, it starts with `mac`. A
/// `-` at either end of the identifier's part is dropped and that part is cut to 34 characters, so the handle is
/// always valid (`isValidHandle`). It never reads the name of a person, an account, a computer or a folder.
public func madeHandle(modelIdentifier: String?, using generator: inout some RandomNumberGenerator) -> String {
  let allowed = Array("abcdefghijklmnopqrstuvwxyz0123456789")
  var prefix = ""
  for character in (modelIdentifier ?? "").lowercased() {
    if allowed.contains(character) {
      prefix.append(character)
    } else if !prefix.hasSuffix("-") {
      prefix.append("-")
    }
  }
  prefix = String(prefix.trimmingCharacters(in: CharacterSet(charactersIn: "-")).prefix(34))
  prefix = prefix.trimmingCharacters(in: CharacterSet(charactersIn: "-"))
  let suffix = String((0..<4).map { _ in allowed[Int.random(in: 0..<allowed.count, using: &generator)] })
  return "\(prefix.isEmpty ? "mac" : prefix)-\(suffix)"
}

func thousandths(_ v: Double) -> Double { (v * 1000).rounded() / 1000 }
