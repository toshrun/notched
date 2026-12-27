// A watch on the seeds folder that works before the folder exists and follows it when it is deleted, moved, or made
// again: `ScreenShape.changes` reads the folder again when it calls back.
#if canImport(AppKit)
  import Foundation

  /// Calls `onChange` on `queue` when a file in `folder` is added, removed, or renamed, and when `folder` itself
  /// appears, is deleted, or is moved away. It watches the nearest folder that exists among `folder` and its parents,
  /// and moves the watch down as the missing folders are made. A file rewritten in place under the same name is not
  /// seen: only a change to the folder's list of names is. `cancel()` ends the watch and closes its file; nothing is
  /// called back after it. All state lives on `queue`.
  final class SeedsFolderWatch: @unchecked Sendable {
    private let folder: String
    private let queue: DispatchQueue
    private let onChange: @Sendable () -> Void
    private var source: DispatchSourceFileSystemObject?
    /// The path of the folder `source` watches; nil while nothing is watched.
    private var watched: String?
    private var cancelled = false

    init(folder: URL, queue: DispatchQueue, onChange: @escaping @Sendable () -> Void) {
      self.folder = folder.standardizedFileURL.path
      self.queue = queue
      self.onChange = onChange
      queue.async { self.arm() }
    }

    /// Ends the watch: its file is closed on `queue`, and no callback follows.
    func cancel() {
      queue.async {
        self.cancelled = true
        self.stop()
      }
    }

    /// Watches the nearest existing folder, checking again after the watch is open so a folder made in between is
    /// not missed, then calls back once, since anything may have changed while nothing watched. A folder that exists
    /// but cannot be opened is not tried again here: its parent is watched instead.
    private func arm() {
      guard !cancelled else { return }
      // each pass moves the watch toward what exists now; the bound only stops a folder made and deleted forever
      for _ in 0..<32 {
        let nearest = nearestExisting()
        if nearest == watched { break }
        open(nearest)
        if watched != nearest, isFolder(nearest) { break }
      }
      onChange()
    }

    /// Watches `path`, or the nearest parent that can be opened when it cannot.
    private func open(_ path: String) {
      stop()
      var path = path
      var fd = Darwin.open(path, O_EVTONLY)
      while fd < 0, path != "/" {
        path = parent(of: path)
        fd = Darwin.open(path, O_EVTONLY)
      }
      guard fd >= 0 else { return }
      let source = DispatchSource.makeFileSystemObjectSource(
        fileDescriptor: fd, eventMask: [.write, .delete, .rename, .link], queue: queue)
      source.setEventHandler { [weak self] in self?.handle() }
      source.setCancelHandler { close(fd) }
      self.source = source
      watched = path
      source.resume()
    }

    private func stop() {
      source?.cancel()
      source = nil
      watched = nil
    }

    private func handle() {
      guard !cancelled, let source else { return }
      let event = source.data
      if event.contains(.delete) || event.contains(.rename) {
        // the watched folder is gone from its place: watch from what is left
        stop()
        arm()
      } else if watched == folder {
        onChange()
      } else if nearestExisting() != watched {
        // a folder between the watched one and `folder` was made
        arm()
      }
    }

    /// `folder`, or its nearest parent that exists as a folder; `/` at the last.
    private func nearestExisting() -> String {
      var path = folder
      while path != "/" {
        if isFolder(path) { return path }
        path = parent(of: path)
      }
      return path
    }

    private func isFolder(_ path: String) -> Bool {
      var isFolder: ObjCBool = false
      return FileManager.default.fileExists(atPath: path, isDirectory: &isFolder) && isFolder.boolValue
    }

    private func parent(of path: String) -> String {
      URL(fileURLWithPath: path).deletingLastPathComponent().standardizedFileURL.path
    }
  }
#endif
