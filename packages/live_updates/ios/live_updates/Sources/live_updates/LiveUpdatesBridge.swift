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
  private static var tokenTasks: [String: Task<Void, Never>] = [:]
  private static var pushToStartTask: Task<Void, Never>?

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
  /// Live Activities are enabled for the app (iOS 16.2+), the App Group and
  /// the tap URL scheme. Works on every iOS version the plugin builds for.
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
  /// key. An activity with the key that the user dismissed is not replaced
  /// while the system still lists it, so the user does not get it back; one
  /// that ended is replaced. `completion` receives the activity id, or an
  /// error.
  ///
  /// Runs on the main actor so that concurrent calls for one key cannot both
  /// request an activity (the lookup and `request` happen without suspending).
  @objc public static func startOrUpdate(
    _ key: String, json: String, completion: @escaping (String?, NSError?) -> Void
  ) {
    guard #available(iOS 16.2, *) else { return completion(nil, unavailableError) }
    Task { @MainActor in
      do {
        completion(try await startOrUpdateNow(key, payload: try Payload.decode(json)), nil)
      } catch {
        completion(nil, bridged(error))
      }
    }
  }

  /// `startOrUpdate` on the main actor; returns the activity id. Scheduled
  /// activities that have not started are left alone.
  @available(iOS 16.2, *)
  @MainActor
  static func startOrUpdateNow(_ key: String, payload: Payload) async throws -> String {
    let withKey = Activity<LiveUpdatesAttributes>.activities.filter {
      $0.attributes.key == key && !isPending($0)
    }
    if let activity = withKey.first(where: {
      $0.activityState == .active || $0.activityState == .stale
    }) {
      await activity.update(payload.content, alertConfiguration: payload.alertConfiguration)
      return activity.id
    }
    // One the user dismissed is not brought back while the system lists it.
    // Dismissed also covers activities this app ended with an immediate
    // dismissal (or whose dismissal time passed): those do not count.
    if let dismissed = withKey.first(where: {
      $0.activityState == .dismissed && !endedByApp($0.id)
    }) {
      return dismissed.id
    }
    // One that ended (and may still be on the Lock Screen) is replaced, as on
    // Android. The new one is requested first, so a refused request keeps
    // the ended one; then the ended ones are removed.
    let ended = withKey.filter { $0.activityState == .ended }
    let activity = try request(payload, key: key)
    for old in ended { await endNow(old) }
    return activity.id
  }

  /// Stored ids of activities this app ended, so a later `dismissed` state
  /// is not mistaken for the user's dismissal (kept across launches, pruned
  /// to the activities the system still lists).
  static let endedIdsName = "endedIds"
  private static let endedLock = NSLock()

  static func noteEndedByApp(_ id: String) {
    endedLock.lock()
    defer { endedLock.unlock() }
    var ids = Set(storedValue(endedIdsName) as? [String] ?? [])
    if #available(iOS 16.2, *) {
      let listed = Set(Activity<LiveUpdatesAttributes>.activities.map(\.id))
      ids = ids.filter { listed.contains($0) }
    }
    ids.insert(id)
    store(endedIdsName, Array(ids))
  }

  static func endedByApp(_ id: String) -> Bool {
    endedLock.lock()
    defer { endedLock.unlock() }
    return (storedValue(endedIdsName) as? [String])?.contains(id) ?? false
  }

  /// Ends `activity` and removes it from the screen at once.
  @available(iOS 16.2, *)
  static func endNow(_ activity: Activity<LiveUpdatesAttributes>) async {
    noteEndedByApp(activity.id)
    await activity.end(nil, dismissalPolicy: .immediate)
    await MainActor.run { tokenTasks.removeValue(forKey: activity.id)?.cancel() }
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
  /// "stale", "ended" or "dismissed"), or `nil` when the system no longer
  /// lists it or it is scheduled and has not started.
  @objc public static func stateForId(_ id: String) -> String? {
    guard #available(iOS 16.2, *) else { return nil }
    return Activity<LiveUpdatesAttributes>.activities.first { $0.id == id }.flatMap(stateName)
  }

  /// State of the activity whose key is `key`: a running one first, else an
  /// ended one, else a dismissed one; `nil` when the system lists none.
  @objc public static func stateForKey(_ key: String) -> String? {
    guard #available(iOS 16.2, *) else { return nil }
    let names = Activity<LiveUpdatesAttributes>.activities
      .filter { $0.attributes.key == key }
      .compactMap(stateName)
    return ["active", "stale", "ended", "dismissed"].first(where: names.contains)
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

  /// Updates the activity with `id`. `completion` receives an error or
  /// `nil` on success.
  @objc public static func update(
    _ id: String, json: String, completion: @escaping (NSError?) -> Void
  ) {
    guard #available(iOS 16.2, *) else { return completion(unavailableError) }
    Task {
      do {
        let payload = try Payload.decode(json)
        guard let activity = find(id) else {
          return completion(failure(.other, "Unknown activity \(id)"))
        }
        guard activity.activityState == .active || activity.activityState == .stale else {
          return completion(failure(.other, "The live update \(id) has ended"))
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
    Task {
      do {
        let finalContent = try json.map { try Payload.decode($0).content }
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
        noteEndedByApp(activity.id)
        await activity.end(content, dismissalPolicy: policy)
        await MainActor.run { tokenTasks.removeValue(forKey: id)?.cancel() }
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
  /// that already shows stays. `nil` when nothing needs to change, so the
  /// system keeps what it shows (which may be newer, after a push).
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
    if final == nil && state == base.state && staleDate == base.staleDate { return nil }
    return ActivityContent(
      state: state, staleDate: staleDate, relevanceScore: base.relevanceScore)
  }

  /// Directory for images shared with the widget, or `nil` when the
  /// `LiveUpdatesAppGroup` Info.plist key is missing or the App Group is not
  /// enabled for this app.
  @objc public static func imageDirectory() -> String? {
    LiveUpdatesImages.directory?.path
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

  /// Calls `handler` with every push token (hex) of the activity `id`.
  @objc public static func observePushTokens(
    _ id: String, handler: @escaping (String) -> Void
  ) {
    guard #available(iOS 16.2, *), let activity = find(id) else { return }
    tokenTasks[id]?.cancel()
    tokenTasks[id] = Task {
      for await token in activity.pushTokenUpdates {
        handler(token.hexString)
      }
    }
  }

  /// Calls `handler` with every push-to-start token (hex). Push-to-start
  /// needs iOS 17.2: before that no token comes.
  @objc public static func observePushToStartTokens(_ handler: @escaping (String) -> Void) {
    guard #available(iOS 17.2, *) else { return }
    pushToStartTask?.cancel()
    pushToStartTask = Task {
      for await token in Activity<LiveUpdatesAttributes>.pushToStartTokenUpdates {
        handler(token.hexString)
      }
    }
  }

  private static var activityTask: Task<Void, Never>?
  private static var stateTasks: [String: Task<Void, Never>] = [:]

  /// Ends every activity of this app immediately, except scheduled ones
  /// that have not started.
  @objc public static func endAll(_ completion: @escaping () -> Void) {
    guard #available(iOS 16.2, *) else { return completion() }
    Task {
      for activity in Activity<LiveUpdatesAttributes>.activities where !isPending(activity) {
        await endNow(activity)
      }
      completion()
    }
  }

  /// Calls `handler` with `"<state>:<id>"` for activity lifecycle changes:
  /// `started` (including activities started by push-to-start, and
  /// scheduled activities when they start), then `active`, `stale`, `ended`
  /// or `dismissed`. Scheduled activities report nothing before they start.
  ///
  /// Each engine (`engineId`) has its own handler, so a background engine
  /// does not take the events of the app's engine.
  @objc public static func observeActivities(
    _ handler: @escaping (String) -> Void, engineId: Int64
  ) {
    guard #available(iOS 16.2, *) else { return }
    onMain {
      activityHandlers[engineId] = handler
      guard activityTask == nil else { return }
      func emit(_ event: String) {
        DispatchQueue.main.async { activityHandlers.values.forEach { $0(event) } }
      }
      // `activityUpdates` can list an activity again (seen when another
      // activity with its key ends it), so each one is reported once.
      func emitStarted(_ id: String) {
        DispatchQueue.main.async {
          guard startedIds.insert(id).inserted else { return }
          activityHandlers.values.forEach { $0("started:\(id)") }
        }
      }
      func watch(_ activity: Activity<LiveUpdatesAttributes>) {
        guard stateTasks[activity.id] == nil else { return }
        stateTasks[activity.id] = Task {
          var pending = isPending(activity)
          for await state in activity.activityStateUpdates {
            if name(of: state) == "pending" {
              pending = true
              continue
            }
            // A scheduled activity appears when it starts; one cancelled
            // before that never appeared.
            if pending {
              guard state == .active || state == .stale else { break }
              pending = false
              emitStarted(activity.id)
            }
            emit("\(name(of: state)):\(activity.id)")
            // Ended by a push, the system or the user: its push token is of
            // no more use, so stop watching for new ones (end() does too).
            if state == .ended || state == .dismissed {
              await MainActor.run { tokenTasks.removeValue(forKey: activity.id)?.cancel() }
            }
            // An ended activity stays listed until it is dismissed.
            if state == .dismissed { break }
          }
        }
      }
      Activity<LiveUpdatesAttributes>.activities.forEach {
        if !isPending($0) { startedIds.insert($0.id) }
        watch($0)
      }
      activityTask = Task {
        for await activity in Activity<LiveUpdatesAttributes>.activityUpdates {
          if !isPending(activity) { emitStarted(activity.id) }
          await MainActor.run { watch(activity) }
        }
      }
    }
  }

  private static var activityHandlers: [Int64: (String) -> Void] = [:]
  /// Activities reported as `started` (main thread).
  private static var startedIds: Set<String> = []

  /// Called when an engine goes away: its isolate's handlers are dead, so
  /// presses are queued again and taps wait for the next listener.
  @objc public static func engineDetached(_ engineId: Int64) {
    onMain {
      activityHandlers.removeValue(forKey: engineId)
      tapHandlers.removeValue(forKey: engineId)
      if actionEngine == engineId {
        actionHandler = nil
        actionFilter = nil
        if hasQueuedBackgroundActions { _ = startBackgroundHandler() }
      }
    }
  }

  @available(iOS 16.2, *)
  private static func name(of state: ActivityState) -> String {
    switch state {
    case .active: return "active"
    case .ended: return "ended"
    case .dismissed: return "dismissed"
    case .stale: return "stale"
    case .pending: return "pending"
    @unknown default: return "unknown"
    }
  }

  private static var actionHandler: ((String) -> Void)?
  /// Activities whose presses Dart takes; `nil` for all (`onAction`). Other
  /// presses stay queued for the background handler.
  private static var actionFilter: Set<String>?
  private static var actionEngine: Int64 = 0
  private static var activeObserver: NSObjectProtocol?

  /// Calls `handler` with `"<activity id>\n<action id>"` for presses of
  /// `activityIds` (`nil`: all), including
  /// presses queued while Dart was not listening; other presses stay queued
  /// for the background handler.
  @objc public static func observeActions(
    _ handler: @escaping (String) -> Void, activityIds: [String]?, engineId: Int64
  ) {
    onMain {
      actionHandler = handler
      actionEngine = engineId
      actionFilter = activityIds.map(Set.init)
      // Presses wait while the app is in the background; hand them over
      // when it comes back.
      if activeObserver == nil {
        activeObserver = NotificationCenter.default.addObserver(
          forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in drainActions() }
      }
      drainActions()
      if hasQueuedBackgroundActions { _ = startBackgroundHandler() }
    }
  }

  /// Limits the presses Dart takes to those of `activityIds` (`nil`: all).
  @objc public static func setActionFilter(_ activityIds: [String]?, engineId: Int64) {
    onMain {
      guard actionEngine == engineId else { return }
      actionFilter = activityIds.map(Set.init)
      drainActions()
      if hasQueuedBackgroundActions { _ = startBackgroundHandler() }
    }
  }

  /// Queues presses again that reached Dart but no listener took (it
  /// stopped listening in the meantime), for a listener that takes them or
  /// the background handler.
  @objc public static func requeueActions(_ presses: [String]) {
    onMain {
      // In front: they were pressed before anything queued since.
      pendingActions = presses + pendingActions
      drainActions()
      if hasQueuedBackgroundActions { _ = startBackgroundHandler() }
    }
  }

  /// Whether the app's Dart listener takes `press`. Not while the app is in
  /// the background: it could be suspended mid-handler, so the background
  /// handler (which the intent waits for) runs it.
  private static func dartTakes(_ press: String) -> Bool {
    guard actionHandler != nil, UIApplication.shared.applicationState == .active else {
      return false
    }
    guard let filter = actionFilter else { return true }
    return filter.contains(String(press.prefix { $0 != "\n" }))
  }

  /// Stops delivering presses to Dart (nothing listens any more): queued and
  /// later presses are run by the background handler.
  @objc public static func unobserveActions(_ engineId: Int64) {
    onMain {
      guard actionEngine == engineId else { return }
      actionHandler = nil
      actionFilter = nil
      if hasQueuedBackgroundActions { _ = startBackgroundHandler() }
    }
  }

  /// Runs `work` on the main thread, where the queue and handlers live.
  private static func onMain(_ work: @escaping () -> Void) {
    if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
  }

  /// Whether presses wait for the background handler (no Dart listener).
  static var hasQueuedBackgroundActions: Bool {
    pendingActions.contains { !dartTakes($0) }
  }

  /// Hands Dart the queued presses it takes; the rest stay queued.
  static func drainActions() {
    guard let handler = actionHandler else { return }
    let pending = pendingActions
    let taken = pending.filter(dartTakes)
    guard !taken.isEmpty else { return }
    pendingActions = pending.filter { !dartTakes($0) }
    taken.forEach(handler)
  }

  /// Queues a button press and delivers it if Dart listens. Called on the
  /// main thread by `LiveUpdatesActionIntent` (looked up by name, so the
  /// widget extension does not link the plugin) and for open-app URLs.
  ///
  /// Returns a positive number when the background action handler runs the
  /// press: the caller should then wait for a `LiveUpdatesBackgroundDone`
  /// whose `takes` is at least that number (or that has none). 0 otherwise.
  @objc(enqueueAction:actionId:)
  @discardableResult
  public static func enqueueAction(_ activityId: String, actionId: String) -> NSNumber {
    queueAction(activityId, actionId: actionId, startBackground: true)
  }

  /// Queues a press. Open-app presses pass `startBackground: false`: the app
  /// is coming to the foreground and its `onAction` listener handles them.
  static func queueAction(_ activityId: String, actionId: String, startBackground: Bool)
    -> NSNumber
  {
    // Only accept presses of buttons the activity actually shows.
    guard #available(iOS 16.2, *),
      let activity = find(activityId), !isPending(activity),
      case let state = activity.content.state,
      state.actions.contains(where: { $0.id == actionId })
    else { return false }
    pendingActions.append("\(activityId)\n\(actionId)")
    drainActions()
    if !startBackground {
      // Open-app press: the app's onAction listener should take it. If none
      // does soon after launch, the background handler runs it instead.
      DispatchQueue.main.asyncAfter(deadline: .now() + openAppGrace) {
        drainActions()
        if hasQueuedBackgroundActions { _ = startBackgroundHandler() }
      }
      return 0
    }
    guard hasQueuedBackgroundActions, startBackgroundHandler().boolValue else { return 0 }
    // The intent waits until a run took this press: the next take.
    return NSNumber(value: takeCount + 1)
  }

  /// How many times the background handler took queued presses.
  static var takeCount = 0

  /// Time an app opened by a button gets to start listening to `onAction`.
  private static let openAppGrace: TimeInterval = 5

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

  /// Removes and returns queued presses as `"<activity id>\n<action id>"`.
  @objc public static func takeQueuedActions() -> [String] {
    // The queue is also written on the main thread (enqueueAction).
    guard Thread.isMainThread else { return DispatchQueue.main.sync { takeQueuedActions() } }
    let pending = pendingActions
    // Presses a Dart listener of the app takes are left to it.
    pendingActions = pending.filter(dartTakes)
    takeCount += 1
    return pending.filter { !dartTakes($0) }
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

  private static var tapHandlers: [Int64: (String) -> Void] = [:]
  private static var pendingRoutes: [String] = []

  /// Calls `handler` with the route of every tap, including a tap that
  /// launched the app before Dart subscribed. Each engine has its own.
  @objc public static func observeTaps(_ handler: @escaping (String) -> Void, engineId: Int64) {
    onMain {
      tapHandlers[engineId] = handler
      let pending = pendingRoutes
      pendingRoutes.removeAll()
      pending.forEach(handler)
    }
  }

  @available(iOS 16.2, *)
  private static func find(_ id: String) -> Activity<LiveUpdatesAttributes>? {
    Activity<LiveUpdatesAttributes>.activities.first { $0.id == id }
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
        timerStart: timerStart, timerEnd: timerEnd,
        compactTrailing: compactTrailing, compactLeading: compactLeading, minimal: minimal,
        tintArgb: tintArgb, backgroundArgb: backgroundArgb, foregroundArgb: foregroundArgb,
        layout: layout, metrics: metrics ?? [], steps: steps, journey: journey,
        publicContent: publicContent, endedContent: endedContent,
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

extension Data {
  fileprivate var hexString: String { map { String(format: "%02x", $0) }.joined() }
}

// MARK: - Taps

extension LiveUpdatesBridge {
  /// URL scheme used by the widget template's `widgetURL`:
  /// `liveupdates-<app bundle id>://tap?route=<percent-encoded route>`.
  /// It is unique per app; `create ios` registers it in Info.plist.
  static var tapScheme: String { "liveupdates-" + (Bundle.main.bundleIdentifier ?? "") }

  /// Returns `true` if `url` is a live_updates tap URL.
  @discardableResult
  static func handleURL(_ url: URL) -> Bool {
    guard #available(iOS 16.2, *) else { return false }
    guard url.scheme?.lowercased() == tapScheme.lowercased() else { return false }
    let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
    func item(_ name: String) -> String? { items.first(where: { $0.name == name })?.value }
    if url.host == "action", let activity = item("activity"), let action = item("action") {
      // URL schemes are not authenticated: only accept an open-app action
      // that the activity actually shows, so other apps cannot forge presses.
      guard
        let shown = find(activity), !isPending(shown),
        case let state = shown.content.state,
        state.actions.contains(where: { $0.id == action && $0.opensApp })
      else { return true }
      queueAction(activity, actionId: action, startBackground: false)
      return true
    }
    guard url.host == "tap", let route = item("route") else { return false }
    // URL schemes are not authenticated: only deliver a route that one of the
    // app's activities actually carries, so other apps cannot inject routes.
    // Not a scheduled activity's route: it is not shown yet.
    guard
      Activity<LiveUpdatesAttributes>.activities.contains(where: {
        $0.content.state.route == route && !isPending($0)
      })
    else { return true }
    if tapHandlers.isEmpty { pendingRoutes.append(route) } else { tapHandlers.values.forEach { $0(route) } }
    return true
  }
}

@available(iOS 16.1, *)
extension LiveUpdatesAttributes.ContentState {
  /// This content as an ended activity shows it: without buttons, the timer
  /// and timer or stopwatch metrics, which would keep running.
  var liveUpdatesEnded: Self {
    var state = self
    state.actions = []
    state.timerStart = nil
    state.timerEnd = nil
    state.metrics = metrics.filter { $0.type != "timer" && $0.type != "stopwatch" }
    return state
  }
}
