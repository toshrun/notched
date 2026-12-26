// ScreenShape on macOS: a shape for any NSScreen, the built-in display and its changes, CGPath, CAShapeLayer, SwiftUI,
// and screenshots.
#if canImport(AppKit)
  import AppKit
  import NotchedCore
  import NotchedDesign
  import NotchedMac
  import NotchedProfiles
  import QuartzCore
  import SwiftUI

  extension ScreenShape {
    /// The shape of `screen`, from the profiles published with Notched and, with `allowSeed`, the seeds of Notched
    /// Measure and NotchFit (`trust` is then `seed`). A screen with no cut-out, such as an external display, has
    /// `cutout == .none`.
    @MainActor
    public init(for screen: NSScreen, allowSeed: Bool = SeedsFolder.answersByDefault) {
      let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
      if let facts = activeDisplayFacts().first(where: { $0.displayID == number?.uint32Value }) {
        self.init(facts: facts, allowSeed: allowSeed)
      } else {
        let scale = screen.backingScaleFactor
        let width = Int((screen.frame.width * scale).rounded())
        let height = Int((screen.frame.height * scale).rounded())
        let geometry = DisplayGeometry(
          panelWidth: width, panelHeight: height, framebufferWidth: width, framebufferHeight: height,
          pointWidth: screen.frame.width, pointHeight: screen.frame.height,
          globalOrigin: Point(x: screen.frame.minX, y: screen.frame.minY))
        self.init(
          key: ProfileKey(
            modelIdentifier: "", panelWidth: width, panelHeight: height, displayVendor: 0, displayProduct: 0),
          geometry: geometry, reportedNotch: nil, profiles: [], allowSeed: allowSeed)
      }
    }

    @MainActor
    init(facts: DisplayFacts, allowSeed: Bool) {
      self.init(
        facts: facts, allowSeed: allowSeed, seeds: allowSeed ? currentNotchSeeds() : [], published: BundledProfiles.all)
    }

    /// The shape from `seeds` and `published` as given: a published profile at `seed` or better wins over a seed.
    init(facts: DisplayFacts, allowSeed: Bool, seeds: [Profile], published: [Profile]) {
      self.init(
        key: facts.key, geometry: facts.geometry, reportedNotch: facts.fingerprint.reportedNotch,
        profiles: addingSeeds(seeds, to: published), allowSeed: allowSeed)
    }

    /// The shape of the built-in display, seeds allowed; nil only when no built-in display is active.
    @MainActor
    public static var builtIn: ScreenShape? {
      activeDisplayFacts().first(where: \.isBuiltIn).map { ScreenShape(facts: $0, allowSeed: true) }
    }

    /// The built-in display's shape now, again after every change to the screens (a mode change, a display connected
    /// or disconnected), even when it is equal, and again after a change to the seeds folder when the answer differs
    /// from the last one sent. A seed file that does not parse holds the answer up to 1 s, so a seed still being
    /// written is not sent half made. A file rewritten in place under the same name, not by rename, is not seen. The
    /// watch ends when the task reading the stream ends or is cancelled. Nothing is sent while no built-in display is
    /// active.
    @MainActor
    public static var changes: AsyncStream<ScreenShape> {
      changes(seedsFolder: defaultSeedsFolder(), notifications: .default) { seeds in
        activeDisplayFacts().first(where: \.isBuiltIn).map {
          ScreenShape(facts: $0, allowSeed: true, seeds: seeds, published: BundledProfiles.all)
        }
      }
    }

    /// `changes` with the seeds folder, the notification center that posts screen changes, and the shape for a list
    /// of seeds given: nil when there is no shape to send.
    @MainActor
    static func changes(
      seedsFolder: URL, notifications: NotificationCenter, shape: @escaping @MainActor ([Profile]) -> ScreenShape?
    ) -> AsyncStream<ScreenShape> {
      AsyncStream { continuation in
        let start = SeedsFolder.read(seedsFolder)
        let sender = ShapeSender(shape: shape, continuation: continuation, seeds: start.seeds)
        let queue = DispatchQueue(label: "Notched.ScreenShape.changes")
        let reader = SeedsFolderReader(folder: seedsFolder, queue: queue, accepted: start) { read in
          DispatchQueue.main.async { MainActor.assumeIsolated { sender.accept(read.seeds) } }
        }
        let watch = SeedsFolderWatch(folder: seedsFolder, queue: queue) { reader.folderChanged() }
        let observer = ObserverToken(
          notifications.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
          ) { _ in
            MainActor.assumeIsolated { sender.screenChanged() }
          })
        continuation.onTermination = { _ in
          watch.cancel()
          reader.end()
          notifications.removeObserver(observer.token)
          DispatchQueue.main.async { MainActor.assumeIsolated { sender.end() } }
        }
      }
    }

    /// The outline grown by `outset` points, in points from the screen's top-left, y down; empty with no cut-out, or
    /// when the offset cannot be made (such as shrinking past the outline).
    public func notchPath(outset: CGFloat = 0) -> CGPath {
      cgPath(outlinePath(outset: Double(outset)))
    }

    /// The visible area as a path in points, from the screen's top-left, y down: `visibleOutline()` as a `CGPath`. Fill
    /// it with the nonzero rule.
    public func visiblePath() -> CGPath {
      cgPath(visibleDesignPath())
    }

    /// The band between the outline grown by `inner` and by `outer` points (inner < outer): a stroke around the
    /// cut-out. Fill it with the nonzero rule. Empty with no cut-out, or when the distances are out of range.
    public func notchRing(inner: CGFloat, outer: CGFloat) -> CGPath {
      cgPath(ringPath(inner: Double(inner), outer: Double(outer)))
    }

    /// A layer the size of the screen in points, geometry flipped so its coordinates match `notchPath`, filled black
    /// with `notchPath(outset:)`: a mask or an overlay.
    public func cutoutLayer(outset: CGFloat = 0) -> CAShapeLayer {
      let layer = CAShapeLayer()
      layer.frame = CGRect(origin: .zero, size: size)
      layer.isGeometryFlipped = true
      layer.path = notchPath(outset: outset)
      layer.fillColor = CGColor(gray: 0, alpha: 1)
      return layer
    }

    /// `coverageAlpha(width:height:)` as an 8-bit greyscale image of `pixelSize` (255 = hidden).
    public func coverage(for pixelSize: CGSize) -> CGImage {
      let width = max(1, Int(pixelSize.width.rounded()))
      let height = max(1, Int(pixelSize.height.rounded()))
      let bytes = coverageAlpha(width: width, height: height)
      let provider = CGDataProvider(data: Data(bytes) as CFData)!
      return CGImage(
        width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
        space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.none.rawValue),
        provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
    }

    /// `screenshot`, a capture of the whole screen, with the cut-out drawn in black over it at its own pixel size;
    /// unchanged with no cut-out.
    public func applied(to screenshot: CGImage) -> CGImage {
      guard cutout != .none else { return screenshot }
      let width = screenshot.width
      let height = screenshot.height
      let space = screenshot.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
      guard
        let context = CGContext(
          data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
          space: space.model == .rgb ? space : CGColorSpace(name: CGColorSpace.sRGB)!,
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
      else { return screenshot }
      let all = CGRect(x: 0, y: 0, width: width, height: height)
      context.draw(screenshot, in: all)
      context.clip(to: all, mask: coverage(for: CGSize(width: width, height: height)))
      context.setFillColor(CGColor(gray: 0, alpha: 1))
      context.fill(all)
      return context.makeImage() ?? screenshot
    }

    /// The outline as a SwiftUI shape, scaled from the screen's size to the frame it is drawn in.
    public var swiftUIShape: some Shape { ScreenNotchShape(path: notchPath(), size: size) }
  }

  /// `notchPath()` scaled from the screen's size in points to the rectangle it is drawn in.
  struct ScreenNotchShape: Shape {
    nonisolated(unsafe) let path: CGPath
    let size: CGSize

    func path(in rect: CGRect) -> Path {
      guard size.width > 0, size.height > 0 else { return Path() }
      let t = CGAffineTransform(translationX: rect.minX, y: rect.minY)
        .scaledBy(x: rect.width / size.width, y: rect.height / size.height)
      return Path(path).applying(t)
    }
  }

  private final class ObserverToken: @unchecked Sendable {
    let token: NSObjectProtocol
    init(_ token: NSObjectProtocol) { self.token = token }
  }

  private func cgPath(_ path: DesignPath<DisplayPoints>?) -> CGPath {
    let out = CGMutablePath()
    for element in path?.elements ?? [] {
      switch element {
      case .move(let p): out.move(to: CGPoint(x: p.x, y: p.y))
      case .line(let p): out.addLine(to: CGPoint(x: p.x, y: p.y))
      case .cubic(let a, let b, let p):
        out.addCurve(
          to: CGPoint(x: p.x, y: p.y), control1: CGPoint(x: a.x, y: a.y), control2: CGPoint(x: b.x, y: b.y))
      case .close: out.closeSubpath()
      }
    }
    return out
  }

  /// The current notch seeds of Notched Measure and NotchFit, as `Notch.currentSeeds(in: Notch.seedsFolder)` reads them.
  private func currentNotchSeeds() -> [Profile] {
    SeedsFolder.read(defaultSeedsFolder()).seeds
  }

  /// The seeds folder under this user's Application Support, moved from its legacy place first when only that exists.
  private func defaultSeedsFolder() -> URL {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    _ = try? SeedsFolder.migrate(applicationSupport: support)
    return SeedsFolder.url(applicationSupport: support)
  }

  /// What `ScreenShape.changes` has sent, and the seeds it last accepted, on the main actor.
  @MainActor
  private final class ShapeSender {
    private let shape: @MainActor ([Profile]) -> ScreenShape?
    private let continuation: AsyncStream<ScreenShape>.Continuation
    private var seeds: [Profile]
    private var lastSent: ScreenShape?
    private var ended = false

    /// Sends the shape for `seeds`, the folder's as it is at the start.
    init(
      shape: @escaping @MainActor ([Profile]) -> ScreenShape?, continuation: AsyncStream<ScreenShape>.Continuation,
      seeds: [Profile]
    ) {
      self.shape = shape
      self.continuation = continuation
      self.seeds = seeds
      send(shape(seeds), evenWhenEqual: true)
    }

    /// Sends the shape for the seeds folder's new `seeds` when it differs from the last one sent.
    func accept(_ seeds: [Profile]) {
      guard !ended else { return }
      self.seeds = seeds
      send(shape(seeds), evenWhenEqual: false)
    }

    /// Sends the shape for the seeds last accepted, even when it equals the last one sent: the screens changed.
    func screenChanged() {
      guard !ended else { return }
      send(shape(seeds), evenWhenEqual: true)
    }

    func end() { ended = true }

    private func send(_ shape: ScreenShape?, evenWhenEqual: Bool) {
      guard let shape, evenWhenEqual || shape != lastSent else { return }
      lastSent = shape
      continuation.yield(shape)
    }
  }

  /// Reads the seeds folder on `queue` after it changes and passes each read it accepts to `accept`. A change is read
  /// 100 ms later, so a burst of changes is read once. A read that skips a file the last accepted read did not is held,
  /// and read again every 250 ms until the file parses or 1 s has passed, then accepted as it is, so a seed still
  /// being written is not taken half made. All state lives on `queue`.
  private final class SeedsFolderReader: @unchecked Sendable {
    private let folder: URL
    private let queue: DispatchQueue
    private let accept: @Sendable (SeedsFolder.Read) -> Void
    private var accepted: SeedsFolder.Read
    private var holdEnds: DispatchTime?
    private var pending: DispatchWorkItem?
    private var ended = false

    init(
      folder: URL, queue: DispatchQueue, accepted: SeedsFolder.Read,
      accept: @escaping @Sendable (SeedsFolder.Read) -> Void
    ) {
      self.folder = folder
      self.queue = queue
      self.accepted = accepted
      self.accept = accept
    }

    /// Called on `queue` when the folder changed.
    func folderChanged() {
      read(after: 0.1)
    }

    /// Stops reading: nothing is passed on after it.
    func end() {
      queue.async {
        self.ended = true
        self.pending?.cancel()
        self.pending = nil
      }
    }

    private func read(after seconds: Double) {
      guard !ended else { return }
      pending?.cancel()
      let item = DispatchWorkItem { [weak self] in self?.read() }
      pending = item
      queue.asyncAfter(deadline: .now() + seconds, execute: item)
    }

    private func read() {
      pending = nil
      guard !ended else { return }
      let read = SeedsFolder.read(folder)
      if !Set(read.skipped).isSubset(of: accepted.skipped) {
        let now = DispatchTime.now()
        let ends = holdEnds ?? now + 1
        holdEnds = ends
        if now < ends {
          self.read(after: 0.25)
          return
        }
      }
      holdEnds = nil
      accepted = read
      accept(read)
    }
  }
#endif
