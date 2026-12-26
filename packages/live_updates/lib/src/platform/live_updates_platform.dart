import '../diagnostics.dart';
import '../models.dart';
// dart:ffi based backends are only imported where dart:ffi exists, so the
// package still compiles (as a no-op) for the web.
import 'default_platform_stub.dart'
    if (dart.library.ffi) 'default_platform_native.dart';

/// Native backend used by [LiveUpdates]. Implemented with FFIgen on iOS and
/// JNIgen on Android; [NoopLiveUpdatesPlatform] everywhere else.
///
/// This interface serves the plugin's own implementations and tests. It is
/// not covered by the package's stability promise: its methods and their
/// signatures may change in minor releases. To test code that uses
/// live_updates, use `FakeLiveUpdates` from `package:live_updates/testing.dart`:
/// the members it adds are covered (listed in the package's
/// `doc/testing.md`), the methods of this interface that it implements are
/// not. Custom implementations should extend [NoopLiveUpdatesPlatform], so
/// methods added with a default keep them compiling.
// When adding a method, also implement it in FakeLiveUpdates
// (lib/src/testing/fake_live_updates.dart), which extends this class.
abstract class LiveUpdatesPlatform {
  /// The active backend. Replace in tests with a fake.
  static LiveUpdatesPlatform instance = createDefaultPlatform();

  /// See [LiveUpdates.isSupported].
  Future<bool> isSupported();

  /// See [LiveUpdates.requestPermission].
  Future<bool> requestPermission() => isSupported();

  /// See [LiveUpdates.canPostPromotedNotifications].
  Future<bool> canPostPromotedNotifications() async => false;

  /// See [LiveUpdate.isPromoted].
  Future<bool> isPromoted(String id) async => false;

  /// Starts a live update and returns its id.
  Future<String> start(
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  });

  /// Updates the live update with key [key] or starts one; returns its id,
  /// or `null` when the user dismissed the one with that key (nothing is
  /// shown then).
  Future<String?> startOrUpdate(
    String key,
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  });

  /// Id of the running live update with key [key].
  Future<String?> idForKey(String key);

  /// Id of the running live update with key [key], else of one with that
  /// key that ended and is still shown. Defaults to [idForKey].
  Future<String?> idForKeyIncludingEnded(String key) => idForKey(key);

  /// Key of the live update [id], or `null` when it was started without one.
  Future<String?> keyForId(String id) async => null;

  /// Current state name of the live update [id] (`active`, `stale`, `ended`,
  /// `dismissed`), or `null` when the platform no longer knows it.
  Future<String?> stateForId(String id) async => null;

  /// Current state name of the live update with key [key], as [stateForId].
  Future<String?> stateForKey(String key) async => null;

  /// Button presses, of update [updateId] only when given. Presses go to the
  /// app only while one of these streams is listened to; otherwise the
  /// background action handler runs (except for presses of buttons that open
  /// the app, which wait for a listener).
  Stream<LiveUpdateActionEvent> actions({String? updateId});

  /// Stores the callback handles used to run [LiveUpdates.setBackgroundActionHandler]'s
  /// handler in a headless engine.
  Future<void> setBackgroundActionHandler(int dispatcher, int handler) async {}

  /// Raw callback handle of the background action handler, if registered.
  Future<int?> backgroundActionHandler() async => null;

  /// Removes and returns the presses queued for the background handler.
  /// Used to drop them when the handler is gone; the handler takes one at a
  /// time ([takeQueuedAction]).
  Future<List<LiveUpdateActionEvent>> takeQueuedActions() async => const [];

  /// Takes the oldest press queued for the background handler, or `null`
  /// when none is left. The platform keeps it until [queuedActionHandled]:
  /// a press whose handler did not finish (the run timed out, or the app was
  /// stopped) is queued again, for a few runs at most.
  ///
  /// Defaults to taking them all with [takeQueuedActions] and handing them
  /// out one by one, for platforms that do not keep presses being handled.
  Future<LiveUpdateActionEvent?> takeQueuedAction() async {
    if (_takenAhead.isEmpty) _takenAhead.addAll(await takeQueuedActions());
    return _takenAhead.isEmpty ? null : _takenAhead.removeAt(0);
  }

  final _takenAhead = <LiveUpdateActionEvent>[];

  /// Reports that the background handler finished the press [id] from
  /// [takeQueuedAction] (also when it threw), so it does not run again.
  Future<void> queuedActionHandled(String id) async {}

  /// Signals that the background handler finished.
  Future<void> backgroundActionsDone() async {}

  /// Updates the live update with [id]. Throws [LiveUpdateException] with
  /// [LiveUpdateFailure.ended] when it ended, the user dismissed it or the
  /// platform no longer lists it.
  Future<void> update(String id, LiveUpdateContent content);

  /// Ends the live update with [id].
  Future<void> end(
    String id, {
    LiveUpdateContent? finalContent,
    Duration? dismissAfter,
  });

  /// Ids of live updates currently running (not ended ones that are still
  /// shown: see [activeIdsIncludingEnded]).
  Future<List<String>> activeIds();

  /// Ids of live updates currently shown, also ones that ended and are
  /// still shown. Defaults to [activeIds].
  Future<List<String>> activeIdsIncludingEnded() => activeIds();

  /// The live updates of [activeIds], or with [includeEnded] of
  /// [activeIdsIncludingEnded], each with its key ([keyForId]). The native
  /// backends read both without a break, so that no call ends an update in
  /// between, after which its key is unknown. The default asks for one after
  /// the other.
  Future<List<(String id, String? key)>> activeWithKeys({
    bool includeEnded = false,
  }) async => [
    for (final id
        in await (includeEnded ? activeIdsIncludingEnded() : activeIds()))
      (id, await keyForId(id)),
  ];

  /// See [LiveUpdates.preloadIcons].
  Future<void> preloadIcons(List<String> assets) async {}

  /// Removes the live updates with key [key] at once, running ones and ones
  /// that ended and are still shown, keeping the dismissal of one the user
  /// dismissed (see [LiveUpdates.remove]). The default ends, at once, each
  /// id of [activeIdsIncludingEnded] whose [keyForId] is [key]; when one
  /// step fails, the rest is still done, and then the first error is thrown.
  Future<void> remove(String key) async {
    (Object, StackTrace)? failure;
    var ids = const <String>[];
    try {
      ids = await activeIdsIncludingEnded();
    } on Object catch (error, stackTrace) {
      failure = (error, stackTrace);
    }
    for (final id in ids) {
      try {
        if (await keyForId(id) == key) {
          await end(id, dismissAfter: Duration.zero);
        }
      } on Object catch (error, stackTrace) {
        failure ??= (error, stackTrace);
      }
    }
    if (failure case (final error, final stackTrace)) {
      Error.throwWithStackTrace(error, stackTrace);
    }
  }

  /// Ends every live update of this app. Unless [forgetDismissed], the keys
  /// the user dismissed stay dismissed.
  Future<void> endAll({bool forgetDismissed = false});

  /// Lifecycle events as `(id, event)` as they happen; event is `started`,
  /// `active`, `stale`, `ended` or `dismissed`.
  Stream<(String, String)> get events;

  /// Ids of live updates that started while the process runs. Starts
  /// reported before anything listens are kept for the first listener.
  Stream<String> get startedIds =>
      events.where((e) => e.$2 == 'started').map((e) => e.$1);

  /// Push tokens. A new listener first receives the current token of each
  /// kind (push-to-start, and each running update's), then changes; a token
  /// equal to the current one of its kind is not repeated.
  Stream<LiveUpdateToken> get tokens => const Stream.empty();

  /// Taps after the launch (see [launchTap]). Taps made before anything
  /// listens are kept for the first listener.
  Stream<LiveUpdateTap> get taps;

  /// The tap that launched the app, if one did. Always the same value.
  Future<LiveUpdateTap?> launchTap() async => null;

  /// Applies a remote payload; `false` if it is not a live_updates message.
  Future<bool> handleRemotePayload(Map<String, Object?> data);

  /// See [LiveUpdates.canSchedule].
  Future<bool> canSchedule() async => false;

  /// See [LiveUpdates.canScheduleExactly].
  Future<bool> canScheduleExactly() async => false;

  /// See [LiveUpdates.openExactAlarmSettings].
  Future<bool> openExactAlarmSettings() async => false;

  /// See [LiveUpdates.openSettings].
  Future<bool> openSettings() async => false;

  /// See [LiveUpdates.diagnose].
  Future<LiveUpdateDiagnostics> diagnose({
    String androidChannelId = AndroidLiveUpdateOptions.defaultChannelId,
  }) async => const LiveUpdateDiagnostics.unsupported();

  /// Schedules [content] to be shown with [key] at [at], replacing a
  /// schedule with that key. Shows it now when [at] is not in the future.
  Future<void> schedule(
    String key,
    LiveUpdateContent content, {
    required DateTime at,
    LiveUpdatePush push = LiveUpdatePush.none,
    AndroidScheduleOptions android = const AndroidScheduleOptions(),
  }) async {}

  /// Moves the schedule with [key] to [at], with [content] instead of the
  /// scheduled content when given. Throws [LiveUpdateException] when no
  /// live update with [key] is scheduled.
  Future<void> reschedule(
    String key, {
    required DateTime at,
    LiveUpdateContent? content,
  }) async {}

  /// Scheduled live updates as `(key, time)`.
  Future<List<(String, DateTime)>> scheduled() async => const [];

  /// Cancels the schedule with [key], if any.
  Future<void> cancelScheduled(String key) async {}

  /// Cancels every schedule.
  Future<void> cancelAllScheduled() async {}
}

/// Backend for unsupported platforms: every call succeeds and does nothing.
class NoopLiveUpdatesPlatform extends LiveUpdatesPlatform {
  int _next = 0;

  @override
  Future<bool> isSupported() async => false;

  @override
  Future<String> start(
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async => 'noop-${_next++}';

  @override
  Future<String?> startOrUpdate(
    String key,
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async => key;

  @override
  Future<String?> idForKey(String key) async => null;

  @override
  Stream<LiveUpdateActionEvent> actions({String? updateId}) =>
      const Stream.empty();

  @override
  Future<void> update(String id, LiveUpdateContent content) async {}

  @override
  Future<void> end(
    String id, {
    LiveUpdateContent? finalContent,
    Duration? dismissAfter,
  }) async {}

  @override
  Future<List<String>> activeIds() async => const [];

  @override
  Future<void> endAll({bool forgetDismissed = false}) async {}

  @override
  Stream<(String, String)> get events => const Stream.empty();

  @override
  Stream<LiveUpdateTap> get taps => const Stream.empty();

  @override
  Future<bool> handleRemotePayload(Map<String, Object?> data) async => false;
}
