import Flutter
import Foundation

/// Runs the Dart background action handler in a headless engine for presses
/// that no Dart listener of the app takes (all of them while the app is in
/// the background, for example when the system launched it for the press). Looked up by name from `LiveUpdatesBridge`, which does not link
/// Flutter.
@objc(LiveUpdatesBackgroundRunner)
public final class LiveUpdatesBackgroundRunner: NSObject {
  /// Posted when the handler finished (or timed out).
  static let doneNotification = Notification.Name("LiveUpdatesBackgroundDone")
  /// LiveActivityIntent runs get limited background time; stay well below.
  private static let timeout: TimeInterval = 25
  /// A run started again takes at least this long, even when the intents
  /// waiting for it have less time left.
  private static let minimumRun: TimeInterval = 2

  private static var engine: FlutterEngine?
  private static var timeoutWork: DispatchWorkItem?
  /// Counts the runs, so that the end of a run that already stopped (it
  /// timed out just as its handler finished) does not stop the next one.
  /// Read off the main thread by `finish`.
  private static let runLock = NSLock()
  private static var runCount = 0
  private static var currentRun: Int {
    runLock.lock()
    defer { runLock.unlock() }
    return runCount
  }
  static var registrant: ((FlutterPluginRegistry) -> Void)?
  /// True while plugins register on the headless engine.
  static var registeringPlugins = false

  /// Starts the engine (once). Returns whether a handler run is in progress.
  @objc(startWithDispatcher:)
  public static func start(dispatcher: NSNumber) -> NSNumber {
    dispatchPrecondition(condition: .onQueue(.main))
    if engine != nil { return true }
    guard
      let info = FlutterCallbackCache.lookupCallbackInformation(dispatcher.int64Value)
    else { return false }
    // Counted before the handler can run, so that its `finish` names this
    // run.
    runLock.lock()
    runCount += 1
    let run = runCount
    runLock.unlock()
    let engine = FlutterEngine(
      name: "live_updates_background", project: nil, allowHeadlessExecution: true)
    guard engine.run(withEntrypoint: info.callbackName, libraryURI: info.callbackLibraryPath)
    else { return false }
    registeringPlugins = true
    registrant?(engine)
    registeringPlugins = false
    // Also when the app registers no plugins for this engine: the bridge
    // knows it as the background handler's engine, and drops what its
    // isolate registered when it goes away.
    if let registrar = engine.registrar(forPlugin: "LiveUpdatesBackgroundEngine") {
      registrar.publish(LiveUpdatesEngineWatcher(engineId: registrar.engineIdentifier))
      LiveUpdatesBridge.engineAttached(registrar.engineIdentifier, background: true)
    }
    self.engine = engine
    let work = DispatchWorkItem { stop(run: run, timedOut: true) }
    timeoutWork = work
    let runTime = LiveUpdatesBridge.runTime(limit: timeout, minimum: minimumRun)
    DispatchQueue.main.asyncAfter(deadline: .now() + runTime, execute: work)
    return true
  }

  /// Called from Dart when the handler finished.
  @objc public static func finish() {
    let run = currentRun
    DispatchQueue.main.async { stop(run: run, timedOut: false) }
  }

  /// Runs started in a row for presses that arrived as a run finished.
  private static var restarts = 0
  private static let maxRestarts = 3

  /// Shuts the engine down and releases the intents whose presses were taken
  /// (`takes` in the notification). Presses the handler did not finish are
  /// queued again. When the handler finished, presses still queued get a
  /// new run; after a timeout only presses no run took do (see
  /// `LiveUpdatesBridge.runsAgain`). Their intents keep waiting for the new
  /// run, which ends before they stop waiting (see
  /// `LiveUpdatesBridge.runTime`); the others wait for the next press or
  /// listener. Does nothing for a run that already stopped.
  private static func stop(run: Int, timedOut: Bool) {
    // That run already stopped (and maybe another started).
    guard engine != nil, run == currentRun else { return }
    timeoutWork?.cancel()
    timeoutWork = nil
    engine?.destroyContext()
    engine = nil
    LiveUpdatesBridge.requeueActionsInFlight()
    if restarts < maxRestarts, LiveUpdatesBridge.runsAgain(timedOut: timedOut) {
      NotificationCenter.default.post(
        name: doneNotification, object: nil,
        userInfo: ["takes": LiveUpdatesBridge.takesBeforeNextRun()])
      if LiveUpdatesBridge.startBackgroundHandler().boolValue {
        restarts += 1
        return
      }
    }
    restarts = 0
    LiveUpdatesBridge.forgetWaitingIntents()
    NotificationCenter.default.post(
      name: doneNotification, object: nil, userInfo: ["takes": Int.max])
  }
}
