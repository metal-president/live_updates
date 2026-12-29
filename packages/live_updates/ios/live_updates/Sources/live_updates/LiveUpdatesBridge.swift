import ActivityKit
import Foundation
import UIKit

/// Objective-C surface over ActivityKit, consumed from Dart through FFIgen.
///
/// Content is exchanged as JSON strings to keep the bridged surface small:
/// the keys of `LiveUpdatesAttributes.ContentState` (written by the Dart
/// `LiveUpdateContentJson`) plus "staleDate" (epoch seconds),
/// "relevanceScore", "enablePushUpdates", "broadcastChannelId" and
/// "alert": {"title", "body", "sound"}.
///
/// Mutable state is only touched on the main thread: Dart calls these methods
/// on the platform (main) thread, and Tasks hop to the main actor before
/// touching it. Handlers are Dart listener blocks, callable from any thread.
///
/// The plugin builds for apps that target iOS 15.0, but Live Activities
/// need iOS 16.2. Below that, `isAvailable` is `false` and Dart uses its
/// no-op backend without calling the rest; if called anyway, methods return
/// empty results, and `start`, `startOrUpdate` and `update` report an error.
@objc(LiveUpdatesBridge)
public final class LiveUpdatesBridge: NSObject {
  /// Tasks watching the push tokens of each activity (main thread).
  static var tokenTasks: [String: Task<Void, Never>] = [:]

  /// Whether this iOS version supports live_updates (iOS 16.2 or later) and
  /// the app's widget extension can run on it, so started activities show.
  @objc public static func isAvailable() -> Bool {
    if #available(iOS 16.2, *) { return widgetExtensionRuns }
    return false
  }

  /// Whether the app's Live Activity widget extension supports the running
  /// iOS. An extension that targets a newer iOS (17.2 before live_updates
  /// 0.4.0) is not loaded, and no activity would show. The extension made by
  /// `create ios` has `LiveUpdatesWidget` in its Info.plist (a Boolean, or
  /// the string YES). Without that key (an extension not set up again since
  /// live_updates 0.4.0) any widget extension that supports the running iOS
  /// will do, as before. `true` when the app has no widget extension (as
  /// before; ActivityKit then reports the problem).
  static let widgetExtensionRuns: Bool = {
    let widgets = widgetExtensions
    let marked = widgets.filter(\.marked)
    if !marked.isEmpty { return marked.allSatisfy(\.runs) }
    return widgets.isEmpty || widgets.contains(where: \.runs)
  }()

  /// The WidgetKit extensions in the app bundle: whether each has the
  /// `LiveUpdatesWidget` marker, its minimum iOS, whether it runs here and
  /// the version of the files `create ios` wrote (`LiveUpdatesTemplateVersion`,
  /// `nil` before live_updates recorded it) and the version its layout file
  /// states (`LiveUpdatesLayoutVersion`, `nil` before 0.5.7).
  static var widgetExtensions: [LiveUpdatesWidgetExtension] {
    guard let dir = Bundle.main.builtInPlugInsURL,
      let items = try? FileManager.default.contentsOfDirectory(
        at: dir, includingPropertiesForKeys: nil)
    else { return [] }
    var widgets: [LiveUpdatesWidgetExtension] = []
    for url in items where url.pathExtension == "appex" {
      guard let info = Bundle(url: url)?.infoDictionary,
        let ext = info["NSExtension"] as? [String: Any],
        ext["NSExtensionPointIdentifier"] as? String == "com.apple.widgetkit-extension"
      else { continue }
      let version = (info["MinimumOSVersion"] as? String) ?? "0"
      let parts = version.split(separator: ".").map { Int($0) ?? 0 }
      let minimum = OperatingSystemVersion(
        majorVersion: parts.first ?? 0, minorVersion: parts.count > 1 ? parts[1] : 0,
        patchVersion: parts.count > 2 ? parts[2] : 0)
      let flag = info["LiveUpdatesWidget"]
      let marked =
        (flag as? Bool)
        ?? (flag as? String).map { ["yes", "true", "1"].contains($0.lowercased()) } ?? false
      func number(_ key: String) -> Int? {
        let value = info[key]
        return (value as? Int) ?? (value as? String).flatMap { Int($0) }
      }
      widgets.append(
        (marked: marked, minimum: version,
         runs: ProcessInfo.processInfo.isOperatingSystemAtLeast(minimum),
         templateVersion: number("LiveUpdatesTemplateVersion"),
         layoutVersion: number("LiveUpdatesLayoutVersion")))
    }
    return widgets
  }

  typealias LiveUpdatesWidgetExtension = (
    marked: Bool, minimum: String, runs: Bool, templateVersion: Int?, layoutVersion: Int?
  )

  // MARK: - Diagnostics

  /// Facts about the setup for `LiveUpdates.diagnose()`, as JSON: the iOS
  /// version, the widget extensions, `NSSupportsLiveActivities`, whether
  /// Live Activities are enabled for the app (iOS 16.2+), the App Group, the
  /// tap URL scheme and how many presses of buttons that open the app wait
  /// for a listener. Works on every iOS version the plugin builds for.
  @objc public static func diagnosticsJson() -> String {
    let info = Bundle.main.infoDictionary ?? [:]
    let os = ProcessInfo.processInfo.operatingSystemVersion
    var facts: [String: Any] = [
      "os": "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)",
      "widgets": widgetExtensions.map {
        var widget: [String: Any] = ["marked": $0.marked, "minimum": $0.minimum, "runs": $0.runs]
        widget["templateVersion"] = $0.templateVersion
        widget["layoutVersion"] = $0.layoutVersion
        return widget
      },
      "tapScheme": registersTapScheme(info),
    ]
    let supports = info["NSSupportsLiveActivities"]
    facts["supportsLiveActivities"] =
      (supports as? Bool)
      ?? (supports as? String).map { ["yes", "true", "1"].contains($0.lowercased()) } ?? false
    if #available(iOS 16.2, *) {
      facts["activitiesEnabled"] = ActivityAuthorizationInfo().areActivitiesEnabled
    }
    // Presses of buttons that open the app that no Dart listener took.
    facts["waitingOpenAppPresses"] = waitingOpenAppPresses
    if let group = info["LiveUpdatesAppGroup"] as? String {
      facts["appGroup"] = group
      facts["appGroupReachable"] =
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) != nil
    }
    guard let data = try? JSONSerialization.data(withJSONObject: facts),
      let json = String(data: data, encoding: .utf8)
    else { return "{}" }
    return json
  }

  /// Whether `info` (the app's Info.plist) registers `tapScheme`.
  static func registersTapScheme(_ info: [String: Any]) -> Bool {
    let types = info["CFBundleURLTypes"] as? [[String: Any]] ?? []
    return types.contains { type in
      (type["CFBundleURLSchemes"] as? [String] ?? []).contains {
        $0.lowercased() == tapScheme.lowercased()
      }
    }
  }

  // MARK: - Errors

  /// Domain of the errors reported to Dart; their code is a `Failure`.
  static let errorDomain = "live_updates"

  /// Why a call failed, sent to Dart as the error code and read there as
  /// `LiveUpdateFailure` (keep both in sync).
  enum Failure: Int {
    case other = 0
    /// Live Activities are turned off for the app.
    case disabled = 1
    /// Too many Live Activities are running.
    case limitReached = 2
    /// The app is not in the foreground.
    case notInForeground = 3
    /// The device or this iOS version does not support the call.
    case unsupported = 4
    /// The activity to change no longer runs: it ended, the user dismissed
    /// it, or the system no longer lists it.
    case ended = 5
  }

  static func failure(_ reason: Failure, _ message: String) -> NSError {
    NSError(
      domain: errorDomain, code: reason.rawValue,
      userInfo: [NSLocalizedDescriptionKey: message])
  }

  /// `error` as reported to Dart: errors of this plugin as they are, others
  /// with the reason `reason(of:)` finds and their description.
  static func bridged(_ error: Error) -> NSError {
    let ns = error as NSError
    return ns.domain == errorDomain ? ns : failure(reason(of: error), error.localizedDescription)
  }

  /// The reason of a plugin error or of an ActivityKit authorization error.
  static func reason(of error: Error) -> Failure {
    let ns = error as NSError
    if ns.domain == errorDomain { return Failure(rawValue: ns.code) ?? .other }
    guard #available(iOS 16.1, *), let auth = error as? ActivityAuthorizationError else {
      return .other
    }
    switch auth {
    case .denied: return .disabled
    case .globalMaximumExceeded, .targetMaximumExceeded: return .limitReached
    case .visibility: return .notInForeground
    case .unsupported: return .unsupported
    default: return .other
    }
  }

  /// Error for calls below iOS 16.2.
  private static var unavailableError: NSError {
    failure(.unsupported, "Live Activities require iOS 16.2 or later.")
  }

  /// Whether Live Activities are enabled for this app.
  @objc public static func isSupported() -> Bool {
    guard #available(iOS 16.2, *), widgetExtensionRuns else { return false }
    return ActivityAuthorizationInfo().areActivitiesEnabled
  }

  /// Opens the app's page in the Settings app, where the user turns Live
  /// Activities back on. `completion` receives whether it was opened.
  @objc public static func openSettings(_ completion: @escaping (Bool) -> Void) {
    DispatchQueue.main.async {
      guard let url = URL(string: UIApplication.openSettingsURLString) else {
        return completion(false)
      }
      UIApplication.shared.open(url, options: [:]) { completion($0) }
    }
  }

  /// Requests a new activity and returns its id.
  @objc public static func start(_ json: String) throws -> String {
    guard #available(iOS 16.2, *) else { throw unavailableError }
    return try request(try Payload.decode(json), key: nil).id
  }

  /// Requests an activity; with `start` (iOS 26+) a scheduled one that the
  /// system starts at that time.
  @available(iOS 16.2, *)
  static func request(_ payload: Payload, key: String?, start: Date? = nil) throws
    -> Activity<LiveUpdatesAttributes>
  {
    let wantsPush = payload.enablePushUpdates ?? false
    var pushType: PushType? = wantsPush ? .token : nil
    if let channel = payload.broadcastChannelId {
      guard #available(iOS 18.0, *) else {
        throw failure(.unsupported, "Broadcast channels require iOS 18 or later.")
      }
      pushType = .channel(channel)
    }
    do {
      if let start, #available(iOS 26.0, *) {
        do {
          return try Activity<LiveUpdatesAttributes>.request(
            attributes: LiveUpdatesAttributes(key: key),
            content: payload.content,
            pushType: pushType,
            style: .standard,
            alertConfiguration: payload.alertConfiguration ?? payload.defaultAlertConfiguration,
            start: start
          )
        } catch let error as ActivityAuthorizationError where error == .visibility {
          throw failure(
            .notInForeground,
            "Live updates can only be scheduled while the app is in the foreground.")
        }
      }
      return try Activity<LiveUpdatesAttributes>.request(
        attributes: LiveUpdatesAttributes(key: key),
        content: payload.content,
        pushType: pushType
      )
    } catch let error as NSError where error.domain == errorDomain {
      throw error
    } catch where pushType != nil {
      throw failure(
        reason(of: error),
        "\(error.localizedDescription) (If the error is about push or entitlements: push "
          + "updates and broadcast channels require the Push Notifications capability "
          + "(aps-environment entitlement) on the Runner target; channels also need Broadcast "
          + "Capability for the App ID.)")
    } catch {
      throw bridged(error)
    }
  }

  /// Updates the activity whose key is `key`, or requests a new one with that
  /// key. A key whose activity the user dismissed is not shown again, so the
  /// user does not get it back; an activity that ended is replaced.
  /// `completion` receives the activity id, an error, or neither when the
  /// user dismissed the activity with that key (nothing is shown).
  ///
  /// Runs on the main actor so that concurrent calls for one key cannot both
  /// request an activity (the lookup and `request` happen without suspending),
  /// and after the calls for that key made before it (`inOrder`).
  @objc public static func startOrUpdate(
    _ key: String, json: String, completion: @escaping (String?, NSError?) -> Void
  ) {
    guard #available(iOS 16.2, *) else { return completion(nil, unavailableError) }
    inOrder(orderKey(key: key)) {
      do {
        // No id: the user dismissed the activity with that key.
        completion(try await startOrUpdateNow(key, payload: try Payload.decode(json)), nil)
      } catch {
        completion(nil, bridged(error))
      }
    }
  }

  /// `startOrUpdate` on the main actor; returns the activity id, or `nil`
  /// when the user dismissed the activity with that key. Scheduled
  /// activities that have not started are left alone.
  @available(iOS 16.2, *)
  @MainActor
  static func startOrUpdateNow(_ key: String, payload: Payload) async throws -> String? {
    // A dismissal whose `dismissed` state is still on its way decides first.
    await awaitDroppedStates(of: key)
    // A schedule with the key that just started replaces the activity it
    // runs beside first, as its watcher would, so that this call updates the
    // one that stays. (The waits are the only suspensions before the request
    // below.)
    if #available(iOS 26.0, *) { await settleStartedSchedules(of: key) }
    let withKey = Activity<LiveUpdatesAttributes>.activities.filter {
      $0.attributes.key == key && !isPending($0)
    }
    let running = withKey.filter { $0.activityState == .active || $0.activityState == .stale }
    // A schedule that just started is not a start of the key by itself until
    // `scheduleStarted` handled it: that ends it if the key is dismissed.
    let schedules = storedSchedules
    let shown = running.first {
      schedules[$0.id] == nil && !coversDismissal(of: key, id: $0.id)
    }
    if let activity = shown ?? (isDismissedKey(key) ? nil : running.first) {
      // One with the key runs again (such as by a push-to-start): the key is
      // no longer dismissed.
      if activity.id == shown?.id { forgetDismissed(key: key) }
      await activity.update(payload.content, alertConfiguration: payload.alertConfiguration)
      return activity.id
    }
    // One the user dismissed is not brought back: the system drops it from
    // its list at once, so the plugin keeps its key (isDismissedKey). One
    // dismissed after it ended (by this app, a push or the system) does not
    // count.
    if withKey.contains(where: dismissedByUser) || isDismissedKey(key) {
      noteListedDismissals(withKey)
      return nil
    }
    // One that ended (and may still be on the Lock Screen) is replaced, as on
    // Android. The new one is requested first, so a refused request keeps
    // the ended one; then the ended ones are removed.
    let ended = withKey.filter { $0.activityState == .ended }
    let activity = try request(payload, key: key)
    for old in ended { await endNow(old) }
    return activity.id
  }

  /// Stored ids of activities that ended before they were dismissed: ended
  /// by this app, or seen ended after a push or the system ended them. Their
  /// later `dismissed` state is not mistaken for the user's dismissal, as on
  /// Android, where removing an ended notification is not a dismissal (kept
  /// across launches, oldest first). Past `maxEndedIds`, the oldest that the
  /// system no longer lists are dropped: not all of them, as the `dismissed`
  /// state of an activity the system just dropped may still be on its way
  /// (see `noteDismissedState`).
  static let endedIdsName = "endedIds"
  static let maxEndedIds = 64
  private static let endedLock = NSLock()

  static func noteEnded(_ id: String) {
    endedLock.lock()
    defer { endedLock.unlock() }
    var ids = (storedValue(endedIdsName) as? [String] ?? []).filter { $0 != id }
    ids.append(id)
    if ids.count > maxEndedIds, #available(iOS 16.2, *) {
      let listed = Set(Activity<LiveUpdatesAttributes>.activities.map(\.id))
      var excess = ids.count - maxEndedIds
      ids = ids.filter { old in
        guard excess > 0, !listed.contains(old) else { return true }
        excess -= 1
        return false
      }
    }
    store(endedIdsName, ids)
  }

  /// Moves `id` to the oldest end of the ended ids once its `dismissed`
  /// state came: it is dropped first past `maxEndedIds`, before ids whose
  /// `dismissed` state may still be on its way.
  static func noteDismissalHandled(_ id: String) {
    endedLock.lock()
    defer { endedLock.unlock() }
    let ids = storedValue(endedIdsName) as? [String] ?? []
    guard ids.contains(id) else { return }
    store(endedIdsName, [id] + ids.filter { $0 != id })
  }

  static func endedBeforeDismissal(_ id: String) -> Bool {
    endedLock.lock()
    defer { endedLock.unlock() }
    return (storedValue(endedIdsName) as? [String])?.contains(id) ?? false
  }

  /// Live updates the user dismissed, oldest first: `{"ids": [id]}`, or for
  /// a key one entry with `"key"`, the ids of its dismissed activities and
  /// `"known"`, the ids of the other activities with the key that the
  /// dismissal covers (listed and not running when it was noted, or ended
  /// because of it). iOS drops a dismissed activity from its list at once,
  /// so the plugin keeps it from the `dismissed` state it receives while the
  /// app runs. A dismissal while the app was terminated is not reported, and
  /// one while it was suspended may not be if it is terminated before it
  /// runs again (not documented). An entry
  /// stays until the app ends one of its updates, calls
  /// `endAll(forgetDismissed: true)`, or, for a key, another activity with
  /// the key appears (such as by a push-to-start, see
  /// `forgetKeysShownAgain`). Past `maxDismissed`, the oldest are dropped.
  static let dismissedName = "dismissed"
  static let maxDismissed = 200
  private static let dismissedLock = NSLock()

  private static var dismissed: [[String: Any]] {
    get { storedValue(dismissedName) as? [[String: Any]] ?? [] }
    set { store(dismissedName, newValue.isEmpty ? nil : newValue) }
  }

  /// Notes the dismissal of the activity `id` with `key`; `known` are the
  /// other activities with the key that the dismissal covers.
  static func noteDismissed(key: String?, id: String, known: [String] = []) {
    dismissedLock.lock()
    defer { dismissedLock.unlock() }
    var all = dismissed
    var entry: [String: Any] = ["ids": [id]]
    if let key, let index = all.firstIndex(where: { $0["key"] as? String == key }) {
      // A key dismissed again: one entry covers all its dismissals, and
      // moves to the end as the newest.
      let earlier = all.remove(at: index)
      let ids = (earlier["ids"] as? [String] ?? []).filter { $0 != id } + [id]
      let covered = (earlier["known"] as? [String] ?? []) + known
      entry = ["key": key, "ids": ids, "known": knownIds(covered.filter { !ids.contains($0) })]
    } else if let key {
      entry["key"] = key
      entry["known"] = knownIds(known.filter { $0 != id })
    }
    all.removeAll { ($0["ids"] as? [String] ?? []).contains(id) }
    all.append(entry)
    // Past the limit the oldest go, those without a key first (except the
    // one just noted): they only tell `stateForId`, while a key keeps an
    // update from showing again.
    while all.count > maxDismissed {
      if let index = all.dropLast().firstIndex(where: { $0["key"] == nil }) {
        all.remove(at: index)
      } else {
        all.removeFirst()
      }
    }
    dismissed = all
  }

  /// Adds `id` to the activities the dismissal of `key` covers, such as a
  /// scheduled one ended because of it.
  static func coverDismissal(of key: String, id: String) {
    dismissedLock.lock()
    defer { dismissedLock.unlock() }
    dismissed = dismissed.map {
      guard $0["key"] as? String == key else { return $0 }
      var entry = $0
      entry["known"] = knownIds((entry["known"] as? [String] ?? []) + [id])
      return entry
    }
  }

  /// The activities that a key's dismissal covers are kept up to this many,
  /// beyond it only while the system lists them: an unlisted one cannot
  /// show the key again.
  static let maxKnownIds = 64

  /// `ids` (oldest first) with each once, at its newest place. Past
  /// `maxKnownIds`, the oldest that the system no longer lists go first.
  private static func knownIds(_ ids: [String]) -> [String] {
    var seen = Set<String>()
    let unique = Array(ids.reversed().filter { seen.insert($0).inserted }.reversed())
    guard unique.count > maxKnownIds, #available(iOS 16.2, *) else { return unique }
    let listed = Set(Activity<LiveUpdatesAttributes>.activities.map(\.id))
    var excess = unique.count - maxKnownIds
    return unique.filter { id in
      guard excess > 0, !listed.contains(id) else { return true }
      excess -= 1
      return false
    }
  }

  /// Whether the dismissal of `key` covers the activity `id`.
  static func coversDismissal(of key: String, id: String) -> Bool {
    dismissedLock.lock()
    defer { dismissedLock.unlock() }
    return dismissed.contains {
      $0["key"] as? String == key
        && ((($0["ids"] as? [String]) ?? []) + (($0["known"] as? [String]) ?? [])).contains(id)
    }
  }

  static func isDismissedKey(_ key: String) -> Bool {
    dismissedLock.lock()
    defer { dismissedLock.unlock() }
    return dismissed.contains { $0["key"] as? String == key }
  }

  static func isDismissedId(_ id: String) -> Bool {
    dismissedLock.lock()
    defer { dismissedLock.unlock() }
    return dismissed.contains { ($0["ids"] as? [String] ?? []).contains(id) }
  }

  /// Forgets the dismissal of `key`, or of the activity `id` (with its key),
  /// or, with neither, all of them.
  static func forgetDismissed(key: String? = nil, id: String? = nil) {
    dismissedLock.lock()
    defer { dismissedLock.unlock() }
    if key == nil && id == nil {
      dismissed = []
      return
    }
    dismissed = dismissed.filter { entry in
      if let key, entry["key"] as? String == key { return false }
      if let id, (entry["ids"] as? [String] ?? []).contains(id) { return false }
      return true
    }
  }

  /// Forgets the dismissal of each key that another activity shows again:
  /// one of `activities` with the key that the dismissal does not cover,
  /// such as one started by a push-to-start (also while the app did not
  /// run). Scheduled ones decide that when they start (`scheduleStarted`).
  @available(iOS 16.2, *)
  static func forgetKeysShownAgain(_ activities: [Activity<LiveUpdatesAttributes>]) {
    // A listed dismissed one does not show its key.
    let keyed = activities.filter {
      $0.attributes.key != nil && !isPending($0) && $0.activityState != .dismissed
    }
    guard !keyed.isEmpty else { return }
    let schedules = storedSchedules
    forgetKeysShownAgain(
      shown: keyed.compactMap { activity in
        guard let key = activity.attributes.key, schedules[activity.id] == nil else { return nil }
        return (key: key, id: activity.id)
      })
  }

  /// `forgetKeysShownAgain` for the activities `shown` (internal for tests).
  static func forgetKeysShownAgain(shown: [(key: String, id: String)]) {
    guard !shown.isEmpty else { return }
    dismissedLock.lock()
    defer { dismissedLock.unlock() }
    let all = dismissed
    let kept = all.filter { entry in
      guard let key = entry["key"] as? String else { return true }
      let covered = Set(entry["known"] as? [String] ?? [])
        .union(entry["ids"] as? [String] ?? [])
      return !shown.contains { $0.key == key && !covered.contains($0.id) }
    }
    if kept.count != all.count { dismissed = kept }
  }

  /// Notes the activity `id` if `state` is `ended` (seen while the app runs,
  /// or when it starts or comes to the foreground).
  @available(iOS 16.2, *)
  static func noteState(_ state: ActivityState, of id: String) {
    if state == .ended { noteEnded(id) }
  }

  /// Whether the user dismissed `activity`: dismissed, and not after it
  /// ended (by this app, or by a push or the system while the app saw it).
  /// One that ended and was removed while the app did not run cannot be told
  /// from a dismissal and counts as one.
  @available(iOS 16.2, *)
  static func dismissedByUser(_ activity: Activity<LiveUpdatesAttributes>) -> Bool {
    activity.activityState == .dismissed && !endedBeforeDismissal(activity.id)
  }

  /// Notes a `dismissed` state of `activity` that the user caused: not after
  /// it ended (see `dismissedByUser`). An end by a push or the system that
  /// the app was not told of cannot be told from a dismissal.
  @available(iOS 16.2, *)
  static func noteDismissedState(of activity: Activity<LiveUpdatesAttributes>) {
    // The system also removes the activities when the user turns off Live
    // Activities for the app: that is not a dismissal of these updates.
    guard !endedBeforeDismissal(activity.id),
      ActivityAuthorizationInfo().areActivitiesEnabled
    else { return }
    let key = activity.attributes.key
    noteDismissed(key: key, id: activity.id, known: key.map(notRunning) ?? [])
    // Another activity with the key may run already (a push-to-start, or a
    // start after the wait in `awaitDroppedStates` ran out): it shows the
    // key, as for a dismissal noted before it started.
    if key != nil { forgetKeysShownAgain(Activity<LiveUpdatesAttributes>.activities) }
  }

  /// Notes the dismissals of `activities` that are listed as dismissed by the
  /// user while their `dismissed` state has not been handled yet (it notes
  /// them again when it comes).
  @available(iOS 16.2, *)
  static func noteListedDismissals(_ activities: [Activity<LiveUpdatesAttributes>]) {
    for activity in activities where dismissedByUser(activity) {
      noteDismissedState(of: activity)
    }
  }

  /// Ids of the listed activities with `key` that do not run (ended, or
  /// scheduled and not started): a dismissal noted now covers them. One that
  /// runs shows the key, so it does not (see `forgetKeysShownAgain`).
  @available(iOS 16.2, *)
  static func notRunning(_ key: String) -> [String] {
    Activity<LiveUpdatesAttributes>.activities.filter {
      $0.attributes.key == key && $0.activityState != .active && $0.activityState != .stale
    }.map(\.id)
  }

  /// Ends `activity` and removes it from the screen at once.
  @available(iOS 16.2, *)
  static func endNow(_ activity: Activity<LiveUpdatesAttributes>) async {
    noteEnded(activity.id)
    await activity.end(nil, dismissalPolicy: .immediate)
    await MainActor.run { forgetToken(of: activity.id) }
  }

  /// Whether `activity` is scheduled and has not started yet (iOS 26+).
  @available(iOS 16.2, *)
  static func isPending(_ activity: Activity<LiveUpdatesAttributes>) -> Bool {
    if #available(iOS 26.0, *) { return activity.activityState == .pending }
    return false
  }

  // MARK: Scheduling (LiveUpdatesSchedule.swift)

  /// Whether live updates can be scheduled: iOS 26+ and Live Activities
  /// enabled for this app.
  @objc public static func canSchedule() -> Bool { canScheduleNow() }

  /// Schedules `json` to start with `key` at `at` (epoch seconds), replacing
  /// the schedule with that key. A time that is not in the future starts or
  /// updates it now. `completion` receives an error or `nil`.
  @objc public static func schedule(
    _ key: String, json: String, at: Double, completion: @escaping (NSError?) -> Void
  ) { scheduleFromDart(key, json: json, at: at, completion: completion) }

  /// Moves the schedule with `key` to `at`, with `json` as its content when
  /// given (the push setting of the schedule is kept). `completion` receives
  /// an error or `nil`.
  @objc public static func reschedule(
    _ key: String, json: String?, at: Double, completion: @escaping (NSError?) -> Void
  ) { rescheduleFromDart(key, json: json, at: at, completion: completion) }

  /// Scheduled live updates that have not started, as a JSON array of
  /// `{"key": String, "at": epoch seconds}`.
  @objc public static func scheduledJson() -> String { scheduledFromDart() }

  /// Cancels every schedule (scheduled activities that have not started).
  @objc public static func cancelAllScheduled(_ completion: @escaping () -> Void) {
    cancelAllScheduledFromDart(completion)
  }

  /// Cancels the schedule with `key`, if any.
  @objc public static func cancelScheduled(_ key: String, completion: @escaping () -> Void) {
    cancelScheduledFromDart(key, completion: completion)
  }

  /// Id of the running activity whose key is `key`.
  @objc public static func idForKey(_ key: String) -> String? {
    guard #available(iOS 16.2, *) else { return nil }
    return findByKey(key)?.id
  }

  /// Id of the running activity whose key is `key`, else of one with that
  /// key that ended and is still shown (the Lock Screen keeps an ended
  /// activity until its dismissal time, at most four hours).
  @objc public static func idForKeyIncludingEnded(_ key: String) -> String? {
    guard #available(iOS 16.2, *) else { return nil }
    if let running = findByKey(key) { return running.id }
    return Activity<LiveUpdatesAttributes>.activities.first {
      $0.attributes.key == key && $0.activityState == .ended
    }?.id
  }

  /// State of the activity with `id` as ActivityKit reports it ("active",
  /// "stale", "ended" or "dismissed"), "dismissed" while the plugin keeps its
  /// dismissal, or `nil` when the system no longer lists it or it is
  /// scheduled and has not started.
  @objc public static func stateForId(_ id: String) -> String? {
    guard #available(iOS 16.2, *) else { return nil }
    // The system drops a dismissed activity from its list at once.
    return Activity<LiveUpdatesAttributes>.activities.first { $0.id == id }.flatMap(stateName)
      ?? (isDismissedId(id) ? "dismissed" : nil)
  }

  /// State of the activity whose key is `key`: a running one first, else an
  /// ended one, else a dismissed one (also one the plugin keeps the
  /// dismissal of); `nil` when there is none.
  @objc public static func stateForKey(_ key: String) -> String? {
    guard #available(iOS 16.2, *) else { return nil }
    let names = Activity<LiveUpdatesAttributes>.activities
      .filter { $0.attributes.key == key }
      .compactMap(stateName)
    // The system drops a dismissed activity from its list at once.
    return ["active", "stale", "ended", "dismissed"].first(where: names.contains)
      ?? (isDismissedKey(key) ? "dismissed" : nil)
  }

  @available(iOS 16.2, *)
  private static func stateName(_ activity: Activity<LiveUpdatesAttributes>) -> String? {
    if isPending(activity) { return nil }
    let state = name(of: activity.activityState)
    return state == "unknown" ? nil : state
  }

  /// Key of the activity with `id` (from `startOrUpdate` or the push-to-start
  /// `attributes`), or `nil`.
  @objc public static func keyForId(_ id: String) -> String? {
    guard #available(iOS 16.2, *) else { return nil }
    return Activity<LiveUpdatesAttributes>.activities.first { $0.id == id }?.attributes.key
  }

  @available(iOS 16.2, *)
  private static func findByKey(_ key: String) -> Activity<LiveUpdatesAttributes>? {
    Activity<LiveUpdatesAttributes>.activities.first {
      $0.attributes.key == key && ($0.activityState == .active || $0.activityState == .stale)
    }
  }

  /// Updates the activity with `id`. `completion` receives an error (with
  /// `Failure.ended` when the activity no longer runs) or `nil` on success.
  @objc public static func update(
    _ id: String, json: String, completion: @escaping (NSError?) -> Void
  ) {
    guard #available(iOS 16.2, *) else { return completion(unavailableError) }
    inOrder(orderKey(id: id)) {
      do {
        let payload = try Payload.decode(json)
        guard let activity = find(id) else {
          return completion(failure(.ended, "This live update is no longer listed"))
        }
        guard activity.activityState == .active || activity.activityState == .stale else {
          return completion(failure(.ended, "This live update has ended"))
        }
        await activity.update(payload.content, alertConfiguration: payload.alertConfiguration)
        completion(nil)
      } catch {
        completion(bridged(error))
      }
    }
  }

  /// Ends the activity with `id`. `dismissAfter` < 0 uses the system default
  /// policy, 0 dismisses immediately, otherwise seconds from now.
  @objc public static func end(
    _ id: String, json: String?, dismissAfter: Double,
    completion: @escaping (NSError?) -> Void
  ) {
    guard #available(iOS 16.2, *) else { return completion(nil) }
    inOrder(orderKey(id: id)) {
      do {
        let finalContent = try json.map { try Payload.decode($0).content }
        // Ending an update the user dismissed lets its key show again, as on
        // Android. Noted as ended first, and on the main actor, where the
        // `dismissed` state is handled, so one still on its way does not keep
        // the key again.
        await MainActor.run {
          // Only an id that is shown, dismissed or still watched, so ids
          // long gone do not crowd out others (see `maxEndedIds`).
          if find(id) != nil || isDismissedId(id) || isWatched(id) { noteEnded(id) }
          forgetDismissed(id: id)
        }
        guard let activity = find(id) else { return completion(nil) }
        let policy: ActivityUIDismissalPolicy =
          dismissAfter < 0
          ? .default
          : dismissAfter == 0 ? .immediate : .after(Date().addingTimeInterval(dismissAfter))
        // What stays on the Lock Screen has no buttons or running timers, as
        // on Android: the final content, else the content shown last. An
        // activity that already ended (for example by a push) keeps what it
        // shows; only the dismissal changes.
        let running = activity.activityState == .active || activity.activityState == .stale
        let content = endedContent(
          final: finalContent, shown: running ? activity.content : nil, now: Date())
        await activity.end(content, dismissalPolicy: policy)
        await MainActor.run { forgetToken(of: id) }
        completion(nil)
      } catch {
        completion(bridged(error))
      }
    }
  }

  /// What an ended activity shows: `final` (else `shown`, the content shown
  /// last as this process knows it) without buttons, the timer and timer or
  /// stopwatch metrics. An `endedContent` that is not shown yet is dropped
  /// with the stale date from `endAt` that would show it, as on Android; one
  /// that already shows stays, for earlier widget files with the title of
  /// `publicContent` (`endedContent(_:publicContent:currentWidgets:)`). `nil`
  /// when nothing needs to change, so the system keeps what it shows (which
  /// may be newer, after a push).
  @available(iOS 16.2, *)
  static func endedContent(
    final: ActivityContent<LiveUpdatesAttributes.ContentState>?,
    shown: ActivityContent<LiveUpdatesAttributes.ContentState>?, now: Date
  ) -> ActivityContent<LiveUpdatesAttributes.ContentState>? {
    guard let base = final ?? shown else { return nil }
    var state = base.state.liveUpdatesEnded
    var staleDate = base.staleDate
    let stale = staleDate.map { $0 <= now } ?? false
    if !stale && state.endedContent != nil {
      state.endedContent = nil
      staleDate = nil
    }
    // It can come from a push, or from before the app was updated.
    state.endedContent = endedContent(
      state.endedContent, publicContent: state.publicContent, currentWidgets: hasCurrentWidgets)
    if final == nil && state == base.state && staleDate == base.staleDate { return nil }
    return ActivityContent(
      state: state, staleDate: staleDate, relevanceScore: base.relevanceScore)
  }

  /// `ended`, or the title of `publicContent` in its place for widget files
  /// before version 10 (see `widgetsAreCurrent(_:)`): they show the ended
  /// content also while the system hides private data. All content that the
  /// app sends uses it.
  static func endedContent(
    _ ended: LiveUpdatesEndedContent?, publicContent: LiveUpdatesPublicContent?,
    currentWidgets: Bool
  ) -> LiveUpdatesEndedContent? {
    guard let publicContent, ended != nil, !currentWidgets else { return ended }
    logEndedContentReplaced
    return LiveUpdatesEndedContent(title: publicContent.title)
  }

  /// Once per process.
  private static let logEndedContentReplaced: Void = log(
    "endedContent shows the title of publicContent: the widget extension is older than "
      + "live_updates 0.8.2. Run `dart run live_updates:create ios` again.")

  /// Directory for images shared with the widget, or `nil` when the
  /// `LiveUpdatesAppGroup` Info.plist key is missing or the App Group is not
  /// enabled for this app. It is created if needed and marked
  /// `isExcludedFromBackup`: the images belong to live updates of this
  /// device, and can come from content that should not leave it. (Guidance to
  /// the system, not a guarantee.)
  @objc public static func imageDirectory() -> String? {
    guard var folder = LiveUpdatesImages.directory else { return nil }
    // A folder that cannot be made is reported when an image is written.
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    if (try? folder.resourceValues(forKeys: [.isExcludedFromBackupKey]))?.isExcludedFromBackup
      != true
    {
      var values = URLResourceValues()
      values.isExcludedFromBackup = true
      try? folder.setResourceValues(values)
    }
    return folder.path
  }

  /// Ids of the activities that are running (not ended or dismissed).
  @objc public static func activeIds() -> [String] {
    guard #available(iOS 16.2, *) else { return [] }
    return Activity<LiveUpdatesAttributes>.activities
      .filter { $0.activityState == .active || $0.activityState == .stale }
      .map(\.id)
  }

  /// Ids of the activities that are running or ended and still shown (not
  /// dismissed, nor scheduled ones that have not started).
  @objc public static func activeIdsIncludingEnded() -> [String] {
    guard #available(iOS 16.2, *) else { return [] }
    return Activity<LiveUpdatesAttributes>.activities
      .filter {
        $0.activityState == .active || $0.activityState == .stale
          || $0.activityState == .ended
      }
      .map(\.id)
  }

  /// Ends every activity of this app immediately, except scheduled ones
  /// that have not started. Ones the user dismissed are left alone, so
  /// `startOrUpdate` still does not show their keys, unless
  /// `forgetDismissed`: their keys are forgotten, and ending them makes them
  /// count as ended by the app.
  ///
  /// Runs after all calls that came before it (`afterAll`): it ends what
  /// runs when it is called and what those calls show, not what a start
  /// that does not wait for it (`start`, a push or a schedule) shows
  /// meanwhile, as on Android.
  @objc public static func endAll(
    _ forgetDismissed: Bool, completion: @escaping () -> Void
  ) {
    guard #available(iOS 16.2, *) else { return completion() }
    // Read with the keys of the calls before it: a call that finishes in
    // between is in one or the other.
    afterAll(noting: {
      Set(Activity<LiveUpdatesAttributes>.activities.filter { !isPending($0) }.map(\.id))
    }) { keysBefore, shown in
      for activity in Activity<LiveUpdatesAttributes>.activities
      where !isPending(activity) && (forgetDismissed || !dismissedByUser(activity))
        && (shown.contains(activity.id)
          || activity.attributes.key.map { keysBefore.contains(orderKey(key: $0)) } == true)
      {
        await endNow(activity)
      }
      // After the ends were noted, and on the main actor, where the
      // `dismissed` state is handled: a dismissal still on its way, of an
      // activity that endAll covers and that the system already dropped,
      // counts as ended by endAll, as on Android, so it does not hide its
      // key.
      await MainActor.run {
        noteDroppedWatchesEnded(shown: shown, keysBefore: keysBefore)
        if forgetDismissed { self.forgetDismissed() }
      }
      // Presses that open the app for activities no longer shown are stale;
      // those of activities still running (such as one a push started
      // meanwhile) stay.
      await MainActor.run {
        dropOpenAppPresses(
          keeping: Set(
            Activity<LiveUpdatesAttributes>.activities
              .filter { $0.activityState == .active || $0.activityState == .stale }
              .map(\.id)))
      }
      completion()
    }
  }

  @available(iOS 16.2, *)
  static func name(of state: ActivityState) -> String {
    switch state {
    case .active: return "active"
    case .ended: return "ended"
    case .dismissed: return "dismissed"
    case .stale: return "stale"
    case .pending: return "pending"
    @unknown default: return "unknown"
    }
  }

  // MARK: - Delivery to Dart (LiveUpdatesDelivery.swift)

  /// Calls `handler` with `"<state>:<id>"` for activity lifecycle changes:
  /// `started` (including activities started by push-to-start, and
  /// scheduled activities when they start), then `active`, `stale`, `ended`
  /// or `dismissed`. Scheduled activities report nothing before they start.
  ///
  /// Starts since the plugin registered that no app engine has taken are
  /// given to the first app engine that observes. Each engine (`engineId`)
  /// has its own handler, so a background engine does not take the events
  /// of the app's engine.
  @objc public static func observeActivities(
    _ handler: @escaping (String) -> Void, engineId: Int64
  ) { observeActivitiesFromDart(handler, engineId: engineId) }

  /// Calls `handler` with every push token as JSON: `{"type":"pushToStart",
  /// "value"}` or `{"type":"activity","value","update","key"}`, and
  /// `{"type":"activity","update"}` when an activity's token is gone. The
  /// current tokens come first. A token equal to the current one of its
  /// kind is not repeated.
  @objc public static func observeTokens(_ handler: @escaping (String) -> Void, engineId: Int64) {
    observeTokensFromDart(handler, engineId: engineId)
  }

  /// Calls `handler` with every tap after the launch as JSON:
  /// `{"update","key","route"}`. Taps that came before an app engine
  /// observes are given to the first one. Each engine has its own handler.
  @objc public static func observeTaps(_ handler: @escaping (String) -> Void, engineId: Int64) {
    observeTapsFromDart(handler, engineId: engineId)
  }

  /// Calls `handler` with the tap that launched the app as JSON, as
  /// `observeTaps` gives taps, or with `""` when the app was not launched by
  /// a tap. It waits until the launch is decided: the launch tap came, the
  /// app became active, or the launch window passed. Always the same value.
  @objc public static func launchTap(_ handler: @escaping (String) -> Void, engineId: Int64) {
    launchTapFromDart(handler, engineId: engineId)
  }

  /// Calls `handler` with every press of `activityIds` (`nil`: all) as JSON:
  /// `{"id","update","action","key","at","openApp"}`, including presses
  /// queued while Dart was not listening. Presses of `heldIds` (`nil`: all,
  /// empty: none) wait, while the app is active, for a paused listener to
  /// resume; other presses stay queued for the background handler.
  @objc public static func observeActions(
    _ handler: @escaping (String) -> Void, activityIds: [String]?, heldIds: [String]?,
    engineId: Int64
  ) {
    observeActionsFromDart(handler, activityIds: activityIds, heldIds: heldIds, engineId: engineId)
  }

  /// Limits the presses Dart takes to those of `activityIds` (`nil`: all),
  /// and those that wait for it to those of `heldIds` (`nil`: all, empty:
  /// none).
  @objc public static func setActionFilter(
    _ activityIds: [String]?, heldIds: [String]?, engineId: Int64
  ) {
    setActionFilterFromDart(activityIds, heldIds: heldIds, engineId: engineId)
  }

  /// Queues presses again that reached Dart but no listener took (it
  /// stopped listening in the meantime), for a listener that takes them or
  /// the background handler.
  @objc public static func requeueActions(_ presses: [String]) { requeueActionsFromDart(presses) }

  /// Stops delivering presses to Dart (nothing listens any more): queued and
  /// later presses are run by the background handler, except presses of
  /// buttons that open the app, which wait for the next listener.
  @objc public static func unobserveActions(_ engineId: Int64) {
    unobserveActionsFromDart(engineId)
  }

  /// Queues a button press and delivers it if Dart listens. Called on the
  /// main thread by `LiveUpdatesActionIntent` (looked up by name, so the
  /// widget extension does not link the plugin).
  ///
  /// Returns a positive number when the background action handler runs the
  /// press: the caller should then wait for a `LiveUpdatesBackgroundDone`
  /// whose `takes` is at least that number (or that has none). 0 otherwise.
  @objc(enqueueAction:actionId:)
  @discardableResult
  public static func enqueueAction(_ activityId: String, actionId: String) -> NSNumber {
    queueAction(activityId, actionId: actionId, openApp: false)
  }

  /// As `enqueueAction`, for a press that the system let through only after
  /// the unlock. Called by `LiveUpdatesSecureActionIntent`.
  @objc(enqueueSecureAction:actionId:)
  @discardableResult
  public static func enqueueSecureAction(_ activityId: String, actionId: String) -> NSNumber {
    queueAction(activityId, actionId: actionId, openApp: false, unlocked: true)
  }

  /// Removes and returns the queued presses for the background handler.
  /// Used to drop them when the handler is gone.
  @objc public static func takeQueuedActions() -> [String] { takeQueuedActionsFromDart() }

  /// Takes the oldest press queued for the background handler, as JSON, or
  /// `nil` when none is left. It is kept until `queuedActionHandled`: a
  /// press whose run stops before that is queued again, for a few runs.
  @objc public static func takeQueuedAction() -> String? { takeQueuedActionFromDart() }

  /// Called by the background handler when it finished the press `id` from
  /// `takeQueuedAction` (also when it threw): it does not run again.
  @objc public static func queuedActionHandled(_ id: String) { queuedActionHandledFromDart(id) }

  /// Called by the Dart background action handler before it takes presses:
  /// its engine gets no starts or taps kept for the app (also when the app
  /// registers no plugins for that engine, so the plugin never saw it).
  @objc public static func markBackgroundEngine(_ engineId: Int64) {
    markBackgroundEngineFromDart(engineId)
  }

  /// Called when an engine goes away: its isolate's handlers are dead, so
  /// presses are queued again and taps wait for the next listener.
  @objc public static func engineDetached(_ engineId: Int64) { engineDetachedNow(engineId) }

  // MARK: - Background action handler

  static let dispatcherName = "backgroundDispatcher"
  static let handlerName = "backgroundHandler"

  /// Stores the Dart callback handles of the background action handler.
  @objc public static func setBackgroundActionHandler(_ dispatcher: Int64, handler: Int64) {
    store(dispatcherName, dispatcher)
    store(handlerName, handler)
  }

  /// Raw callback handle of the background handler, or 0.
  @objc public static func backgroundActionHandler() -> Int64 {
    (storedValue(handlerName) as? NSNumber)?.int64Value ?? 0
  }

  /// Called by the background engine when the handler finished.
  @objc public static func backgroundActionsDone() {
    guard let runner = NSClassFromString("LiveUpdatesBackgroundRunner") as AnyObject? else {
      return
    }
    _ = runner.perform(NSSelectorFromString("finish"))
  }

  static func startBackgroundHandler() -> NSNumber {
    let dispatcher = (storedValue(dispatcherName) as? NSNumber)?.int64Value ?? 0
    guard dispatcher != 0,
      let runner = NSClassFromString("LiveUpdatesBackgroundRunner") as AnyObject?,
      let started = runner.perform(
        NSSelectorFromString("startWithDispatcher:"), with: NSNumber(value: dispatcher)
      )?.takeUnretainedValue() as? NSNumber
    else { return false }
    return started
  }

  @available(iOS 16.2, *)
  static func find(_ id: String) -> Activity<LiveUpdatesAttributes>? {
    Activity<LiveUpdatesAttributes>.activities.first { $0.id == id }
  }

  // MARK: - Call order

  /// The calls that change one update, by its key (else its id), run one
  /// after another in the order they came, also from different engines:
  /// the Dart queues of the app's engine and of the background handler's do
  /// not see each other. Calls for every update (`afterAll`) run after all
  /// calls before them, and the calls after them wait for them.
  private static let orderLock = NSLock()
  private static var orderTails: [String: Task<Void, Never>] = [:]
  private static var orderBarrier: Task<Void, Never>?

  static func orderKey(key: String) -> String { "key:" + key }

  @available(iOS 16.2, *)
  static func orderKey(id: String) -> String {
    find(id)?.attributes.key.map(orderKey(key:)) ?? "id:" + id
  }

  /// Runs `work` after the calls with `key` and the last `afterAll` call
  /// that came before it; one that takes longer than `limit` seconds no
  /// longer holds it.
  @discardableResult
  static func inOrder(
    _ key: String, waitingAtMost limit: TimeInterval = 10,
    _ work: @escaping () async -> Void
  ) -> Task<Void, Never> {
    orderLock.lock()
    defer { orderLock.unlock() }
    let before = [orderTails[key], orderBarrier].compactMap { $0 }
    let task = Task {
      await waitAtMost(before, seconds: limit)
      await work()
    }
    orderTails[key] = task
    Task {
      await task.value
      forgetOrderTail(key, task)
    }
    return task
  }

  /// Runs `work`, which changes every update, after all calls that came
  /// before it; calls that come after it wait for it. One that takes longer
  /// than `limit` seconds no longer holds it. `work` gets the order keys of
  /// the calls it waited for (see `orderKey`).
  @discardableResult
  static func afterAll(
    waitingAtMost limit: TimeInterval = 10,
    _ work: @escaping (_ keysBefore: Set<String>) async -> Void
  ) -> Task<Void, Never> {
    afterAll(waitingAtMost: limit, noting: {}) { keys, _ in await work(keys) }
  }

  /// `afterAll` whose `work` also gets what `note` returned when it was
  /// called, read together with the order keys, so that a call that ends
  /// in between is in one or the other.
  @discardableResult
  static func afterAll<Noted: Sendable>(
    waitingAtMost limit: TimeInterval = 10,
    noting note: () -> Noted,
    _ work: @escaping (_ keysBefore: Set<String>, _ noted: Noted) async -> Void
  ) -> Task<Void, Never> {
    orderLock.lock()
    defer { orderLock.unlock() }
    let before = Array(orderTails.values) + [orderBarrier].compactMap { $0 }
    let keys = Set(orderTails.keys)
    let noted = note()
    let task = Task {
      await waitAtMost(before, seconds: limit)
      await work(keys, noted)
    }
    orderBarrier = task
    Task {
      await task.value
      forgetOrderBarrier(task)
    }
    return task
  }

  private static func forgetOrderTail(_ key: String, _ task: Task<Void, Never>) {
    orderLock.lock()
    defer { orderLock.unlock() }
    if orderTails[key] == task { orderTails.removeValue(forKey: key) }
  }

  private static func forgetOrderBarrier(_ task: Task<Void, Never>) {
    orderLock.lock()
    defer { orderLock.unlock() }
    if orderBarrier == task { orderBarrier = nil }
  }

  /// Waits until `tasks` finished, at most `seconds`.
  private static func waitAtMost(_ tasks: [Task<Void, Never>], seconds: TimeInterval) async {
    guard !tasks.isEmpty else { return }
    let once = ResumeOnce()
    await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
      once.set(done)
      let timer = Task {
        try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
        once.resume()
      }
      Task {
        for task in tasks { await task.value }
        // The wait is over: the timer need not sleep on.
        timer.cancel()
        once.resume()
      }
    }
  }
}

/// Resumes a continuation once, for whichever caller comes first.
private final class ResumeOnce: @unchecked Sendable {
  private let lock = NSLock()
  private var continuation: CheckedContinuation<Void, Never>?

  func set(_ continuation: CheckedContinuation<Void, Never>) {
    lock.lock()
    defer { lock.unlock() }
    self.continuation = continuation
  }

  func resume() {
    lock.lock()
    let continuation = self.continuation
    self.continuation = nil
    lock.unlock()
    continuation?.resume()
  }
}

struct Payload: Decodable {
  struct Alert: Decodable {
    var title: String
    var body: String
    var sound: String?
  }

  var title: String
  var body: String?
  var progress: Double?
  var icon: LiveUpdatesIcon?
  var iosIcon: LiveUpdatesIcon?
  var islandIcon: LiveUpdatesIcon?
  var route: String?
  var image: String?
  var actions: [LiveUpdatesAction]?
  var extra: [String: String]?
  var extraImages: [String: String]?
  var timerStart: Double?
  var timerEnd: Double?
  var timerPaused: Double?
  var compactTrailing: String?
  var compactLeading: String?
  var minimal: String?
  var tintArgb: Int?
  var backgroundArgb: Int?
  var foregroundArgb: Int?
  var layout: String?
  var metrics: [LiveUpdatesMetric]?
  var steps: LiveUpdatesSteps?
  var journey: LiveUpdatesJourney?
  var publicContent: LiveUpdatesPublicContent?
  var endedContent: LiveUpdatesEndedContent?
  var caption: String?
  var secondaryRow: String?
  var expandedLeading: String?
  var expandedTrailing: String?
  var lockScreenTrailing: String?
  var showThumbnail: Bool?
  var bodyMaxLines: Int?
  var imageShape: String?
  var buttonBackgroundArgb: Int?
  var buttonForegroundArgb: Int?
  var buttonBorderArgb: Int?
  var buttonBorderWidth: Double?
  var staleDate: Double?
  var relevanceScore: Double?
  var enablePushUpdates: Bool?
  var broadcastChannelId: String?
  var alert: Alert?

  static func decode(_ json: String) throws -> Payload {
    try JSONDecoder().decode(Payload.self, from: Data(json.utf8))
  }

  @available(iOS 16.2, *)
  var content: ActivityContent<LiveUpdatesAttributes.ContentState> {
    ActivityContent(
      state: .init(
        title: title, body: body, progress: progress, icon: icon, iosIcon: iosIcon,
        islandIcon: islandIcon, route: route, image: image, actions: actions ?? [], extra: extra ?? [:],
        extraImages: extraImages ?? [:],
        timerStart: timerStart, timerEnd: timerEnd, timerPaused: timerPaused,
        compactTrailing: compactTrailing, compactLeading: compactLeading, minimal: minimal,
        tintArgb: tintArgb, backgroundArgb: backgroundArgb, foregroundArgb: foregroundArgb,
        layout: layout, metrics: metrics ?? [], steps: steps, journey: journey,
        publicContent: publicContent,
        endedContent: LiveUpdatesBridge.endedContent(
          endedContent, publicContent: publicContent,
          currentWidgets: LiveUpdatesBridge.hasCurrentWidgets),
        caption: caption.flatMap { $0.isEmpty ? nil : $0 }, secondaryRow: secondaryRow,
        expandedTrailing: expandedTrailing, lockScreenTrailing: lockScreenTrailing,
        showThumbnail: showThumbnail, bodyMaxLines: bodyMaxLines.map { max(1, min($0, 3)) },
        expandedLeading: expandedLeading, imageShape: imageShape,
        buttonBackgroundArgb: buttonBackgroundArgb, buttonForegroundArgb: buttonForegroundArgb,
        buttonBorderArgb: buttonBorderArgb, buttonBorderWidth: buttonBorderWidth),
      staleDate: staleDate.map { Date(timeIntervalSince1970: $0) },
      relevanceScore: relevanceScore ?? 0
    )
  }

  /// Alert for a scheduled activity's start when the content has none: the
  /// public text when there is one, as the alert can show on a locked device.
  @available(iOS 16.2, *)
  var defaultAlertConfiguration: AlertConfiguration {
    AlertConfiguration(
      title: LocalizedStringResource(stringLiteral: publicContent?.title ?? title),
      body: LocalizedStringResource(
        stringLiteral: (publicContent != nil ? publicContent?.body : body) ?? ""),
      sound: .default)
  }

  @available(iOS 16.2, *)
  var alertConfiguration: AlertConfiguration? {
    alert.map {
      AlertConfiguration(
        title: LocalizedStringResource(stringLiteral: $0.title),
        body: LocalizedStringResource(stringLiteral: $0.body),
        sound: $0.sound.map { .named($0) } ?? .default)
    }
  }
}

@available(iOS 16.1, *)
extension LiveUpdatesAttributes.ContentState {
  /// This content as an ended activity shows it: without buttons, the
  /// running timer (with the progress bar of a countdown with a start) and
  /// timer or stopwatch metrics, which would keep running. A paused timer
  /// stays, as paused metrics do.
  var liveUpdatesEnded: Self {
    var state = self
    state.actions = []
    state.timerStart = nil
    state.timerEnd = nil
    state.metrics = metrics.filter { $0.type != "timer" && $0.type != "stopwatch" }
    return state
  }
}
