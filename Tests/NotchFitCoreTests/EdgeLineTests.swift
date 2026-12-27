// The edge line: pixel-exact against vectors/edge-line-1, and the properties that make it a line to judge by: one pixel
// thick, continuous, deterministic, and quick enough for a full panel. With NOTCHED_WRITE_VECTORS=1 the vector files are written instead of compared
// (review the diff before keeping it).
import Foundation
import NotchFitCore
import NotchedCore
import Testing

#if canImport(Darwin)
  import Darwin
#elseif canImport(Glibc)
  import Glibc
#endif

private let writing = ProcessInfo.processInfo.environment["NOTCHED_WRITE_VECTORS"] == "1"
private let vectorDir = packageRoot.appendingPathComponent("vectors")

/// The CPU time the calling thread has used, in seconds: unlike the wall clock, other suites running in parallel on a
/// loaded machine do not add to it. The edge line spawns no work of its own, so its cost is all on the calling thread.
private func threadCPUSeconds() -> Double {
  var ts = timespec()
  #if canImport(Glibc)
    clock_gettime(clockid_t(CLOCK_THREAD_CPUTIME_ID), &ts)
  #else
    clock_gettime(CLOCK_THREAD_CPUTIME_ID, &ts)
  #endif
  return Double(ts.tv_sec) + Double(ts.tv_nsec) / 1e9
}

/// Whether this is a release build: timing is judged only there.
#if DEBUG
  private let isRelease = false
#else
  private let isRelease = true
#endif

private func loadProfile(_ path: String) throws -> Profile {
  let bytes = try Data(contentsOf: vectorDir.appendingPathComponent(path))
  return try #require(try validateProfile(bytes: [UInt8](bytes)).profile)
}

private func native(_ profile: Profile) -> DisplayMode {
  DisplayMode(width: profile.key.panelWidth, height: profile.key.panelHeight)
}

private func crisp(_ path: String) throws -> EdgeLineImage {
  let profile = try loadProfile(path)
  return try edgeLine(profile, mode: native(profile))
}

/// The image as a vector: its digest, and every row that holds the line as runs of hexadecimal alpha bytes.
private func vector(_ image: EdgeLineImage, source: String) -> JSONValue {
  var rows: [JSONValue] = []
  var lit = 0
  for y in 0..<image.height {
    var row: [JSONValue] = [.integer(y)]
    var x = 0
    while x < image.width {
      guard image.value(x: x, y: y) != 0 else {
        x += 1
        continue
      }
      var hex = ""
      let start = x
      while x < image.width, image.value(x: x, y: y) != 0 {
        hex += String(format: "%02x", image.value(x: x, y: y))
        lit += 1
        x += 1
      }
      row += [.integer(start), .string(hex)]
    }
    if row.count > 1 { rows.append(.array(row)) }
  }
  let segments: [JSONValue] = image.segments.map {
    .object([
      "name": $0.name.map { .string($0.rawValue) } ?? .null, "label": .string($0.label), "loop": .integer($0.loop),
      "from": .integer($0.range.lowerBound), "to": .integer($0.range.upperBound), "unmeasured": .bool($0.unmeasured),
    ])
  }
  return .object([
    "description": .string(
      "The crisp edge line of \(source): alpha per pixel, 0 to 255. rows lists each row that holds the line as [y, x, hex, x, hex, ...], one run of 2-hex-digit alpha bytes per x; every other pixel is 0. alphaSHA256 covers all width x height bytes, row by row from the top."
    ),
    "profile": .string(source), "profileDigest": .string(image.profileDigest),
    "style": .string(image.style.rawValue), "width": .integer(image.width), "height": .integer(image.height),
    "lit": .integer(lit), "alphaSHA256": .string(SHA256.hash(image.alpha).hex),
    "outlineVertices": .integer(image.outline.count),
    "segments": .array(segments), "rows": .array(rows),
  ])
}

private let references: [(file: String, source: String)] = [
  ("edge-line-1/synthetic-notch.json", "profile-synthetic-seed.json"),
  ("edge-line-1/synthetic-hole.json", "schema-0.4/profile-synthetic-hole.json"),
  ("edge-line-1/synthetic-corners.json", "schema-0.5/profile-synthetic-corners.json"),
  ("edge-line-1/synthetic-open-corners.json", "schema-0.7/profile-synthetic-open-corners.json"),
]

/// The names the line holds, in the order `EdgeSegmentName` declares them, leaving out unmeasured corners.
private func namedSegments(of image: EdgeLineImage) -> [EdgeSegmentName] {
  let present = Set(image.segments.filter { !$0.unmeasured }.compactMap(\.name))
  return EdgeSegmentName.allCases.filter(present.contains)
}

/// The alpha sum of the pixels in a box, in units of one fully covered pixel.
private func sum(_ image: EdgeLineImage, x: Range<Int>, y: Range<Int>) -> Double {
  var total = 0
  for yy in y { for xx in x { total += Int(image.value(x: xx, y: yy)) } }
  return Double(total) / 255
}

/// The number of 8-connected groups of lit pixels.
private func components(_ image: EdgeLineImage, atLeast level: UInt8 = 1) -> Int {
  var seen = Set<Int>()
  var count = 0
  for start in image.alpha.indices where image.alpha[start] >= level && !seen.contains(start) {
    count += 1
    var stack = [start]
    seen.insert(start)
    while let i = stack.popLast() {
      let x = i % image.width
      let y = i / image.width
      for dy in -1...1 {
        for dx in -1...1 {
          let nx = x + dx
          let ny = y + dy
          guard nx >= 0, nx < image.width, ny >= 0, ny < image.height else { continue }
          let j = ny * image.width + nx
          if image.alpha[j] >= level && !seen.contains(j) {
            seen.insert(j)
            stack.append(j)
          }
        }
      }
    }
  }
  return count
}

@Suite struct EdgeLineTests {
  @Test(arguments: references)
  func matchesItsVector(reference: (file: String, source: String)) throws {
    let image = try crisp(reference.source)
    let bytes = try vector(image, source: reference.source).canonicalPretty()
    let url = vectorDir.appendingPathComponent(reference.file)
    if writing {
      try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(bytes).write(to: url)
      return
    }
    let stored = try #require(FileManager.default.contents(atPath: url.path), "missing \(reference.file)")
    #expect([UInt8](stored) == bytes, "\(reference.file) differs from this implementation")
  }

  @Test func vectorsHoldPartlyCoveredPixels() throws {
    for reference in references {
      let image = try crisp(reference.source)
      let partial = image.alpha.filter { $0 != 0 && $0 != 255 }.count
      #expect(partial > 0, "\(reference.source) has only fully covered pixels")
    }
  }

  @Test func deterministic() throws {
    let profile = try loadProfile("schema-0.5/profile-synthetic-corners.json")
    let a = try edgeLine(profile, mode: native(profile))
    let b = try edgeLine(profile, mode: native(profile))
    #expect(a.alpha == b.alpha)
    #expect(a == b)
    let g = try edgeLineGlow(profile, mode: native(profile))
    let gAgain = try edgeLineGlow(profile, mode: native(profile))
    #expect(g.alpha == gAgain.alpha)
  }

  @Test func straightEdgesAreOnePixelThick() throws {
    let image = try crisp("profile-synthetic-seed.json")
    // top edge, left of the notch and right of it: the row 0 pixels, nothing under them
    for x in stride(from: 10, to: 1320, by: 37) { #expect(abs(sum(image, x: x..<x + 1, y: 0..<40) - 1) < 0.01) }
    for x in stride(from: 1710, to: 3010, by: 37) { #expect(abs(sum(image, x: x..<x + 1, y: 0..<40) - 1) < 0.01) }
    // left, right, and bottom edges
    for y in stride(from: 10, to: 1950, by: 41) {
      #expect(abs(sum(image, x: 0..<40, y: y..<y + 1) - 1) < 0.01)
      #expect(abs(sum(image, x: 2984..<3024, y: y..<y + 1) - 1) < 0.01)
    }
    for x in stride(from: 10, to: 3010, by: 43) { #expect(abs(sum(image, x: x..<x + 1, y: 1924..<1964) - 1) < 0.01) }
    // the notch's two sides and its bottom, off the corners
    for y in stride(from: 2, to: 40, by: 3) {
      #expect(abs(sum(image, x: 1310..<1345, y: y..<y + 1) - 1) < 0.01)
      #expect(abs(sum(image, x: 1680..<1715, y: y..<y + 1) - 1) < 0.01)
    }
    for x in stride(from: 1370, to: 1650, by: 13) { #expect(abs(sum(image, x: x..<x + 1, y: 50..<80) - 1) < 0.01) }
  }

  @Test func holeAndCornerAreOnePixelThick() throws {
    let hole = try crisp("schema-0.4/profile-synthetic-hole.json")
    // the circle of radius 12 at (1512, 40): the line is the ring from radius 12 to 13, area 25π
    let ring = sum(hole, x: 1490..<1540, y: 10..<70)
    #expect(abs(ring - 25 * Double.pi) < 0.2)
    // no lit pixel in the hole's own pixel interior, or past one pixel and a diagonal beyond the ring
    for y in 10..<70 {
      for x in 1490..<1540 where hole.value(x: x, y: y) != 0 {
        let r = ((Double(x) + 0.5 - 1512) * (Double(x) + 0.5 - 1512) + (Double(y) + 0.5 - 40) * (Double(y) + 0.5 - 40))
          .squareRoot()
        #expect(r > 12 - 0.71 && r < 13 + 0.71)
      }
    }
    // the top-left corner, a quarter circle of radius 40 about (40, 40): its line is the ring of radius 39 to 40
    let corners = try crisp("schema-0.5/profile-synthetic-corners.json")
    let arc = sum(corners, x: 0..<40, y: 0..<40)
    #expect(abs(arc - Double.pi / 4 * (1600 - 1521)) < 0.2)
    for y in 0..<40 {
      for x in 0..<40 where corners.value(x: x, y: y) != 0 {
        let r = ((Double(x) + 0.5 - 40) * (Double(x) + 0.5 - 40) + (Double(y) + 0.5 - 40) * (Double(y) + 0.5 - 40))
          .squareRoot()
        #expect(r > 39 - 0.71 && r < 40 + 0.71)
      }
    }
  }

  @Test func lineIsContinuous() throws {
    // one loop for a notch, so one group of pixels, whole at any threshold up to a quarter; two for a hole
    for path in ["profile-synthetic-seed.json", "schema-0.5/profile-synthetic-corners.json"] {
      let image = try crisp(path)
      #expect(components(image) == 1, "\(path)")
      #expect(components(image, atLeast: 64) == 1, "\(path)")
    }
    let hole = try crisp("schema-0.4/profile-synthetic-hole.json")
    #expect(components(hole) == 2)
    #expect(components(hole, atLeast: 64) == 2)
  }

  @Test func shoulderJoinHasNoStepOrGap() throws {
    // a notch with round lower corners and shoulders that flare into the top edge
    let profile = try fit(corner: 20, shoulder: 12).profile(
      key: testKey, fingerprint: testFingerprint, date: "2026-01-01", contributor: "tester")
    let image = try edgeLine(profile, mode: native(profile))
    #expect(components(image) == 1)
    #expect(components(image, atLeast: 64) == 1)
    let problems = bandProblems(image)
    #expect(problems.gaps == 0, "\(problems.gaps) places on the outline without a line beside it")
    #expect(problems.strays == 0, "\(problems.strays) lit pixels more than a pixel from the outline")
  }

  @Test func lineHugsTheOutlineEverywhere() throws {
    for path in references.map(\.source) {
      let problems = bandProblems(try crisp(path))
      #expect(problems.gaps == 0, "\(path): \(problems.gaps) gaps")
      #expect(problems.strays == 0, "\(path): \(problems.strays) strays")
    }
  }

  /// The area of pixel (x, y) inside the visible region: the border loop's coverage less each hole's.
  private func visibleCoverage(_ image: EdgeLineImage, x: Int, y: Int) -> Double {
    guard x >= 0, x < image.width, y >= 0, y < image.height else { return 0 }
    let pixel = PixelRect(x: x, y: y, width: 1, height: 1)
    var area = 0.0
    for (k, loop) in image.loops.enumerated() {
      let covered = rasterize(Array(image.outline[loop].dropLast()), bounds: pixel)[0]
      area += k == 0 ? covered : -covered
    }
    return area
  }

  /// Gaps: the midpoint of an outline segment moved half a pixel into the visible side (the right of the tracing) lies
  /// in a pixel the line must light, at alpha 60 or at the pixel's whole visible area when that is less. Strays: a lit pixel whose centre is more than a pixel and a diagonal's half from
  /// the outline, which a line more than one pixel thick would have.
  private func bandProblems(_ image: EdgeLineImage) -> (gaps: Int, strays: Int) {
    var gaps = 0
    var segments: [(Point<PanelPixels>, Point<PanelPixels>)] = []
    for loop in image.loops {
      let v = Array(image.outline[loop].dropLast())
      for i in v.indices { segments.append((v[i], v[(i + 1) % v.count])) }
      // the direction of the outline over about 3 px either side, which a row-by-row staircase does not follow
      func far(_ i: Int, _ step: Int) -> Point<PanelPixels> {
        var j = i
        var walked = 0.0
        while walked < 3 {
          let k = (j + step + v.count) % v.count
          walked += v[j].distance(to: v[k])
          j = k
          if j == i { break }
        }
        return v[j]
      }
      for i in v.indices {
        let before = far(i, -1)
        let after = far(i, 1)
        let dx = after.x - before.x
        let dy = after.y - before.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 1e-9 else { continue }
        var points = [v[i]]
        let next = v[(i + 1) % v.count]
        if v[i].distance(to: next) > 1 { points.append(Point(x: (v[i].x + next.x) / 2, y: (v[i].y + next.y) / 2)) }
        for p in points {
          let x = Int((p.x - 0.5 * dy / length).rounded(.down))
          let y = Int((p.y + 0.5 * dx / length).rounded(.down))
          let lit = image.value(x: x, y: y)
          // a pixel the visible region barely reaches, as where a cut-out meets the top edge at a tangent, is all line
          // and lit by its area: a gap only when it holds less than that area
          if lit < 60 && Double(lit) / 255 < visibleCoverage(image, x: x, y: y) - 1.5 / 255 { gaps += 1 }
        }
      }
    }
    var strays = 0
    var near: [Int: [Int]] = [:]
    for (i, s) in segments.enumerated() {
      for cx in Int(min(s.0.x, s.1.x)) / 8 - 1...Int(max(s.0.x, s.1.x)) / 8 + 1 {
        for cy in Int(min(s.0.y, s.1.y)) / 8 - 1...Int(max(s.0.y, s.1.y)) / 8 + 1 {
          near[cx * 100_000 + cy, default: []].append(i)
        }
      }
    }
    for i in image.alpha.indices where image.alpha[i] != 0 {
      let px = Double(i % image.width) + 0.5
      let py = Double(i / image.width) + 0.5
      var best = Double.infinity
      for j in near[Int(px) / 8 * 100_000 + Int(py) / 8] ?? [] {
        let (a, b) = segments[j]
        let abx = b.x - a.x
        let aby = b.y - a.y
        let l2 = abx * abx + aby * aby
        let t = l2 > 0 ? max(0, min(1, ((px - a.x) * abx + (py - a.y) * aby) / l2)) : 0
        let d = ((px - a.x - t * abx) * (px - a.x - t * abx) + (py - a.y - t * aby) * (py - a.y - t * aby))
          .squareRoot()
        best = min(best, d)
      }
      if best > 1 + 0.7072 { strays += 1 }
    }
    return (gaps, strays)
  }

  @Test func unmeasuredCornerIsFlagged() throws {
    // top corners circular 40 px, bottom-left stated square, bottom-right left out
    let open = try crisp("schema-0.7/profile-synthetic-open-corners.json")
    #expect(open.unmeasuredCorners == [.bottomRight])
    let flagged = open.segments.filter(\.unmeasured)
    try #require(flagged.count == 1)
    #expect(flagged[0].name == .cornerBottomRight)
    #expect(flagged[0].label == "corner-bottom-right")
    #expect(flagged[0].range.count == 1)
    #expect(open.outline[flagged[0].range.lowerBound] == Point(x: 3024, y: 1964))
    // a square corner the profile states is named and drawn square, and not flagged
    let square = try #require(open.segments.first { $0.name == .cornerBottomLeft })
    #expect(!square.unmeasured)
    #expect(square.range.count == 1)
    #expect(open.outline[square.range.lowerBound] == Point(x: 0, y: 1964))
    for name in [EdgeSegmentName.cornerTopLeft, .cornerTopRight] {
      let segment = try #require(open.segments.first { $0.name == name })
      #expect(!segment.unmeasured)
      #expect(segment.range.count > 100)
    }
    // all four stated: none flagged
    #expect(try crisp("schema-0.5/profile-synthetic-corners.json").unmeasuredCorners.isEmpty)
    // a profile with no `corners` leaves all four unmeasured
    let seed = try crisp("profile-synthetic-seed.json")
    #expect(seed.unmeasuredCorners == [.topLeft, .topRight, .bottomRight, .bottomLeft])
  }

  @Test func segmentsNameTheOutline() throws {
    let image = try crisp("profile-synthetic-seed.json")
    let names = image.segments.map(\.name)
    #expect(names.filter { $0 == .topEdge }.count == 2)
    for name in [EdgeSegmentName.cutoutSideLeft, .cutoutBottom, .cutoutSideRight] {
      #expect(names.contains(name))
    }
    for segment in image.segments {
      #expect(image.loops[segment.loop].contains(segment.range.lowerBound))
      #expect(image.loops[segment.loop].contains(segment.range.upperBound))
      #expect(segment.bounds.width > 0 && segment.bounds.height > 0)
    }
    // the cut-out's stretches run left to right, each starting where the one before ended
    let cutout = image.segments.filter { [.cutoutSideLeft, .cutoutBottom, .cutoutSideRight].contains($0.name) }
    #expect(cutout.count == 3)
    #expect(cutout[0].name == .cutoutSideLeft && cutout[2].name == .cutoutSideRight)
    for (a, b) in zip(cutout, cutout.dropFirst()) { #expect(a.range.upperBound == b.range.lowerBound) }
    let hole = try crisp("schema-0.4/profile-synthetic-hole.json")
    #expect(hole.segments.last?.label == "hole" && hole.segments.last?.name == .cutoutRing)
    #expect(hole.loops.count == 2)
  }

  @Test func glowIsNotForJudging() throws {
    let profile = try loadProfile("schema-0.5/profile-synthetic-corners.json")
    let sharp = try edgeLine(profile, mode: native(profile))
    let soft = try edgeLineGlow(profile, mode: native(profile))
    #expect(sharp.forJudging && sharp.style == .crisp)
    #expect(!soft.forJudging && soft.style == .glow)
    #expect(soft.segments == sharp.segments && soft.outline == sharp.outline)
    for i in sharp.alpha.indices { #expect(soft.alpha[i] >= sharp.alpha[i]) }
    let litSharp = sharp.alpha.filter { $0 != 0 }.count
    let litSoft = soft.alpha.filter { $0 != 0 }.count
    #expect(litSoft > 4 * litSharp)
    // the falloff: full on the top edge's row, then down, then gone
    let column = (0..<6).map { soft.value(x: 500, y: $0) }
    #expect(column[0] == 255)
    #expect(column[1] < column[0] && column[2] < column[1] && column[3] < column[2] && column[4] < column[3])
    #expect(column[5] == 0)
  }

  @Test func scaledModeIsRefusedByName() throws {
    let profile = try loadProfile("profile-synthetic-seed.json")
    let scaled = DisplayMode(width: 1512, height: 982)
    let problem = try #require(edgeLineModeProblem(for: scaled, profile: profile))
    #expect(problem.mode == scaled && problem.native == native(profile) && problem.refusesJudging)
    #expect(problem.message.contains("1512x982") && problem.message.contains("3024x1964"))
    #expect(edgeLineModeProblem(for: native(profile), profile: profile) == nil)
    for render in [edgeLine, edgeLineGlow] {
      do {
        _ = try render(profile, scaled)
        Issue.record("a scaled mode was rendered")
      } catch let e as NotchedError {
        #expect(e.code == .usage)
        #expect(e.message.contains("1512x982"))
      }
    }
  }

  @Test func headerNamesTheProfile() throws {
    let profile = try loadProfile("profile-synthetic-seed.json")
    let header = edgeLineHeader(profile)
    #expect(header.contains(profile.id))
    #expect(header.contains("status seed, not authoritative"))
    let hex = String(profile.digest.dropFirst("sha256:".count))
    #expect(header.hasSuffix("digest " + hex.prefix(16)))
    #expect(edgeLineHeader(profile, digestCharacters: 64).hasSuffix(hex))
  }

  @Test func listedCoverageReplacesTheCutouts() throws {
    var profile = try loadProfile("profile-synthetic-seed.json")
    let derived = try edgeLine(profile, mode: native(profile))
    // the notch's bottom edge lies on the pixel boundary y = 64: the pixel below it is the line, at full alpha
    #expect(derived.value(x: 1500, y: 64) == 255)
    profile.coverage = [CoveragePixel(x: 1500, y: 64, value: 0.6, sigma: 0.05)]
    profile = try profile.sealed()
    let listed = try edgeLine(profile, mode: native(profile))
    #expect(listed.value(x: 1500, y: 64) == 102)
    #expect(listed.value(x: 1501, y: 64) == 255)
  }

  @Test func lineStaysOnePixelThickAtListedPixels() throws {
    // a listed cut-out coverage moves the edge within the pixel; the line across the edge keeps a sum of one
    for value in [0.3, 0.6, 0.9] {
      var profile = try loadProfile("profile-synthetic-seed.json")
      profile.coverage = (1450...1550).map { CoveragePixel(x: $0, y: 64, value: value, sigma: 0.05) }
      profile = try profile.sealed()
      let image = try edgeLine(profile, mode: native(profile))
      for x in stride(from: 1460, to: 1540, by: 7) {
        #expect(abs(sum(image, x: x..<x + 1, y: 56..<76) - 1) < 0.01, "value \(value), column \(x)")
      }
      #expect(abs(Int(image.value(x: 1500, y: 64)) - Int(((1 - value) * 255).rounded())) <= 1)
      #expect(abs(Int(image.value(x: 1500, y: 65)) - Int((value * 255).rounded())) <= 1)
    }
  }

  @Test func refusesAProfileWhoseDigestIsWrong() throws {
    var profile = try loadProfile("profile-synthetic-seed.json")
    profile.digest = "sha256:" + String(repeating: "0", count: 64)
    #expect(throws: NotchedError.self) { try edgeLine(profile, mode: native(profile)) }
  }

  @Test func aNotchContourOffTheTopEdgeIsAProfileErrorNotACrash() throws {
    var profile = try loadProfile("profile-synthetic-seed.json")
    profile.contour = profile.contour.map { ContourVertex(x: $0.x, y: $0.y + 3, sigma: $0.sigma) }
    profile = try profile.sealed()
    do {
      _ = try edgeLine(profile, mode: native(profile))
      Issue.record("a contour off the top edge was drawn")
    } catch let e as NotchedError {
      #expect(e.code == .profile && e.message.contains("top edge"), "\(e.message)")
    }
  }

  @Test func aHoleInTheTopEdgeIsOneNamedRing() throws {
    var profile = try loadProfile("profile-synthetic-seed.json")
    profile.schema = Profile.cutoutSchemaVersion
    profile.cutout = .hole(.topEdge)
    profile = try profile.sealed()
    let image = try edgeLine(profile, mode: native(profile))
    #expect(namedSegments(of: image) == [.topEdge, .cutoutRing])
    #expect(image.segments.filter { $0.name == .cutoutRing }.count == 1)
    #expect(image.segments.filter { $0.name == nil && $0.label == "cut-out" }.isEmpty)
  }

  @Test func aRegionTooSmallToInsetIsRefusedNotDrawnBlank() throws {
    var profile = try loadProfile("profile-synthetic-seed.json")
    profile.schema = Profile.cutoutSchemaVersion
    profile.cutout = .noOpening
    profile.contour = []
    profile.coverage = nil
    profile.key.panelWidth = 2
    profile.key.panelHeight = 2
    profile = try profile.sealed()
    do {
      _ = try edgeLine(profile, mode: native(profile))
      Issue.record("a blank picture was drawn")
    } catch let e as NotchedError {
      #expect(e.code == .profile && e.message.contains("moved 1 px inwards"), "\(e.message)")
    }
  }

  // MARK: one closed loop for every kind of cut-out

  /// A profile for each acceptance case, with the number of loops its outline has: the border, and a ring for a hole
  /// inside the panel.
  private static let continuityCases: [(path: String, loops: Int)] = [
    ("profile-synthetic-seed.json", 1),
    ("schema-0.5/profile-synthetic-island.json", 1),
    ("schema-0.4/profile-synthetic-hole.json", 2),
    ("schema-0.5/profile-synthetic-none.json", 1),
  ]

  @Test(arguments: continuityCases)
  func eachCutoutKindIsOneClosedBandPerLoop(path: String, loops: Int) throws {
    let profile = try loadProfile(path)
    let image = try edgeLine(profile, mode: native(profile))
    try expectOneClosedBandPerLoop(image, profile: profile, loops: loops, path)
  }

  @Test func aHandFitNotchWithShouldersIsOneClosedBand() throws {
    let profile = try fit(corner: 20, shoulder: 12).profile(
      key: testKey, fingerprint: testFingerprint, date: "2026-01-01", contributor: "tester")
    let image = try edgeLine(profile, mode: native(profile))
    try expectOneClosedBandPerLoop(image, profile: profile, loops: 1, "hand fit")
  }

  /// One 8-connected band per loop, whole at alpha 1 and at a quarter, hugging the outline with no gap and no stray
  /// pixel; one pixel thick across each straight edge away from the corners and the cut-out; and nothing lit where
  /// the cut-out hides a whole pixel.
  private func expectOneClosedBandPerLoop(
    _ image: EdgeLineImage, profile: Profile, loops: Int, _ what: String
  ) throws {
    #expect(image.loops.count == loops, "\(what)")
    #expect(components(image) == loops, "\(what)")
    #expect(components(image, atLeast: 64) == loops, "\(what)")
    let problems = bandProblems(image)
    #expect(problems.gaps == 0, "\(what): \(problems.gaps) gaps")
    #expect(problems.strays == 0, "\(what): \(problems.strays) strays")

    let w = image.width
    let h = image.height
    let xs = profile.polygon.map(\.x)
    let cutoutX = (xs.min() ?? 0) - 4..<(xs.max() ?? 0) + 4
    for x in stride(from: 100, to: w - 100, by: 37) where !cutoutX.contains(Double(x)) {
      #expect(abs(sum(image, x: x..<x + 1, y: 0..<40) - 1) < 0.01, "\(what): top edge, column \(x)")
    }
    for x in stride(from: 100, to: w - 100, by: 43) {
      #expect(abs(sum(image, x: x..<x + 1, y: h - 40..<h) - 1) < 0.01, "\(what): bottom edge, column \(x)")
    }
    for y in stride(from: 100, to: h - 100, by: 41) {
      #expect(abs(sum(image, x: 0..<40, y: y..<y + 1) - 1) < 0.01, "\(what): left edge, row \(y)")
      #expect(abs(sum(image, x: w - 40..<w, y: y..<y + 1) - 1) < 0.01, "\(what): right edge, row \(y)")
    }

    // the line is on the visible side: no pixel the cut-out hides whole is lit
    guard !profile.polygon.isEmpty else { return }
    let ys = profile.polygon.map(\.y)
    let box = PixelRect(
      x: Int(xs.min()!.rounded(.down)), y: Int(ys.min()!.rounded(.down)),
      width: Int(xs.max()!.rounded(.up)) - Int(xs.min()!.rounded(.down)),
      height: Int(ys.max()!.rounded(.up)) - Int(ys.min()!.rounded(.down)))
    let hidden = rasterize(profile.polygon, bounds: box)
    var hiddenLit = 0
    var hiddenWhole = 0
    for row in 0..<box.height {
      for column in 0..<box.width where hidden[row * box.width + column] > 1 - 1e-9 {
        hiddenWhole += 1
        if image.value(x: box.x + column, y: box.y + row) != 0 { hiddenLit += 1 }
      }
    }
    #expect(hiddenWhole > 0, "\(what): the cut-out hides no whole pixel")
    #expect(hiddenLit == 0, "\(what): \(hiddenLit) lit pixels the cut-out hides")
  }

  // MARK: speed

  @Test(.enabled(if: isRelease, "timed only in a release build"))
  func aLineOf3456By2234DrawsInUnderASecond() throws {
    var hand = HandFit(panelWidth: 3456, panelHeight: 2234, halfWidth: 184, depth: 64)
    hand.setCircularCorner(20)
    hand.setShoulder(12)
    let key = ProfileKey(
      modelIdentifier: "Mac16,7", panelWidth: 3456, panelHeight: 2234, displayVendor: 1552, displayProduct: 41052)
    var profile = try hand.profile(key: key, fingerprint: testFingerprint, date: "2026-01-01", contributor: "tester")
    profile.schema = Profile.cornersSchemaVersion
    profile.panel = PanelConstruction(
      technology: .miniLEDLCD,
      corners: PanelCorners(
        topLeft: .circular(radius: 40), topRight: .circular(radius: 40),
        bottomLeft: .superellipse(radius: 56, exponent: 4), bottomRight: .superellipse(radius: 56, exponent: 4)))
    profile = try profile.sealed()
    let mode = native(profile)
    var image = try edgeLine(profile, mode: mode)  // warm-up
    var best = Double.infinity
    for _ in 0..<3 {
      let start = threadCPUSeconds()
      image = try edgeLine(profile, mode: mode)
      best = min(best, threadCPUSeconds() - start)
    }
    #expect(best < 1, "best of 3: \(best) s of thread CPU time")
    #expect(image.width == 3456 && image.height == 2234)
    #expect(components(image) == 1)
  }
}
