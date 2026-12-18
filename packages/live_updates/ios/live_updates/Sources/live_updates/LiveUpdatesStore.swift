import Foundation

/// What the plugin keeps between launches: queued button presses, scheduled
/// live updates, the activities that ended, the keys the user dismissed and
/// the background handler.
///
/// Each value is a JSON file in `Application Support/live_updates`, a folder
/// marked `isExcludedFromBackup` (guidance to the system, not a guarantee):
/// a backup restored on another device should not run presses made on this
/// one or carry over its activities. The mark is set again at each launch,
/// since some file operations reset it.
extension LiveUpdatesBridge {
  private static let storeLock = NSLock()
  private static var storeFolder: URL?

  /// The value stored under `name`, or `nil`.
  static func storedValue(_ name: String) -> Any? {
    storeLock.lock()
    defer { storeLock.unlock() }
    guard let url = storeURL(name), let data = try? Data(contentsOf: url) else { return nil }
    return try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)
  }

  /// Stores `value` (JSON types) under `name`; `nil` removes it. When the
  /// file cannot be written (such as before the first unlock after a
  /// restart), the earlier value stays, unless `dropOnFailure`.
  static func store(_ name: String, _ value: Any?, dropOnFailure: Bool = false) {
    storeLock.lock()
    defer { storeLock.unlock() }
    guard let url = storeURL(name) else { return }
    guard let value else {
      try? FileManager.default.removeItem(at: url)
      return
    }
    do {
      let data = try JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed)
      try data.write(to: url, options: .atomic)
    } catch {
      if dropOnFailure { try? FileManager.default.removeItem(at: url) }
    }
  }

  /// The file of `name`; `nil` when the folder cannot be made.
  static func storeURL(_ name: String) -> URL? {
    if storeFolder == nil {
      let fm = FileManager.default
      guard
        var folder = try? fm.url(
          for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil,
          create: true)
      else { return nil }
      folder.appendPathComponent("live_updates", isDirectory: true)
      do {
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
      } catch {
        return nil
      }
      storeFolder = folder
    }
    return storeFolder?.appendingPathComponent(name + ".json")
  }

  /// Presses waiting for a Dart listener or the background handler, as JSON
  /// (`{"id","update","action","key","at","openApp"}`; versions before 0.8.0
  /// stored `"<activity id>\n<action id>"`), oldest first. The bridge reads
  /// and changes them on the main thread.
  static var pendingActions: [String] {
    // Presses older than a day are left out here, so none is delivered or
    // run, and dropped at the next write (see `recentPresses`).
    get { recentPresses(storedValue(pendingActionsName) as? [String] ?? [], now: Date()) }
    // Presses left in an outdated queue would run again: drop it instead.
    set { store(pendingActionsName, newValue.isEmpty ? nil : newValue, dropOnFailure: true) }
  }

  static let pendingActionsName = "pendingActions"

  /// Presses the background handler took and has not finished, as JSON
  /// (as `pendingActions`, with `attempts`), oldest first. The bridge reads
  /// and changes them on the main thread.
  static var actionsInFlight: [String] {
    get { storedValue(actionsInFlightName) as? [String] ?? [] }
    set { store(actionsInFlightName, newValue.isEmpty ? nil : newValue, dropOnFailure: true) }
  }

  static let actionsInFlightName = "actionsInFlight"
}
