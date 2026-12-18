import ActivityKit
import Foundation

/// Scheduled live updates (iOS 26+): Live Activities requested with a start
/// date, which the system starts itself.
///
/// ActivityKit keeps a scheduled activity as `.pending` in
/// `Activity.activities` until it starts. It does not expose the start date,
/// and content updates before the start are dropped, so the plugin stores
/// the start date and the request JSON of each scheduled activity
/// (`schedulesKey`) and replaces the activity to change it.
extension LiveUpdatesBridge {
  /// Stored as activity id -> ["key", "at" (epoch seconds), "json"].
  static let schedulesName = "schedules"

  private static var scheduleUnavailableError: NSError {
    failure(.unsupported, "Scheduling live updates requires iOS 26 or later.")
  }

  /// Whether live updates can be scheduled: iOS 26+ and Live Activities
  /// enabled for this app.
  static func canScheduleNow() -> Bool {
    guard #available(iOS 26.0, *) else { return false }
    return ActivityAuthorizationInfo().areActivitiesEnabled
  }

  /// Schedules `json` to start with `key` at `at` (epoch seconds), replacing
  /// the schedule with that key. A time that is not in the future starts or
  /// updates it now. `completion` receives an error or `nil`. Runs after
  /// the calls for that key made before it (`inOrder`).
  static func scheduleFromDart(
    _ key: String, json: String, at: Double, completion: @escaping (NSError?) -> Void
  ) {
    // Apple documents only token pushes for scheduled activities; a broadcast
    // channel is not confirmed to work for them.
    if let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
      object["broadcastChannelId"] != nil
    {
      return completion(
        failure(
          .unsupported,
          "A scheduled live update cannot join a broadcast channel; start it with the channel "
            + "when it is due instead."))
    }
    guard #available(iOS 26.0, *) else { return completion(scheduleUnavailableError) }
    inOrder(orderKey(key: key)) { @MainActor in
      do {
        try await scheduleNow(key, json: json, at: Date(timeIntervalSince1970: at))
        completion(nil)
      } catch {
        completion(bridged(error))
      }
    }
  }

  /// Moves the schedule with `key` to `at`, with `json` as its content when
  /// given (the push setting of the schedule is kept). Runs after the calls
  /// for that key made before it (`inOrder`).
  static func rescheduleFromDart(
    _ key: String, json: String?, at: Double, completion: @escaping (NSError?) -> Void
  ) {
    guard #available(iOS 26.0, *) else { return completion(scheduleUnavailableError) }
    inOrder(orderKey(key: key)) { @MainActor in
      do {
        guard let activity = pendingActivity(key) else {
          return completion(failure(.other, "No live update is scheduled with this key."))
        }
        let stored = storedSchedules[activity.id]?["json"] as? String
        let request: String
        if let json {
          request = try keepingPushSetting(of: stored, in: json)
        } else if let stored {
          request = stored
        } else {
          request = try encode(activity.content)
        }
        try await scheduleNow(key, json: request, at: Date(timeIntervalSince1970: at))
        // Unchanged content: its images must now last until the new time.
        if json == nil { keepImages(of: request, until: Date(timeIntervalSince1970: at)) }
        completion(nil)
      } catch {
        completion(bridged(error))
      }
    }
  }

  /// Scheduled live updates that have not started, as a JSON array of
  /// `{"key": String, "at": epoch seconds}`.
  static func scheduledFromDart() -> String {
    var out: [[String: Any]] = []
    if #available(iOS 26.0, *) {
      let stored = pruneSchedules()
      for activity in Activity<LiveUpdatesAttributes>.activities where isPending(activity) {
        guard let key = activity.attributes.key, let at = stored[activity.id]?["at"] as? Double
        else { continue }
        out.append(["key": key, "at": at])
      }
    }
    let data = (try? JSONSerialization.data(withJSONObject: out)) ?? Data("[]".utf8)
    return String(decoding: data, as: UTF8.self)
  }

  /// Cancels the schedule with `key`, if any, after the calls for that key
  /// made before it (`inOrder`).
  static func cancelScheduledFromDart(_ key: String, completion: @escaping () -> Void) {
    guard #available(iOS 26.0, *) else { return completion() }
    inOrder(orderKey(key: key)) { @MainActor in
      await cancelPending(key)
      completion()
    }
  }

  /// Cancels every scheduled activity that has not started, after all
  /// calls made before it (`afterAll`).
  static func cancelAllScheduledFromDart(_ completion: @escaping () -> Void) {
    guard #available(iOS 26.0, *) else { return completion() }
    afterAll { @MainActor _ in
      for activity in Activity<LiveUpdatesAttributes>.activities where isPending(activity) {
        await endPending(activity)
      }
      completion()
    }
  }

  /// Called when the app starts: watches scheduled activities, and tidies up
  /// after those that started while the app was not running.
  static func resumeSchedules() {
    guard #available(iOS 26.0, *) else { return }
    Task { @MainActor in
      for activity in Activity<LiveUpdatesAttributes>.activities {
        guard storedSchedules[activity.id] != nil else { continue }
        if isPending(activity) {
          watchScheduled(activity)
        } else if let key = activity.attributes.key {
          await scheduleStarted(activity.id, key: key)
        }
      }
      _ = pruneSchedules()
    }
  }

  // MARK: - Internals

  @available(iOS 26.0, *)
  @MainActor
  private static func scheduleNow(_ key: String, json: String, at: Date) async throws {
    let payload = try Payload.decode(json)
    // The new request comes first: if it fails (for example in the
    // background), the earlier schedule stays.
    guard at > Date() else {
      _ = try await startOrUpdateNow(key, payload: payload)
      await cancelPending(key)
      return
    }
    let earlier = pendingActivity(key).flatMap { storedSchedules[$0.id] }
    let activity = try await requestReplacingOnLimit(
      { try request(payload, key: key, start: at) },
      // Only one the plugin can request again if the retry fails.
      hasEarlier: earlier != nil,
      endEarlier: { await cancelPending(key) },
      restoreEarlier: { restoreSchedule(key, earlier) })
    var all = storedSchedules
    all[activity.id] = ["key": key, "at": at.timeIntervalSince1970, "json": json]
    storedSchedules = all
    await cancelPending(key, except: activity.id)
    watchScheduled(activity)
  }

  /// Runs `request`. A scheduled activity counts toward the limit on Live
  /// Activities until it starts, so when the limit is reached and an earlier
  /// schedule with the key exists (`hasEarlier`), that one is ended
  /// (`endEarlier`) and `request` runs again. If that fails too, the earlier
  /// schedule is requested again (`restoreEarlier`, best effort: it fails
  /// too when no slot is free) and the error is thrown.
  @MainActor
  static func requestReplacingOnLimit<T>(
    _ request: () throws -> T, hasEarlier: Bool, endEarlier: () async -> Void,
    restoreEarlier: () -> Void
  ) async throws -> T {
    do {
      return try request()
    } catch {
      guard hasEarlier, reason(of: error) == .limitReached else { throw error }
      await endEarlier()
      do {
        return try request()
      } catch {
        restoreEarlier()
        throw error
      }
    }
  }

  /// Requests the schedule `stored` (an entry of `storedSchedules`) for `key`
  /// again, if its time is still in the future. Best effort.
  @available(iOS 26.0, *)
  @MainActor
  private static func restoreSchedule(_ key: String, _ stored: [String: Any]?) {
    guard let json = stored?["json"] as? String, let seconds = stored?["at"] as? Double,
      case let at = Date(timeIntervalSince1970: seconds), at > Date(),
      let payload = try? Payload.decode(json),
      let activity = try? request(payload, key: key, start: at)
    else { return }
    storedSchedules[activity.id] = ["key": key, "at": seconds, "json": json]
    watchScheduled(activity)
  }

  @available(iOS 26.0, *)
  @MainActor
  private static func pendingActivity(_ key: String) -> Activity<LiveUpdatesAttributes>? {
    Activity<LiveUpdatesAttributes>.activities.first {
      $0.attributes.key == key && isPending($0)
    }
  }

  @available(iOS 26.0, *)
  @MainActor
  private static func cancelPending(_ key: String, except kept: String? = nil) async {
    for activity in Activity<LiveUpdatesAttributes>.activities
    where activity.attributes.key == key && isPending(activity) && activity.id != kept {
      await endPending(activity)
    }
  }

  /// Ends the scheduled `activity` and forgets its schedule.
  @available(iOS 26.0, *)
  @MainActor
  private static func endPending(_ activity: Activity<LiveUpdatesAttributes>) async {
    scheduleTasks.removeValue(forKey: activity.id)?.cancel()
    await endNow(activity)
    storedSchedules.removeValue(forKey: activity.id)
  }

  @MainActor private static var scheduleTasks: [String: Task<Void, Never>] = [:]

  /// Waits for the scheduled `activity` to start.
  @available(iOS 26.0, *)
  @MainActor
  private static func watchScheduled(_ activity: Activity<LiveUpdatesAttributes>) {
    guard scheduleTasks[activity.id] == nil, let key = activity.attributes.key else { return }
    scheduleTasks[activity.id] = Task { @MainActor in
      for await state in activity.activityStateUpdates where state != .pending {
        scheduleTasks.removeValue(forKey: activity.id)
        if state == .active || state == .stale {
          await scheduleStarted(activity.id, key: key)
        } else {
          // Not shown by the app's choice: a dismissed key stays dismissed.
          coverDismissal(of: key, id: activity.id)
          storedSchedules.removeValue(forKey: activity.id)
        }
        return
      }
    }
  }

  /// Handles the schedules with `key` that started and that their watchers
  /// did not handle yet (`scheduleStarted`), and waits for those being
  /// handled (their stored schedule goes before the older activities have
  /// ended), so that a `startOrUpdate` right after one started updates it,
  /// not the activity it replaces.
  @available(iOS 26.0, *)
  @MainActor
  static func settleStartedSchedules(of key: String) async {
    let schedules = storedSchedules
    for activity in Activity<LiveUpdatesAttributes>.activities
    where activity.attributes.key == key
      && (scheduleStarts[activity.id] != nil
        || (schedules[activity.id] != nil
          && (activity.activityState == .active || activity.activityState == .stale)))
    {
      await scheduleStarted(activity.id, key: key)
    }
  }

  /// Runs of `scheduleStarted` in progress, by activity id.
  @MainActor private static var scheduleStarts: [String: Task<Void, Never>] = [:]

  /// The scheduled activity `id` started: like `startOrUpdate`, it replaces
  /// a running or ended activity with the same key, so the older ones are
  /// ended and removed. If the user dismissed one with that key and none is
  /// running, the new one is removed instead, as `startOrUpdate` would not
  /// show it. Handled once: a call while it runs waits for it, and a call
  /// after it (its schedule is no longer stored) does nothing.
  @available(iOS 26.0, *)
  @MainActor
  private static func scheduleStarted(_ id: String, key: String) async {
    if let running = scheduleStarts[id] { return await running.value }
    guard storedSchedules[id] != nil else { return }
    let task = Task { @MainActor in await handleScheduleStart(id, key: key) }
    scheduleStarts[id] = task
    await task.value
    scheduleStarts.removeValue(forKey: id)
  }

  @available(iOS 26.0, *)
  @MainActor
  private static func handleScheduleStart(_ id: String, key: String) async {
    // A dismissal whose `dismissed` state is still on its way decides first.
    // The stored schedule stays meanwhile, so the new activity is not taken
    // for a start that shows the key again (forgetKeysShownAgain).
    await awaitDroppedStates(of: key)
    let others = Activity<LiveUpdatesAttributes>.activities.filter {
      $0.id != id && $0.attributes.key == key
    }
    let running = others.contains {
      $0.activityState == .active || $0.activityState == .stale
    }
    if !running && (others.contains(where: dismissedByUser) || isDismissedKey(key)) {
      // Not a new start of the key: it stays dismissed. The stored schedule
      // goes once it ended, so a `startOrUpdate` meanwhile leaves it alone.
      noteListedDismissals(others)
      coverDismissal(of: key, id: id)
      if let started = Activity<LiveUpdatesAttributes>.activities.first(where: { $0.id == id }) {
        await endNow(started)
      }
      storedSchedules.removeValue(forKey: id)
      return
    }
    // Shown: the key runs again.
    storedSchedules.removeValue(forKey: id)
    forgetDismissed(key: key)
    for activity in others
    where activity.activityState == .active || activity.activityState == .stale
      || activity.activityState == .ended
    {
      await endNow(activity)
    }
  }

  /// Drops stored schedules whose activity no longer waits to start, and
  /// returns the rest.
  @available(iOS 26.0, *)
  private static func pruneSchedules() -> [String: [String: Any]] {
    let pending = Set(
      Activity<LiveUpdatesAttributes>.activities.filter { isPending($0) }.map(\.id))
    let all = storedSchedules
    // Started ones are tidied up by their watcher or resumeSchedules.
    let started = Set(
      Activity<LiveUpdatesAttributes>.activities.filter { !isPending($0) }.map(\.id))
    let kept = all.filter { pending.contains($0.key) || started.contains($0.key) }
    if kept.count != all.count { storedSchedules = kept }
    return kept.filter { pending.contains($0.key) }
  }

  static var storedSchedules: [String: [String: Any]] {
    get {
      storedValue(schedulesName) as? [String: [String: Any]] ?? [:]
    }
    set { store(schedulesName, newValue.isEmpty ? nil : newValue) }
  }

  /// Protects the images that `json` names (`image`, `endedContent.image`,
  /// `extraImages`)
  /// from the clean-up of unused images (Dart's ImageStore, which deletes
  /// files a day after their modification date) until `date`.
  static func keepImages(of json: String, until date: Date) {
    guard
      let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    else { return }
    let ended = object["endedContent"] as? [String: Any]
    let extra = (object["extraImages"] as? [String: Any])?.values.compactMap { $0 as? String } ?? []
    for name in [object["image"] as? String, ended?["image"] as? String].compactMap({ $0 }) + extra {
      guard !name.hasPrefix("."), let url = LiveUpdatesImages.url(name),
        let modified = try? FileManager.default.attributesOfItem(atPath: url.path)[
          .modificationDate] as? Date,
        modified < date
      else { continue }
      try? FileManager.default.setAttributes(
        [.modificationDate: date], ofItemAtPath: url.path)
    }
  }

  /// The request keys of the push setting (`LiveUpdatePush` in Dart).
  private static let pushKeys = ["enablePushUpdates", "broadcastChannelId"]

  /// `json` with the push setting of the `stored` request.
  static func keepingPushSetting(of stored: String?, in json: String) throws -> String {
    guard var object = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
    else { return json }
    let old =
      stored.flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
      ?? [:]
    for key in pushKeys {
      object[key] = old[key]
    }
    return String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
  }

  /// Request JSON for an activity's current content (the content-state keys
  /// plus its stale date and relevance).
  @available(iOS 16.2, *)
  private static func encode(_ content: ActivityContent<LiveUpdatesAttributes.ContentState>)
    throws -> String
  {
    var object =
      try JSONSerialization.jsonObject(with: JSONEncoder().encode(content.state))
      as? [String: Any] ?? [:]
    if let stale = content.staleDate { object["staleDate"] = stale.timeIntervalSince1970 }
    object["relevanceScore"] = content.relevanceScore
    return String(decoding: try JSONSerialization.data(withJSONObject: object), as: UTF8.self)
  }
}
