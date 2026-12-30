import ActivityKit
import Foundation
import UIKit

/// Delivery to Dart of lifecycle events, push tokens, taps and button
/// presses.
///
/// The plugin watches activities from its registration, before Dart runs,
/// and keeps what Dart has not taken yet: starts, the current push tokens,
/// taps and presses. So what happens while the app starts (a scheduled or
/// pushed start, a token issued for it, the tap or press that launched the
/// app) still reaches Dart once, whenever it listens.
///
/// Engines that run the background action handler get events as they happen,
/// but never what was kept for the app's engine.
///
/// Everything here runs on the main thread.
extension LiveUpdatesBridge {
  // MARK: - Engines

  /// Engines that run the background action handler.
  private static var backgroundEngines: Set<Int64> = []

  /// Called by the plugin for every engine it is registered with.
  static func engineAttached(_ engineId: Int64, background: Bool) {
    onMain {
      if background { backgroundEngines.insert(engineId) }
      startWatching()
    }
  }

  /// Implements `markBackgroundEngine` (on the main thread).
  static func markBackgroundEngineFromDart(_ engineId: Int64) {
    onMain { backgroundEngines.insert(engineId) }
  }

  /// Implements `engineDetached` (on the main thread).
  static func engineDetachedNow(_ engineId: Int64) {
    onMain {
      backgroundEngines.remove(engineId)
      activityHandlers.removeValue(forKey: engineId)
      tapHandlers.removeValue(forKey: engineId)
      tokenHandlers.removeValue(forKey: engineId)
      launchTapWaiters.removeAll { $0.engineId == engineId }
      if actionEngine == engineId {
        actionHandler = nil
        actionFilter = nil
        actionHeld = []
        if hasQueuedBackgroundActions { _ = startBackgroundHandler() }
      }
    }
  }

  /// Runs `work` on the main thread, where the queues and handlers live.
  static func onMain(_ work: @escaping () -> Void) {
    if Thread.isMainThread { work() } else { DispatchQueue.main.async(execute: work) }
  }

  /// JSON for Dart, with sorted keys so equal values give equal strings.
  static func jsonString(_ object: [String: Any]) -> String? {
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: .sortedKeys)
    else { return nil }
    return String(data: data, encoding: .utf8)
  }

  /// Logs `message`, which has no content of the app. (Replaced by tests.)
  static var log: (String) -> Void = { NSLog("%@", "live_updates: " + $0) }

  // MARK: - Watching from launch

  private static var watching = false
  private static var activityTask: Task<Void, Never>?
  private static var enablementTask: Task<Void, Never>?
  /// Watches of activities whose `dismissed` state has not come yet.
  private static var stateTasks: [String: Task<Void, Never>] = [:]
  /// Keys of the watched activities that started, by id, until their
  /// `dismissed` state comes (see `awaitDroppedStates`).
  private static var watchedKeys: [String: String] = [:]
  private static var activeObserver: NSObjectProtocol?

  /// Whether the app has been active since the process started. A tap
  /// before that launched the app. (Internal for tests.)
  static var hasBeenActive = false

  /// Starts watching the app's activities, their states and push tokens.
  /// Called when the plugin registers; later calls do nothing.
  static func startWatching() {
    dispatchPrecondition(condition: .onQueue(.main))
    guard !watching else { return }
    watching = true
    hasBeenActive = UIApplication.shared.applicationState == .active
    if hasBeenActive {
      // Registered while the app runs: nothing launched it.
      decideLaunch()
    } else {
      launchWindowEnd = Date().addingTimeInterval(launchWindow)
      DispatchQueue.main.asyncAfter(deadline: .now() + launchWindow) { decideLaunch() }
    }
    // Presses wait while the app is in the background; hand them over when
    // it comes back.
    activeObserver = NotificationCenter.default.addObserver(
      forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { _ in
      hasBeenActive = true
      // A launch URL comes before the app is active.
      decideLaunch()
      drainActions()
      noteEndedActivities()
    }
    // Presses stored by an older version of the plugin.
    pendingActions = pendingActions.map(upgradedPress)
    // Presses an earlier process took and did not finish.
    recoverActionsInFlight()
    guard #available(iOS 16.2, *) else { return }
    noteEndedActivities()
    Activity<LiveUpdatesAttributes>.activities.forEach {
      // Running before the app started: not reported as started.
      if !isPending($0) { startedIds.insert($0.id) }
      watch($0)
    }
    // Turning off Live Activities for the app removes its activities: their
    // `dismissed` state is not the user's dismissal of these updates, also
    // when it comes after they were turned on again.
    enablementTask = Task {
      for await enabled in ActivityAuthorizationInfo().activityEnablementUpdates
      where !enabled {
        await MainActor.run { noteWatchesEnded() }
      }
    }
    activityTask = Task {
      for await activity in Activity<LiveUpdatesAttributes>.activityUpdates {
        await MainActor.run {
          if !isPending(activity) {
            reportStarted(activity.id)
            // A key shown again (such as by a push-to-start) is no longer
            // dismissed.
            forgetKeysShownAgain([activity])
          }
          watch(activity)
        }
      }
    }
  }

  /// Waits, at most `limit`, for the states still on their way of the
  /// started activities with `key` that the system no longer lists and that
  /// did not end before (by the app, or by a push or the system as the app
  /// saw it). The system drops a dismissed activity at once, before its
  /// `dismissed` state reaches the app, so a `startOrUpdate` meanwhile could
  /// show a key the user just dismissed. Nothing is noted when the states do
  /// not come in time: the key is not known to be dismissed then, and those
  /// activities are not waited for again.
  @available(iOS 16.2, *)
  @MainActor
  static func awaitDroppedStates(of key: String, limit: Duration = .seconds(1)) async {
    let deadline = ContinuousClock.now + limit
    while true {
      let listed = Set(Activity<LiveUpdatesAttributes>.activities.map(\.id))
      let waiting = watchedKeys.filter {
        $0.value == key && !listed.contains($0.key) && !endedBeforeDismissal($0.key)
      }.map(\.key)
      guard !waiting.isEmpty else { return }
      guard ContinuousClock.now < deadline else {
        for id in waiting { watchedKeys.removeValue(forKey: id) }
        return
      }
      try? await Task.sleep(for: .milliseconds(50))
    }
  }

  /// Notes every watched activity as ended (see `enablementTask`).
  @MainActor
  static func noteWatchesEnded() {
    for id in stateTasks.keys { noteEnded(id) }
  }

  /// Whether `id` is watched: its `dismissed` state has not come yet.
  @MainActor
  static func isWatched(_ id: String) -> Bool { stateTasks[id] != nil }

  /// Notes as ended the watched activities that `endAll` covers (in
  /// `shown`, or with a key in `keysBefore`) and that the system no longer
  /// lists while their `dismissed` state has not come yet, so that state
  /// does not count as the user's dismissal (with or without
  /// `forgetDismissed`): as on Android, `endAll` ended them first, so a
  /// dismissal reported later does not hide their keys. Activities that
  /// `endAll` does not cover, such as ones a push started meanwhile, keep
  /// their dismissals.
  @MainActor
  static func noteDroppedWatchesEnded(shown: Set<String>, keysBefore: Set<String>) {
    guard #available(iOS 16.2, *) else { return }
    let listed = Set(Activity<LiveUpdatesAttributes>.activities.map(\.id))
    for id in stateTasks.keys where !listed.contains(id) {
      let covered =
        shown.contains(id)
        || watchedKeys[id].map { keysBefore.contains(orderKey(key: $0)) } == true
      if covered { noteEnded(id) }
    }
  }

  /// Notes the activities that ended while the app did not run and are still
  /// shown (by a push `end` or the system), so their removal later does not
  /// count as the user's dismissal, and forgets the dismissed keys that a
  /// push-to-start showed again meanwhile.
  private static func noteEndedActivities() {
    guard #available(iOS 16.2, *) else { return }
    let activities = Activity<LiveUpdatesAttributes>.activities
    for activity in activities {
      noteState(activity.activityState, of: activity.id)
    }
    forgetKeysShownAgain(activities)
  }

  /// Watches the state and the push tokens of `activity` (once).
  @available(iOS 16.2, *)
  private static func watch(_ activity: Activity<LiveUpdatesAttributes>) {
    let id = activity.id
    guard stateTasks[id] == nil else { return }
    watchTokens(activity)
    let key = activity.attributes.key
    if !isPending(activity) { watchedKeys[id] = key }
    stateTasks[id] = Task {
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
          await MainActor.run {
            watchedKeys[id] = key
            reportStarted(id)
          }
        }
        await MainActor.run {
          // Ended by a push or the system (or by the app, which noted it
          // already): its removal later is not the user's dismissal.
          noteState(state, of: id)
          // The system drops a dismissed activity from its list at once:
          // keep its key if the user dismissed it.
          if state == .dismissed {
            noteDismissedState(of: activity)
            noteDismissalHandled(id)
            watchedKeys.removeValue(forKey: id)
          }
          // A start kept for the app's engine is not given once it is over,
          // as on Android.
          if state == .ended || state == .dismissed { keptStarts.removeAll { $0 == id } }
          emitLifecycle("\(name(of: state)):\(id)")
          // Ended by a push, the system or the user: its push token is of
          // no more use (end() stops watching it too).
          if state == .ended || state == .dismissed { forgetToken(of: id) }
          // No longer shown: presses that open the app for it are stale.
          if state == .dismissed { dropOpenAppPresses(of: id) }
        }
        // An ended activity stays listed until it is dismissed.
        if state == .dismissed { break }
      }
      // Done watching (dismissed, or a schedule cancelled before it started).
      await MainActor.run {
        stateTasks.removeValue(forKey: id)
        watchedKeys.removeValue(forKey: id)
      }
    }
  }

  // MARK: - Lifecycle events

  /// Lifecycle handlers by engine. (Internal for tests.)
  static var activityHandlers: [Int64: (String) -> Void] = [:]
  /// Activities reported as `started`, or running when the app started.
  private static var startedIds: Set<String> = []
  /// Starts that no app engine has taken yet, oldest first.
  private static var keptStarts: [String] = []
  private static let maxKeptStarts = 64

  /// Implements `observeActivities` (on the main thread).
  static func observeActivitiesFromDart(
    _ handler: @escaping (String) -> Void, engineId: Int64
  ) {
    onMain {
      startWatching()
      activityHandlers[engineId] = handler
      guard !backgroundEngines.contains(engineId) else { return }
      let kept = keptStarts
      keptStarts.removeAll()
      kept.forEach { handler("started:\($0)") }
    }
  }

  /// Reports a start once; kept until an app engine observes.
  static func reportStarted(_ id: String) {
    guard startedIds.insert(id).inserted else { return }
    if !activityHandlers.keys.contains(where: { !backgroundEngines.contains($0) }) {
      keptStarts.append(id)
      if keptStarts.count > maxKeptStarts { keptStarts.removeFirst() }
    }
    emitLifecycle("started:\(id)")
  }

  private static func emitLifecycle(_ event: String) {
    activityHandlers.values.forEach { $0(event) }
  }

  // MARK: - Push tokens

  /// Token handlers by engine. (Internal for tests.)
  static var tokenHandlers: [Int64: (String) -> Void] = [:]
  /// The current token of each kind as JSON, by `pushToStart` or activity id.
  private static var currentTokens: [String: String] = [:]
  private static var pushToStartTask: Task<Void, Never>?

  /// Implements `observeTokens` (on the main thread).
  static func observeTokensFromDart(_ handler: @escaping (String) -> Void, engineId: Int64) {
    onMain {
      startWatching()
      watchPushToStartTokens()
      tokenHandlers[engineId] = handler
      currentTokens.values.forEach(handler)
    }
  }

  /// Reports a token (`fields`) as the current one of `kind` (`pushToStart`
  /// or the activity id), unless it is already.
  static func reportToken(kind: String, _ fields: [String: Any]) {
    guard let json = jsonString(fields), currentTokens[kind] != json else { return }
    currentTokens[kind] = json
    tokenHandlers.values.forEach { $0(json) }
  }

  /// Stops watching the push tokens of the activity `id`, and tells Dart
  /// that its token is gone.
  static func forgetToken(of id: String) {
    tokenTasks.removeValue(forKey: id)?.cancel()
    guard currentTokens.removeValue(forKey: id) != nil,
      let json = jsonString(["type": "activity", "update": id])
    else { return }
    tokenHandlers.values.forEach { $0(json) }
  }

  /// Watches the push tokens of `activity`, starting with its current one.
  /// Only activities started with push updates get tokens.
  @available(iOS 16.2, *)
  private static func watchTokens(_ activity: Activity<LiveUpdatesAttributes>) {
    let id = activity.id
    guard tokenTasks[id] == nil,
      activity.activityState != .ended, activity.activityState != .dismissed
    else { return }
    let key = activity.attributes.key
    let report: (Data) -> Void = { token in
      var fields: [String: Any] = ["type": "activity", "value": token.hexString, "update": id]
      fields["key"] = key
      reportToken(kind: id, fields)
    }
    if let token = activity.pushToken { report(token) }
    tokenTasks[id] = Task {
      for await token in activity.pushTokenUpdates {
        await MainActor.run { report(token) }
      }
    }
  }

  /// Watches push-to-start tokens (iOS 17.2+), starting with the current
  /// one. Started when Dart first asks for tokens: apps that do not use
  /// push-to-start never ask the system for one.
  private static func watchPushToStartTokens() {
    guard #available(iOS 17.2, *), pushToStartTask == nil else { return }
    let report: (Data) -> Void = { token in
      reportToken(kind: "pushToStart", ["type": "pushToStart", "value": token.hexString])
    }
    if let token = Activity<LiveUpdatesAttributes>.pushToStartToken { report(token) }
    pushToStartTask = Task {
      for await token in Activity<LiveUpdatesAttributes>.pushToStartTokenUpdates {
        await MainActor.run { report(token) }
      }
    }
  }

  // MARK: - Taps

  /// Tap handlers by engine. (Internal for tests.)
  static var tapHandlers: [Int64: (String) -> Void] = [:]
  /// Taps that no app engine has taken yet, oldest first. (Internal for
  /// tests.)
  static var pendingTaps: [String] = []
  private static let maxPendingTaps = 16
  /// The launch tap. (Internal for tests.)
  static var launchTapJson: String?
  /// Whether the launch is decided: the launch tap, if any, came, and later
  /// taps go to `observeTaps`. (Internal for tests.)
  static var launchDecided = false
  /// Until when a tap can still be the launch tap. (Internal for tests.)
  static var launchWindowEnd = Date.distantFuture
  /// Dart calls of `launchTap` waiting for the launch to be decided, with
  /// their engines. (Internal for tests.)
  static var launchTapWaiters: [(engineId: Int64, handler: (String) -> Void)] = []
  /// How long after the plugin registered a tap can still be the launch
  /// tap, while the app has not been active (as when the system launched
  /// the app in the background).
  static let launchWindow: TimeInterval = 5

  /// URL scheme used by the widget's `widgetURL`:
  /// `liveupdates-<app bundle id>://tap?activity=<id>` (layout files of
  /// version 3 and later), or `tap?route=<percent-encoded route>` (older
  /// ones). It is unique per app; `create ios` registers it in Info.plist.
  static var tapScheme: String { "liveupdates-" + (Bundle.main.bundleIdentifier ?? "") }

  /// Implements `observeTaps` (on the main thread).
  static func observeTapsFromDart(_ handler: @escaping (String) -> Void, engineId: Int64) {
    onMain {
      tapHandlers[engineId] = handler
      guard !backgroundEngines.contains(engineId) else { return }
      let pending = pendingTaps
      pendingTaps.removeAll()
      pending.forEach(handler)
    }
  }

  /// Implements `launchTap` (on the main thread). Dart may run before the
  /// scene connects and hands over the launch URL, so the answer waits until
  /// the launch is decided.
  static func launchTapFromDart(_ handler: @escaping (String) -> Void, engineId: Int64) {
    onMain {
      startWatching()
      if launchDecided {
        handler(launchTapJson ?? "")
      } else {
        launchTapWaiters.append((engineId: engineId, handler: handler))
      }
    }
  }

  /// Decides the launch: the launch tap no longer changes, and the waiting
  /// `launchTap` calls get it (`""` for none). Called when the launch tap
  /// comes, when the app becomes active, and at the end of the launch
  /// window. (Internal for tests.)
  static func decideLaunch() {
    dispatchPrecondition(condition: .onQueue(.main))
    launchDecided = true
    let waiters = launchTapWaiters
    launchTapWaiters.removeAll()
    let tap = launchTapJson ?? ""
    waiters.forEach { $0.handler(tap) }
  }

  /// Whether a tap URL with only a route is taken. Not when every widget of
  /// the app sends the activity id: such a URL then comes from another app,
  /// which can guess a route more easily than an id, or from an activity
  /// drawn before the app was updated, whose tap only opens the app.
  static let takesRouteTaps = mayTapWithRouteOnly(widgetExtensions)

  /// Whether the layout of one of `widgets` may send only the route: also
  /// without a marked widget, for one without a layout version (before
  /// 0.5.7), and for one with widget files before version 9. Until that
  /// version (0.8.1), `create ios` looked for the older URL in the layout
  /// file only, not in the files next to it.
  static func mayTapWithRouteOnly(_ widgets: [LiveUpdatesWidgetExtension]) -> Bool {
    let marked = widgets.filter(\.marked)
    return marked.isEmpty
      || marked.contains { ($0.layoutVersion ?? 1) < 3 || ($0.templateVersion ?? 1) < 9 }
  }

  /// Returns `true` if `url` is a live_updates URL (a tap or an open-app
  /// press). Every URL of the plugin's scheme is handled here, also one that
  /// is malformed or not for this iOS version: one left unhandled would reach
  /// the app as a deep link, so other apps could inject routes with it.
  @discardableResult
  static func handleURL(_ url: URL) -> Bool {
    guard url.scheme?.lowercased() == tapScheme.lowercased() else { return false }
    guard #available(iOS 16.2, *) else { return true }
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
      queueAction(activity, actionId: action, openApp: true)
      return true
    }
    guard url.host == "tap" else { return true }
    // URL schemes are not authenticated: only deliver taps of the app's own
    // activities, with their own route, so other apps cannot inject routes.
    // Not a scheduled activity: it is not shown yet.
    let shown = Activity<LiveUpdatesAttributes>.activities.filter { !isPending($0) }
    let activity: Activity<LiveUpdatesAttributes>?
    if let id = item("activity") {
      activity = shown.first { $0.id == id }
    } else if takesRouteTaps, let route = item("route") {
      // Layout files before version 3 only send the route: the activity
      // that shows it.
      activity = shown.first { $0.content.state.route == route }
    } else {
      if item("route") != nil { logIgnoredRouteTap() }
      return true
    }
    guard let activity else { return true }
    var tap: [String: Any] = ["update": activity.id]
    tap["key"] = activity.attributes.key
    tap["route"] = activity.content.state.route
    if let json = jsonString(tap) { deliverTap(json) }
    return true
  }

  /// Tells the developer why `onTap` does not get a tap: a Swift file that
  /// `create ios` does not look at may still use the older tap URL.
  private static func logIgnoredRouteTap() {
    #if DEBUG
      NSLog(
        "live_updates: A tap URL with only a route was not reported to LiveUpdates.onTap. "
          + "If it is from your widget, replace .widgetURL(state.liveUpdatesTapURL) with "
          + ".widgetURL(state.liveUpdatesTapURL(activityID: context.activityID)).")
    #endif
  }

  /// The launch tap: the first tap before the app was active, within the
  /// launch window. Any other tap goes to `observeTaps`, so none is lost.
  /// Neither whether the app already listens to taps nor whether it calls
  /// `launchTap` matters, so the result does not depend on how fast the app
  /// starts.
  static func deliverTap(_ tap: String) {
    if !launchDecided && Date() < launchWindowEnd {
      launchTapJson = tap
      decideLaunch()
      return
    }
    // The window may have passed while the app was suspended.
    if !launchDecided { decideLaunch() }
    let appObserves = tapHandlers.keys.contains { !backgroundEngines.contains($0) }
    if !appObserves {
      pendingTaps.append(tap)
      if pendingTaps.count > maxPendingTaps { pendingTaps.removeFirst() }
    }
    tapHandlers.values.forEach { $0(tap) }
  }

  // MARK: - Button presses

  private static var actionHandler: ((String) -> Void)?
  /// Activities whose presses Dart takes; `nil` for all (`onAction`). Other
  /// presses stay queued for the background handler.
  private static var actionFilter: Set<String>?
  /// Activities whose presses wait for a paused Dart listener (`nil` for
  /// all, empty for none): while the app is active they stay queued for it,
  /// not for the background handler.
  private static var actionHeld: Set<String>? = []
  private static var actionEngine: Int64 = 0
  /// The most queued presses of buttons that open the app, per activity.
  private static let maxOpenAppPresses = 5
  /// The most queued presses, the latest kept (as on Android), so that
  /// presses nothing takes (no background handler, a paused listener) do not
  /// pile up.
  static let maxQueuedPresses = 100
  /// How long a queued press waits at most (as on Android).
  private static let maxPressAge: TimeInterval = 24 * 60 * 60
  /// How long a press of a button that opens the app may wait for a Dart
  /// listener before `diagnose()` reports it.
  static let openAppPressWait: TimeInterval = 10

  /// Implements `observeActions` (on the main thread).
  static func observeActionsFromDart(
    _ handler: @escaping (String) -> Void, activityIds: [String]?, heldIds: [String]?,
    engineId: Int64
  ) {
    onMain {
      startWatching()
      // The background handler gets its presses as arguments: its engine
      // (such as code it shares with the app) must not take the app's
      // listener.
      guard !backgroundEngines.contains(engineId) else { return }
      actionHandler = handler
      actionEngine = engineId
      actionFilter = activityIds.map(Set.init)
      actionHeld = heldIds.map(Set.init)
      drainActions()
      if hasQueuedBackgroundActions { _ = startBackgroundHandler() }
    }
  }

  /// Implements `setActionFilter` (on the main thread).
  static func setActionFilterFromDart(
    _ activityIds: [String]?, heldIds: [String]?, engineId: Int64
  ) {
    onMain {
      guard actionEngine == engineId else { return }
      actionFilter = activityIds.map(Set.init)
      actionHeld = heldIds.map(Set.init)
      drainActions()
      if hasQueuedBackgroundActions { _ = startBackgroundHandler() }
    }
  }

  /// Implements `requeueActions` (on the main thread).
  static func requeueActionsFromDart(_ presses: [String]) {
    onMain {
      var pending = pendingActions
      for press in presses { insertByTime(press, into: &pending) }
      pendingActions = pending
      drainActions()
      if hasQueuedBackgroundActions { _ = startBackgroundHandler() }
    }
  }

  /// Puts `press` before the first queued press made after it (in front
  /// when its time is unknown): presses handed back one at a time, while a
  /// listener is busy, keep the order they were made in.
  private static func insertByTime(_ press: String, into queue: inout [String]) {
    guard let at = pressTime(press) else {
      queue.insert(press, at: 0)
      return
    }
    let index = queue.firstIndex { (pressTime($0) ?? -.infinity) > at } ?? queue.endIndex
    queue.insert(press, at: index)
  }

  /// When `press` was made (milliseconds since 1970), if it says.
  private static func pressTime(_ press: String) -> Double? {
    (pressFields(press)?["at"] as? NSNumber)?.doubleValue
  }

  /// Implements `unobserveActions` (on the main thread).
  static func unobserveActionsFromDart(_ engineId: Int64) {
    onMain {
      guard actionEngine == engineId else { return }
      actionHandler = nil
      actionFilter = nil
      actionHeld = []
      if hasQueuedBackgroundActions { _ = startBackgroundHandler() }
    }
  }

  /// The activity, whether the button opens the app and when it was pressed
  /// (seconds since 1970), or `nil` for a malformed press.
  private static func pressInfo(_ press: String) -> (activity: String, openApp: Bool, at: Double)? {
    guard
      let object = try? JSONSerialization.jsonObject(with: Data(press.utf8)),
      let fields = object as? [String: Any],
      let activity = fields["update"] as? String
    else { return nil }
    let at = (fields["at"] as? NSNumber)?.doubleValue ?? 0
    return (activity, fields["openApp"] as? Bool ?? false, at / 1000)
  }

  /// The latest `maxQueuedPresses` of `presses`, in order: applied as a new
  /// press comes, not to presses handed back.
  static func latestPresses(_ presses: [String]) -> [String] {
    Array(presses.suffix(maxQueuedPresses))
  }

  /// The presses of `presses` (in order) made at most a day before `now`.
  /// Presses without a time, with one after `now` (the device clock was set
  /// back) or not readable stay.
  static func recentPresses(_ presses: [String], now: Date) -> [String] {
    let oldest = now.timeIntervalSince1970 - maxPressAge
    return presses.filter {
      guard let at = (pressFields($0)?["at"] as? NSNumber)?.doubleValue else { return true }
      return at / 1000 >= oldest
    }
  }

  /// A press stored by a version before 0.8.0 (`"<activity id>\n<action
  /// id>"`) in the current form; other presses unchanged.
  static func upgradedPress(_ press: String) -> String {
    guard !press.hasPrefix("{"), let at = press.firstIndex(of: "\n") else { return press }
    return jsonString([
      "id": UUID().uuidString, "update": String(press[..<at]),
      "action": String(press[press.index(after: at)...]),
      "at": Int64(Date().timeIntervalSince1970 * 1000), "openApp": false,
    ]) ?? press
  }

  /// Whether the app's Dart listener takes `press`. Not while the app is in
  /// the background: it could be suspended mid-handler, so the background
  /// handler (which the intent waits for) runs it.
  private static func dartTakes(_ press: String) -> Bool {
    guard actionHandler != nil, UIApplication.shared.applicationState == .active,
      let info = pressInfo(press)
    else { return false }
    guard let filter = actionFilter else { return true }
    return filter.contains(info.activity)
  }

  /// Whether `press` waits for a paused Dart listener of the app, which
  /// gets it when it resumes. Only while the app is active, as for
  /// `dartTakes`.
  private static func dartHolds(_ press: String) -> Bool {
    guard actionHandler != nil, UIApplication.shared.applicationState == .active,
      let info = pressInfo(press)
    else { return false }
    guard let held = actionHeld else { return true }
    return held.contains(info.activity)
  }

  /// Whether the background handler runs `press`: Dart does not take it or
  /// hold it, and its button does not open the app (those wait for Dart).
  private static func forBackground(_ press: String) -> Bool {
    !dartTakes(press) && !dartHolds(press) && !(pressInfo(press)?.openApp ?? false)
  }

  /// Whether `press` is for the background handler and no run took it yet.
  private static func untakenForBackground(_ press: String) -> Bool {
    forBackground(press) && attempts(of: press) == 0
  }

  /// How many runs took `press` (0 for one no run took).
  private static func attempts(of press: String) -> Int {
    (pressFields(press)?["attempts"] as? NSNumber)?.intValue ?? 0
  }

  /// Whether presses wait for the background handler.
  static var hasQueuedBackgroundActions: Bool {
    pendingActions.contains(where: forBackground)
  }

  /// Whether presses that no run took wait for the background handler.
  static var hasUntakenBackgroundActions: Bool {
    pendingActions.contains(where: untakenForBackground)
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

  /// Queues a press. Presses of buttons that open the app (`openApp`) wait
  /// for the app's Dart listener, however long it takes to start; they
  /// never run the background handler. `unlocked`: the system asked for the
  /// unlock first.
  @discardableResult
  static func queueAction(
    _ activityId: String, actionId: String, openApp: Bool, unlocked: Bool = false
  ) -> NSNumber {
    // Only accept presses of buttons the activity actually shows.
    guard #available(iOS 16.2, *),
      let activity = find(activityId), !isPending(activity),
      case let buttons = activity.content.state.actions.filter({ $0.id == actionId }),
      !buttons.isEmpty
    else { return 0 }
    // One that opens the app comes with the unlock in any case.
    guard
      openApp || unlocked
        || mayRunWithoutUnlock(buttons, currentWidgets: hasCurrentWidgets)
    else {
      log(
        hasCurrentWidgets
          ? "A button press was ignored: its button asks for the unlock or opens the app, and the "
            + "press came without the unlock, such as from a live update that has not changed "
            + "since the app was updated."
          : "A button press was ignored: it may need the unlock, and the widget extension is older "
            + "than live_updates 0.8.2 and may not have asked for it. Either \"requiresUnlock\" or "
            + "\"opensApp\" of the button is not true or false, or the button opens the app by now, "
            + "or several buttons have the same id and one of them needs the unlock. Run "
            + "`dart run live_updates:create ios` again.")
      return 0
    }
    let id = UUID().uuidString
    var fields: [String: Any] = [
      "id": id, "update": activityId, "action": actionId,
      "at": Int64(Date().timeIntervalSince1970 * 1000), "openApp": openApp,
    ]
    fields["key"] = activity.attributes.key
    guard let press = jsonString(fields) else { return 0 }
    var pending = pendingActions + [press]
    if openApp {
      // Only the latest few of an activity: older ones are stale.
      let ofActivity = pending.filter {
        guard let info = pressInfo($0) else { return false }
        return info.openApp && info.activity == activityId
      }
      let dropped = Set(ofActivity.dropLast(maxOpenAppPresses))
      pending.removeAll { dropped.contains($0) }
    }
    pendingActions = latestPresses(pending)
    drainActions()
    if openApp {
      DispatchQueue.main.asyncAfter(deadline: .now() + openAppPressWait) {
        warnIfOpenAppPressesWait()
      }
      return 0
    }
    // The intent waits until a run took this press.
    let takes = noteWaitingIntent(id)
    guard takes > 0, startBackgroundHandler().boolValue else {
      waitingIntents.removeValue(forKey: id)
      return 0
    }
    return NSNumber(value: takes)
  }

  /// Whether a press may run that did not come through
  /// `enqueueSecureAction`; `buttons` are all that the activity shows with
  /// its action id.
  ///
  /// With `currentWidgets` (see `widgetsAreCurrent(_:)`), not when one of them
  /// asks for the unlock: a press after the unlock comes through the other
  /// method. An earlier widget may have drawn that button without it, before
  /// the app was updated or before the content changed. Nor when one of them
  /// opens the app: it is a link, so this press is of an earlier drawing too.
  ///
  /// Earlier widget files have one method for both, so not when such a widget
  /// may have drawn one of them without the unlock: one whose flags it could
  /// not read, one that opens the app, or one of several with the same id,
  /// since nothing tells which of them was pressed.
  static func mayRunWithoutUnlock(
    _ buttons: [LiveUpdatesAction], currentWidgets: Bool
  ) -> Bool {
    if buttons.contains(where: \.opensApp) { return false }
    let asks = buttons.contains(where: \.requiresUnlock)
    if currentWidgets { return !asks }
    return buttons.allSatisfy(\.flagsReadable) && (buttons.count == 1 || !asks)
  }

  /// Whether the app's own widget has current files (see
  /// `widgetsAreCurrent(_:)`). (Task-local for tests, which try both.)
  @TaskLocal static var hasCurrentWidgets = widgetsAreCurrent(widgetExtensions)

  /// Whether all of `widgets` have files of version 10 (0.8.2) or later. The
  /// widget reads the content of a push itself, and earlier ones took a
  /// button flag that is not a boolean as `false`. Not without a marked
  /// widget: nothing tells how it reads them.
  static func widgetsAreCurrent(_ widgets: [LiveUpdatesWidgetExtension]) -> Bool {
    let marked = widgets.filter(\.marked)
    return !marked.isEmpty && marked.allSatisfy { ($0.templateVersion ?? 1) >= 10 }
  }

  /// An intent that waits for a run of the background handler to take its
  /// press: until a `LiveUpdatesBackgroundDone` whose `takes` is at least
  /// `takes`, and a run should end by `deadline`.
  struct WaitingIntent {
    let takes: Int
    let deadline: Date
  }

  /// The intents of this process that wait for a run, by the id of their
  /// press. (Internal for tests.)
  static var waitingIntents: [String: WaitingIntent] = [:]

  /// How long after its press a run should end for an intent that waits:
  /// the intent stops waiting after `intentMaxWait`.
  static let intentWait: TimeInterval = 25

  /// How long an intent waits for a run at most
  /// (`LiveUpdatesActionRunner` in `LiveUpdatesActionIntent.swift`).
  static let intentMaxWait: TimeInterval = 30

  /// Notes that the intent of the queued press `id` waits for a run to take
  /// it, and returns the `takes` it waits for, or 0 when the background
  /// handler does not run the press (Dart took it, or holds it). Runs take
  /// the presses no run took first, in the order they were queued.
  static func noteWaitingIntent(_ id: String, now: Date = Date()) -> Int {
    let untaken = pendingActions.filter(untakenForBackground)
    guard let place = untaken.firstIndex(where: { pressId($0) == id }) else { return 0 }
    let takes = takeCount + place + 1
    waitingIntents[id] = WaitingIntent(takes: takes, deadline: now + intentWait)
    return takes
  }

  /// The waiting intents of presses that no run took yet.
  private static var intentsOfUntakenPresses: [WaitingIntent] {
    let untaken = Set(pendingActions.filter(untakenForBackground).compactMap(pressId))
    return waitingIntents.filter { untaken.contains($0.key) }.map { $0.value }
  }

  /// Whether a run that ended starts again: after the handler finished, for
  /// presses still queued for it; after a timeout, only for presses no run
  /// took (one the handler did not finish in time would likely time out
  /// again at once, so it waits for a later run).
  static func runsAgain(timedOut: Bool) -> Bool {
    timedOut ? hasUntakenBackgroundActions : hasQueuedBackgroundActions
  }

  /// The `takes` to post as a run ends and another starts: it ends the
  /// waits of the intents whose presses were taken (handled, or queued again
  /// for a later run), not of those whose presses no run took yet, which
  /// wait for the new run.
  static func takesBeforeNextRun() -> Int {
    let waiting = intentsOfUntakenPresses
    let taken = Set(waitingIntents.keys).subtracting(
      pendingActions.filter(untakenForBackground).compactMap(pressId))
    for id in taken { waitingIntents.removeValue(forKey: id) }
    return min(takeCount, waiting.map { $0.takes - 1 }.min() ?? Int.max)
  }

  /// Forgets the waiting intents: a `takes` of `Int.max` ended their waits.
  static func forgetWaitingIntents() { waitingIntents = [:] }

  /// How long a run may take: at most `limit`, and no longer than the
  /// intents waiting for presses no run took have left, but at least
  /// `minimum`. An intent that stops waiting (`intentMaxWait` after its
  /// press) before a run of `minimum` would end no longer bounds the run:
  /// it cannot keep the app running for it. Presses the run does not finish
  /// in time are queued again, for a later run.
  static func runTime(
    limit: TimeInterval, minimum: TimeInterval, now: Date = Date()
  ) -> TimeInterval {
    let left = intentsOfUntakenPresses.map { $0.deadline.timeIntervalSince(now) }
      .filter { $0 + intentMaxWait - intentWait > minimum }
    return min(limit, max(minimum, left.min() ?? limit))
  }

  /// How many presses of buttons that open the app have waited for a Dart
  /// listener for longer than `openAppPressWait` (for `diagnose()`).
  static var waitingOpenAppPresses: Int {
    let before = Date().timeIntervalSince1970 - openAppPressWait
    return pendingActions.filter {
      guard let info = pressInfo($0) else { return false }
      return info.openApp && info.at <= before
    }.count
  }

  private static func warnIfOpenAppPressesWait() {
    #if DEBUG
      let waiting = waitingOpenAppPresses
      if waiting > 0 {
        NSLog(
          "live_updates: \(waiting) press(es) of buttons that open the app wait for a listener. "
            + "Listen to LiveUpdates.onAction (or LiveUpdate.actions) to receive them.")
      }
    #endif
  }

  /// Drops the queued presses of buttons that open the app for the activity
  /// `id`, which is no longer shown.
  static func dropOpenAppPresses(of id: String) {
    dropOpenAppPresses { $0 == id }
  }

  /// Drops the queued presses of buttons that open the app for activities
  /// other than the `running` ones (after `endAll`).
  static func dropOpenAppPresses(keeping running: Set<String>) {
    dropOpenAppPresses { !running.contains($0) }
  }

  private static func dropOpenAppPresses(where stale: (String) -> Bool) {
    let pending = pendingActions
    let kept = pending.filter {
      guard let info = pressInfo($0), info.openApp else { return true }
      return !stale(info.activity)
    }
    if kept.count != pending.count { pendingActions = kept }
  }

  /// How many times the background handler took queued presses.
  static var takeCount = 0

  /// How many runs of the background handler a press gets before it is
  /// dropped.
  static let maxPressAttempts = 3

  /// Whether this process queued the presses an earlier one left in flight
  /// again. (Internal for tests.)
  static var inFlightRecovered = false

  /// Implements `takeQueuedAction` (on the main thread): the oldest press
  /// for the background handler that no run took, else the oldest one a run
  /// did not finish, kept in `actionsInFlight` until `queuedActionHandled`,
  /// or `nil` when none is left.
  static func takeQueuedActionFromDart() -> String? {
    guard Thread.isMainThread else {
      return DispatchQueue.main.sync { takeQueuedActionFromDart() }
    }
    recoverActionsInFlight()
    takeCount += 1
    var pending = pendingActions
    let count = pending.count
    defer { if pending.count != count { pendingActions = pending } }
    while let index = pending.firstIndex(where: untakenForBackground)
      ?? pending.firstIndex(where: forBackground)
    {
      let press = pending.remove(at: index)
      // A malformed press is dropped.
      guard
        let object = try? JSONSerialization.jsonObject(with: Data(press.utf8)),
        var fields = object as? [String: Any]
      else { continue }
      // Stored presses have both; one handed back by Dart may lack them.
      if (fields["id"] as? String)?.isEmpty != false { fields["id"] = UUID().uuidString }
      if !(fields["at"] is NSNumber) {
        fields["at"] = Int64(Date().timeIntervalSince1970 * 1000)
      }
      fields["attempts"] = ((fields["attempts"] as? NSNumber)?.intValue ?? 0) + 1
      guard let taken = jsonString(fields) else { continue }
      // In flight first: a process that ends in between leaves it in both
      // places, which the next one merges (see requeueActionsInFlight).
      actionsInFlight = actionsInFlight + [taken]
      return taken
    }
    return nil
  }

  /// Implements `queuedActionHandled` (on the main thread): the background
  /// handler finished the press `id` (also when it threw), so it does not
  /// run again.
  static func queuedActionHandledFromDart(_ id: String) {
    guard Thread.isMainThread else {
      return DispatchQueue.main.sync { queuedActionHandledFromDart(id) }
    }
    let inFlight = actionsInFlight
    let left = inFlight.filter { pressId($0) != id }
    if left.count != inFlight.count { actionsInFlight = left }
    // Queued again meanwhile (its run stopped just as the handler finished).
    let pending = pendingActions
    let kept = pending.filter { pressId($0) != id }
    if kept.count != pending.count { pendingActions = kept }
  }

  /// Queues the presses a run took and did not finish (it timed out, or its
  /// process ended) again, after the others, so that a press whose handler
  /// keeps running too long does not hold up the presses queued since. One
  /// that ran `maxPressAttempts` times is dropped. The app's Dart listener
  /// gets the ones it takes at once. On the main thread.
  static func requeueActionsInFlight() {
    let inFlight = actionsInFlight
    guard !inFlight.isEmpty else { return }
    let pending = pendingActions
    let queued = Set(pending.compactMap(pressId))
    var again: [String] = []
    for press in inFlight {
      if let id = pressId(press), queued.contains(id) { continue }
      let attempts = pressFields(press)?["attempts"] as? NSNumber
      if (attempts?.intValue ?? 0) >= maxPressAttempts {
        NSLog(
          "live_updates: A button press was dropped: the background action handler did not "
            + "finish it in \(maxPressAttempts) runs")
        continue
      }
      again.append(press)
    }
    // Queued first: a process that ends in between leaves them in both
    // places.
    pendingActions = pending + again
    actionsInFlight = []
    drainActions()
  }

  /// Queues the presses an earlier process left in flight again, once per
  /// process.
  static func recoverActionsInFlight() {
    guard !inFlightRecovered else { return }
    inFlightRecovered = true
    requeueActionsInFlight()
  }

  private static func pressFields(_ press: String) -> [String: Any]? {
    (try? JSONSerialization.jsonObject(with: Data(press.utf8))) as? [String: Any]
  }

  private static func pressId(_ press: String) -> String? {
    pressFields(press)?["id"] as? String
  }

  /// Implements `takeQueuedActions` (on the main thread).
  static func takeQueuedActionsFromDart() -> [String] {
    // The queue is also written on the main thread (enqueueAction).
    guard Thread.isMainThread else {
      return DispatchQueue.main.sync { takeQueuedActionsFromDart() }
    }
    let pending = pendingActions
    // Presses a Dart listener of the app takes are left to it, and so are
    // presses of buttons that open the app.
    pendingActions = pending.filter { !forBackground($0) }
    takeCount += 1
    return pending.filter(forBackground)
  }
}

extension Data {
  var hexString: String { map { String(format: "%02x", $0) }.joined() }
}
