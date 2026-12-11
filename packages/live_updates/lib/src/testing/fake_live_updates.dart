/// @docImport '../live_updates.dart';
library;

import 'dart:async';

import '../diagnostics.dart';
import '../models.dart';
import '../platform/buffered_broadcast.dart';
import '../platform/latest_value_stream.dart';
import '../platform/live_updates_platform.dart';
import '../platform/observed_broadcast.dart';

/// A call that code under test made through [LiveUpdates], as recorded by
/// [FakeLiveUpdates.calls].
final class FakeLiveUpdatesCall {
  /// Creates a recorded call.
  const FakeLiveUpdatesCall(this.method, [this.arguments = const {}]);

  /// The name of the platform method, such as `start`, `update` or
  /// `schedule` (see [FakeLiveUpdates.calls] for the list).
  final String method;

  /// The arguments by name, such as `id`, `key`, `content` or `at`.
  final Map<String, Object?> arguments;

  /// Equal when the method and the arguments are (lists and maps among
  /// the arguments are compared by their elements).
  @override
  bool operator ==(Object other) =>
      other is FakeLiveUpdatesCall &&
      other.method == method &&
      _deepEquals(other.arguments, arguments);

  @override
  int get hashCode => Object.hash(method, arguments.length);

  @override
  String toString() => 'FakeLiveUpdatesCall($method, $arguments)';
}

bool _deepEquals(Object? a, Object? b) {
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_deepEquals(a[key], b[key])) return false;
    }
    return true;
  }
  return a == b;
}

/// A live update shown by [FakeLiveUpdates], with what the app last did to
/// it.
final class FakeLiveUpdate {
  FakeLiveUpdate._(
    this.id,
    this.key,
    LiveUpdateContent content, {
    required this.pushUpdates,
    required this.iosChannelId,
    required this.remote,
  }) : _contents = [content];

  /// The id that [LiveUpdate.id] reports.
  final String id;

  /// The key it was started with, or `null` for [LiveUpdates.start].
  final String? key;

  /// Whether it was started with `pushUpdates: true`.
  final bool pushUpdates;

  /// The broadcast channel it was started with, if any.
  final String? iosChannelId;

  /// Whether it was started by [FakeLiveUpdates.simulateRemoteStart] or a
  /// schedule rather than by the app.
  final bool remote;

  final List<LiveUpdateContent> _contents;
  LiveUpdateState? _state = LiveUpdateState.active;
  LiveUpdateContent? _finalContent;
  Duration? _dismissAfter;
  bool _ended = false;

  /// The content shown now: the last one started, updated or given as
  /// `finalContent` to [LiveUpdate.end] (except when the update was
  /// dismissed: ending it then removes it and leaves its content).
  LiveUpdateContent get content => _contents.last;

  /// Every content shown, oldest first.
  List<LiveUpdateContent> get contents => List.unmodifiable(_contents);

  /// The state that [LiveUpdate.state] reports, or `null` once it is no
  /// longer shown (ended with `dismissAfter: Duration.zero`, by
  /// [LiveUpdates.endAll], replaced by a new one with the same key, or
  /// swiped away after it ended: [FakeLiveUpdates.simulateState] with
  /// [LiveUpdateState.dismissed]).
  LiveUpdateState? get state => _state;

  /// Whether it ended: by [LiveUpdate.end], [LiveUpdates.endAll], or
  /// [FakeLiveUpdates.simulateState] with [LiveUpdateState.ended]. To check
  /// that the app ended it, look for an `end` call in
  /// [FakeLiveUpdates.calls].
  bool get ended => _ended;

  /// The `finalContent` given to [LiveUpdate.end], if any.
  LiveUpdateContent? get finalContent => _finalContent;

  /// The `dismissAfter` given to [LiveUpdate.end], if any.
  Duration? get dismissAfter => _dismissAfter;

  bool get _running =>
      _state == LiveUpdateState.active || _state == LiveUpdateState.stale;

  /// Stale with ended content, which replaces the content's look.
  bool get _showsEndedContent =>
      _state == LiveUpdateState.stale && content.endedContent != null;

  @override
  String toString() => 'FakeLiveUpdate($id, state: ${_state?.name})';
}

/// A live update scheduled with [LiveUpdates.schedule] on a
/// [FakeLiveUpdates] that has not been shown yet.
final class FakeScheduledLiveUpdate {
  FakeScheduledLiveUpdate._(
    this.key,
    this.content,
    this.at, {
    required this.pushUpdates,
    required this.android,
  });

  /// The key it is shown with.
  final String key;

  /// The content it is shown with.
  final LiveUpdateContent content;

  /// When it is due.
  final DateTime at;

  /// Whether it was scheduled with `pushUpdates: true`.
  final bool pushUpdates;

  /// The Android options it was scheduled with.
  final AndroidScheduleOptions android;

  @override
  String toString() => 'FakeScheduledLiveUpdate(at: $at)';
}

/// An in-memory backend for [LiveUpdates], for widget and unit tests.
///
/// [install] it before the code under test runs. It keeps the live updates
/// and schedules that the app creates, so [LiveUpdates.active],
/// [LiveUpdates.find], [LiveUpdate.state] and the other queries answer as
/// they would on a device. Inspect them with [liveUpdates], [byId], [byKey]
/// and [schedules], or the calls themselves with [calls]. The `simulate`
/// methods stand in for the user, the system and your server: taps, button
/// presses, dismissals, push tokens and remote starts.
///
/// It follows the behavior that both platforms share (where they differ,
/// Android's, which is stricter) and does not model
/// platform limits (such as the number of running Live Activities, or
/// whether Android promotes an update), layouts or how content looks. Set
/// [failure] to test how your code handles a [LiveUpdateException].
///
/// Ids are opaque (`fake-1`, `fake-2`, ...) and differ from keys, as on
/// iOS; on Android an update shown with a key has that key as its id. Find
/// keyed updates by their key ([byKey], [LiveUpdates.find]) rather than
/// by assuming what the id is.
class FakeLiveUpdates extends LiveUpdatesPlatform {
  /// Creates a fake. [clock] gives the current time (defaults to
  /// [DateTime.now]). It is read only when content is shown
  /// ([LiveUpdateContent.endAt]) or scheduled ([LiveUpdates.schedule]):
  /// time does not pass on its own, so move it forward with [simulateState]
  /// and [simulateScheduleDue].
  FakeLiveUpdates({DateTime Function()? clock})
    : _clock = clock ?? DateTime.now {
    _actions = ObservedBroadcast<(String, String)>(
      keyOf: (e) => e.$1,
      attach: (add, keys) {
        _deliverAction = add;
        _actionKeys = keys;
        scheduleMicrotask(_deliverQueuedActions);
      },
      setFilter: (keys) {
        _actionKeys = keys;
        scheduleMicrotask(_deliverQueuedActions);
      },
      detach: () => _deliverAction = null,
      // They were pressed before anything queued since.
      requeue: (presses) => _queuedActions.insertAll(0, presses),
    );
    // Connects the streams now, so events simulated before anything listens
    // are kept for the first listener, as on a device.
    _taps = BufferedBroadcast<String>((add) => _addTap = add)..stream;
    _pushToStart = LatestValueStream<LiveUpdatePushToken>(
      (add) => _addPushToStartToken = add,
    )..stream;
  }

  final DateTime Function() _clock;

  /// What [LiveUpdates.isSupported] returns, and, together with
  /// [permissionGranted], [LiveUpdates.requestPermission]. It does not stop
  /// [LiveUpdates.start] from showing an update: set [failure] to make it
  /// throw, as it does on a device where live updates are turned off.
  bool supported = true;

  /// Whether the user grants the permission when
  /// [LiveUpdates.requestPermission] asks. Like [supported], it only
  /// changes what that call returns.
  bool permissionGranted = true;

  /// [LiveUpdates.canPostPromotedNotifications]. When `true`,
  /// [LiveUpdate.isPromoted] reports every running live update as promoted,
  /// except a stale one with an [LiveUpdateContent.endedContent]: Android
  /// shows that with its ended look, which is not promoted.
  bool promotedNotificationsAllowed = false;

  /// [LiveUpdates.canSchedule]. When `false`, [LiveUpdates.schedule] and
  /// [ScheduledLiveUpdate.reschedule] throw a [LiveUpdateException] with
  /// [LiveUpdateFailure.unsupported], as on iOS before 26.
  bool schedulingSupported = true;

  /// [LiveUpdates.canScheduleExactly].
  bool exactAlarmsAllowed = true;

  /// What [LiveUpdates.openSettings] and [LiveUpdates.openExactAlarmSettings]
  /// return.
  bool canOpenSettings = true;

  /// What [LiveUpdates.diagnose] returns.
  LiveUpdateDiagnostics diagnostics = const LiveUpdateDiagnostics.unsupported();

  /// Called for every recorded call (see [calls]) before it takes effect.
  /// Return an exception to make that call throw it instead, for example
  /// `LiveUpdateException('off', reason: LiveUpdateFailure.disabled)` for
  /// `start`, or `null` to let it run.
  LiveUpdateException? Function(FakeLiveUpdatesCall call)? failure;

  final _calls = <FakeLiveUpdatesCall>[];
  final _updates = <FakeLiveUpdate>[];
  final _schedules = <String, FakeScheduledLiveUpdate>{};
  final _events = StreamController<(String, String)>.broadcast();
  late final BufferedBroadcast<String> _taps;
  late final void Function(String route) _addTap;
  late final LatestValueStream<LiveUpdatePushToken> _pushToStart;
  late final void Function(LiveUpdatePushToken token) _addPushToStartToken;
  final _pushTokens = <String, _TokenStream>{};
  late final ObservedBroadcast<(String, String)> _actions;
  void Function((String, String) press)? _deliverAction;
  Set<String>? _actionKeys;
  final _queuedActions = <(String, String)>[];
  final _backgroundActions = <(String, String)>[];
  int? _backgroundHandler;
  var _nextId = 1;
  LiveUpdatesPlatform? _previous;

  /// Makes this fake the backend of [LiveUpdates]. Undo it with [uninstall],
  /// for example with `addTearDown(fake.uninstall)`.
  void install() {
    _previous ??= LiveUpdatesPlatform.instance;
    LiveUpdatesPlatform.instance = this;
  }

  /// Restores the backend that was in place before [install]. When several
  /// fakes are installed, uninstall them in the reverse order, as
  /// `addTearDown` does.
  ///
  /// Throws a [StateError] when another backend was installed after this
  /// fake and is still in place.
  void uninstall() {
    final previous = _previous;
    if (previous == null) return;
    if (!identical(LiveUpdatesPlatform.instance, this)) {
      throw StateError(
        'Another backend replaced this fake: uninstall that one first.',
      );
    }
    LiveUpdatesPlatform.instance = previous;
    _previous = null;
  }

  /// The calls made through [LiveUpdates], oldest first: `start`,
  /// `startOrUpdate`, `update`, `end`, `endAll`, `schedule`, `reschedule`,
  /// `cancelScheduled`, `cancelAllScheduled`, `requestPermission`,
  /// `openSettings`, `openExactAlarmSettings`, `diagnose`, `preloadIcons`,
  /// `handleRemotePayload` and `setBackgroundActionHandler`. Queries such
  /// as [LiveUpdates.isSupported] or [LiveUpdates.active] are not recorded.
  ///
  /// [LiveUpdates.endAll] records `cancelAllScheduled` (unless
  /// `includeScheduled` is `false`), then `endAll`.
  List<FakeLiveUpdatesCall> get calls => List.unmodifiable(_calls);

  /// The recorded calls of [method].
  List<FakeLiveUpdatesCall> callsTo(String method) => [
    for (final c in _calls)
      if (c.method == method) c,
  ];

  /// Forgets the recorded [calls].
  void clearCalls() => _calls.clear();

  /// Every live update shown since the fake was created, oldest first,
  /// including ones that are no longer shown ([FakeLiveUpdate.state] is
  /// `null`).
  List<FakeLiveUpdate> get liveUpdates => List.unmodifiable(_updates);

  /// The live update with [id], if one was shown.
  FakeLiveUpdate? byId(String id) {
    for (final u in _updates) {
      if (u.id == id) return u;
    }
    return null;
  }

  /// The latest live update shown with [key], if any.
  FakeLiveUpdate? byKey(String key) {
    for (final u in _updates.reversed) {
      if (u.key == key) return u;
    }
    return null;
  }

  /// The live updates scheduled and not shown yet, in the order they are due.
  List<FakeScheduledLiveUpdate> get schedules =>
      List.unmodifiable(_schedules.values.toList()..sort(_byTime));

  /// Button presses that no listener took while no background action
  /// handler was registered, oldest first. Each goes to the first listener
  /// that takes it.
  List<LiveUpdateActionEvent> get queuedActions => _events$(_queuedActions);

  /// Button presses that the background action handler would have run,
  /// because no listener took them, oldest first.
  List<LiveUpdateActionEvent> get backgroundActions =>
      _events$(_backgroundActions);

  /// Whether the app registered a background action handler
  /// ([LiveUpdates.setBackgroundActionHandler]). The fake does not run it
  /// (see [backgroundActions]): test the handler by calling it with a
  /// [LiveUpdateActionEvent].
  bool get hasBackgroundActionHandler => _backgroundHandler != null;

  static List<LiveUpdateActionEvent> _events$(List<(String, String)> presses) =>
      [
        for (final (updateId, actionId) in presses)
          LiveUpdateActionEvent(updateId: updateId, actionId: actionId),
      ];

  // Simulations -------------------------------------------------------------

  /// The user taps a live update whose [LiveUpdateContent.route] is
  /// [route]. As on a device, a tap made before anything listens to
  /// [LiveUpdates.onTap] (such as the one that launched the app) is
  /// delivered to the first listener.
  void simulateTap(String route) => _addTap(route);

  /// The user presses the button [actionId] of the live update [updateId].
  /// Returns whether a listener ([LiveUpdates.onAction] or that update's
  /// [LiveUpdate.actions]) took it.
  ///
  /// Otherwise, as on a device, the background action handler runs it when
  /// one is registered (see [backgroundActions]); without one it is queued
  /// (see [queuedActions]) and goes to the first listener that takes it,
  /// before any later press.
  ///
  /// Throws a [StateError] unless the update is running and its content
  /// has a button with [actionId] ([LiveUpdateContent.actions]), and when
  /// it is stale with an [LiveUpdateContent.endedContent], which both
  /// platforms show without buttons.
  bool simulateAction(String updateId, String actionId) {
    final update = byId(updateId);
    if (update == null || !update._running) {
      throw _missing(updateId, 'running');
    }
    if (update._showsEndedContent) {
      throw StateError(
        'A stale live update shows its endedContent, without buttons.',
      );
    }
    if (!update.content.actions.any((a) => a.id == actionId)) {
      throw StateError('The live update has no button with this id.');
    }
    _deliverQueuedActions();
    if (_takes(updateId)) {
      _deliverAction!((updateId, actionId));
      return true;
    }
    (_backgroundHandler != null ? _backgroundActions : _queuedActions).add((
      updateId,
      actionId,
    ));
    return false;
  }

  /// The system or the user changes the state of the live update [id], for
  /// example [LiveUpdateState.dismissed] when the user swipes it away or
  /// [LiveUpdateState.stale] at its [LiveUpdateContent.endAt]. Reported on
  /// [LiveUpdate.states].
  ///
  /// Throws a [StateError] when no live update with [id] is shown, for
  /// [LiveUpdateState.active] or [LiveUpdateState.stale] when it is no
  /// longer running (an ended or dismissed update does not come back), and
  /// for any other state once the user dismissed it (no platform reports a
  /// dismissed update as ended).
  ///
  /// [LiveUpdateState.dismissed] for an update that ended removes it, as
  /// Android does (its state becomes `null`, and nothing is reported; iOS
  /// reports it as dismissed).
  void simulateState(String id, LiveUpdateState state) {
    final update = _requireShown(id);
    if (!update._running &&
        (state == LiveUpdateState.active || state == LiveUpdateState.stale)) {
      throw StateError('An ended or dismissed live update cannot run again.');
    }
    if (update._state == LiveUpdateState.dismissed &&
        state != LiveUpdateState.dismissed) {
      throw StateError('A dismissed live update stays dismissed.');
    }
    if (state == update._state) return; // Platforms report changes only.
    if (update._ended && state == LiveUpdateState.dismissed) {
      update._state = null;
      _closePushTokens(id);
      return;
    }
    update._state = state;
    if (state == LiveUpdateState.ended) update._ended = true;
    if (state == LiveUpdateState.ended || state == LiveUpdateState.dismissed) {
      _closePushTokens(id);
    }
    _events.add((id, state.name));
  }

  /// Your server starts a live update ([LiveUpdates.onStarted] reports it),
  /// as push-to-start does on iOS and a remote payload on Android.
  ///
  /// With a [key], a running update with that key is updated instead (and
  /// not reported on [LiveUpdates.onStarted]). Unlike
  /// [LiveUpdates.startOrUpdate], a remote start also shows an update whose
  /// key the user dismissed.
  ///
  /// [pushUpdates] is `true` by default, as iOS issues a push token
  /// ([simulatePushToken]) to activities that push-to-start started.
  FakeLiveUpdate simulateRemoteStart(
    LiveUpdateContent content, {
    String? key,
    bool pushUpdates = true,
  }) {
    if (key == null) {
      return _show(content, pushUpdates: pushUpdates, remote: true);
    }
    final existing = byKey(key);
    if (existing != null && existing._state == LiveUpdateState.dismissed) {
      existing._state = null;
    }
    return _startOrUpdate(key, content, pushUpdates: pushUpdates, remote: true);
  }

  /// The time of the live update scheduled with [key] comes: it is shown as
  /// [LiveUpdates.startOrUpdate] would show it, and no longer scheduled.
  /// [LiveUpdates.onStarted] reports it only when a new update is shown.
  /// Throws a [StateError] when nothing is scheduled with [key].
  FakeLiveUpdate simulateScheduleDue(String key) {
    final schedule = _schedules.remove(key);
    if (schedule == null) {
      throw StateError('No live update is scheduled with this key.');
    }
    return _startOrUpdate(
      key,
      schedule.content,
      pushUpdates: schedule.pushUpdates,
      remote: true,
    );
  }

  /// The system issues an APNs push token for the live update [id]
  /// ([LiveUpdate.pushTokens]). Throws a [StateError] when no live update
  /// with [id] is running, or when it was not started with
  /// `pushUpdates: true` (the system issues no token then; remote starts
  /// have it by default).
  void simulatePushToken(String id, LiveUpdatePushToken token) {
    final update = byId(id);
    if (update == null || !update._running) {
      throw _missing(id, 'running');
    }
    if (!update.pushUpdates) {
      throw StateError('The live update was started without pushUpdates.');
    }
    _pushTokenStream(id).add(token);
  }

  /// The system issues a push-to-start token
  /// ([LiveUpdates.pushToStartTokens]).
  void simulatePushToStartToken(LiveUpdatePushToken token) =>
      _addPushToStartToken(token);

  // Platform ----------------------------------------------------------------

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<bool> requestPermission() async {
    _record('requestPermission');
    return supported && permissionGranted;
  }

  @override
  Future<bool> canPostPromotedNotifications() async =>
      promotedNotificationsAllowed;

  @override
  Future<bool> isPromoted(String id) async =>
      promotedNotificationsAllowed &&
      switch (byId(id)) {
        final u? => u._running && !u._showsEndedContent,
        null => false,
      };

  @override
  Future<String> start(
    LiveUpdateContent content, {
    bool pushUpdates = false,
    String? iosChannelId,
  }) async {
    _record('start', {
      'content': content,
      'pushUpdates': pushUpdates,
      'iosChannelId': iosChannelId,
    });
    return _show(
      content,
      pushUpdates: pushUpdates,
      iosChannelId: iosChannelId,
    ).id;
  }

  @override
  Future<String> startOrUpdate(
    String key,
    LiveUpdateContent content, {
    bool pushUpdates = false,
    String? iosChannelId,
  }) async {
    _record('startOrUpdate', {
      'key': key,
      'content': content,
      'pushUpdates': pushUpdates,
      'iosChannelId': iosChannelId,
    });
    return _startOrUpdate(
      key,
      content,
      pushUpdates: pushUpdates,
      iosChannelId: iosChannelId,
    ).id;
  }

  @override
  Future<String?> idForKey(String key) async {
    final update = byKey(key);
    return update != null && update._running ? update.id : null;
  }

  @override
  Future<String?> idForKeyIncludingEnded(String key) async {
    final update = byKey(key);
    return update != null &&
            (update._running || update._state == LiveUpdateState.ended)
        ? update.id
        : null;
  }

  @override
  Future<String?> keyForId(String id) async => switch (byId(id)) {
    final u? when u._state != null => u.key,
    _ => null,
  };

  @override
  Future<String?> stateForId(String id) async => byId(id)?._state?.name;

  @override
  Future<String?> stateForKey(String key) async => _shownWithKey(key)?.name;

  @override
  Stream<(String, String)> actions({String? updateId}) =>
      _actions.stream(updateId);

  @override
  Future<void> setBackgroundActionHandler(int dispatcher, int handler) async {
    _record('setBackgroundActionHandler', {
      'dispatcher': dispatcher,
      'handler': handler,
    });
    _backgroundHandler = handler;
  }

  @override
  Future<int?> backgroundActionHandler() async => _backgroundHandler;

  @override
  Future<List<(String, String)>> takeQueuedActions() async {
    final queued = List.of(_backgroundActions);
    _backgroundActions.clear();
    return queued;
  }

  /// Throws a [LiveUpdateException] when the update ended or the user
  /// dismissed it ([simulateState]), as both platforms do.
  @override
  Future<void> update(String id, LiveUpdateContent content) async {
    _record('update', {'id': id, 'content': content});
    final update = byId(id);
    if (update == null || !update._running) {
      throw const LiveUpdateException('The live update is not running.');
    }
    _showContent(update, content);
  }

  @override
  Future<void> end(
    String id, {
    LiveUpdateContent? finalContent,
    Duration? dismissAfter,
  }) async {
    _record('end', {
      'id': id,
      'finalContent': finalContent,
      'dismissAfter': dismissAfter,
    });
    final update = byId(id);
    if (update == null || update._state == null) return;
    update
      .._ended = true
      .._finalContent = finalContent
      .._dismissAfter = dismissAfter;
    if (!update._running) {
      // Already ended, or dismissed: a dismissed one is not shown, and
      // ending it lets its key be shown again (as on Android).
      if (update._state == LiveUpdateState.dismissed) update._state = null;
      if (update._state != null && finalContent != null) {
        update._contents.add(finalContent);
      }
      if (dismissAfter == Duration.zero) update._state = null;
      return;
    }
    if (finalContent != null) update._contents.add(finalContent);
    update._state = LiveUpdateState.ended;
    _closePushTokens(id);
    _events.add((id, LiveUpdateState.ended.name));
    if (dismissAfter == Duration.zero) update._state = null;
  }

  @override
  Future<List<String>> activeIds() async => [
    for (final u in _updates)
      if (u._running) u.id,
  ];

  @override
  Future<List<String>> activeIdsIncludingEnded() async => [
    for (final u in _updates)
      if (u._running || u._state == LiveUpdateState.ended) u.id,
  ];

  @override
  Future<void> preloadIcons(List<String> assets) async =>
      _record('preloadIcons', {'assets': List.of(assets)});

  @override
  Future<void> endAll() async {
    _record('endAll');
    for (final u in _updates) {
      // A dismissed one is forgotten too, so its key shows again (as on
      // both platforms); it was already reported dismissed.
      if (u._state == null) continue;
      final wasRunning = u._running;
      u
        .._ended = true
        .._state = null;
      if (wasRunning) {
        _closePushTokens(u.id);
        _events.add((u.id, LiveUpdateState.ended.name));
      }
    }
  }

  @override
  Stream<(String, String)> get events => _events.stream;

  @override
  Stream<LiveUpdatePushToken> pushTokens(String id) =>
      byId(id)?._running == true
      ? _pushTokenStream(id).values.stream
      : const Stream.empty();

  @override
  Stream<LiveUpdatePushToken> get pushToStartTokens => _pushToStart.stream;

  @override
  Stream<String> get taps => _taps.stream;

  /// Recorded, and returns whether [data] is a live_updates message, as
  /// Android does: a `live_updates_id` and a `live_updates_event` of `end`,
  /// or of `start` or `update` with a `live_updates_content`. It does not
  /// change the fake's live updates: use [simulateRemoteStart] or the
  /// [LiveUpdate] methods for that.
  @override
  Future<bool> handleRemotePayload(Map<String, Object?> data) async {
    _record('handleRemotePayload', {'data': Map.of(data)});
    // Android reads both as text.
    final id = '${data['live_updates_id'] ?? ''}';
    if (id.isEmpty) return false;
    return switch ('${data['live_updates_event'] ?? ''}') {
      'start' || 'update' => data['live_updates_content'] != null,
      'end' => true,
      _ => false,
    };
  }

  @override
  Future<bool> canSchedule() async => schedulingSupported;

  @override
  Future<bool> canScheduleExactly() async => exactAlarmsAllowed;

  @override
  Future<bool> openExactAlarmSettings() async {
    _record('openExactAlarmSettings');
    return canOpenSettings;
  }

  @override
  Future<bool> openSettings() async {
    _record('openSettings');
    return canOpenSettings;
  }

  @override
  Future<LiveUpdateDiagnostics> diagnose({
    String androidChannelId = 'live_updates',
  }) async {
    _record('diagnose', {'androidChannelId': androidChannelId});
    return diagnostics;
  }

  @override
  Future<void> schedule(
    String key,
    LiveUpdateContent content, {
    required DateTime at,
    bool pushUpdates = false,
    AndroidScheduleOptions android = const AndroidScheduleOptions(),
  }) async {
    _record('schedule', {
      'key': key,
      'content': content,
      'at': at,
      'pushUpdates': pushUpdates,
      'android': android,
    });
    _requireScheduling();
    _schedules.remove(key);
    if (!at.isAfter(_clock())) {
      _startOrUpdate(key, content, pushUpdates: pushUpdates, remote: true);
      return;
    }
    _schedules[key] = FakeScheduledLiveUpdate._(
      key,
      content,
      _toMillis(at),
      pushUpdates: pushUpdates,
      android: android,
    );
  }

  @override
  Future<void> reschedule(
    String key, {
    required DateTime at,
    LiveUpdateContent? content,
  }) async {
    _record('reschedule', {'key': key, 'at': at, 'content': content});
    _requireScheduling();
    final old = _schedules.remove(key);
    if (old == null) {
      throw const LiveUpdateException(
        'No live update is scheduled with this key.',
      );
    }
    final shown = content ?? old.content;
    if (!at.isAfter(_clock())) {
      _startOrUpdate(key, shown, pushUpdates: old.pushUpdates, remote: true);
      return;
    }
    _schedules[key] = FakeScheduledLiveUpdate._(
      key,
      shown,
      _toMillis(at),
      pushUpdates: old.pushUpdates,
      android: old.android,
    );
  }

  @override
  Future<List<(String, DateTime)>> scheduled() async => [
    for (final s in schedules) (s.key, s.at),
  ];

  @override
  Future<void> cancelScheduled(String key) async {
    _record('cancelScheduled', {'key': key});
    _schedules.remove(key);
  }

  @override
  Future<void> cancelAllScheduled() async {
    _record('cancelAllScheduled');
    _schedules.clear();
  }

  // Helpers -----------------------------------------------------------------

  void _record(String method, [Map<String, Object?> arguments = const {}]) {
    final call = FakeLiveUpdatesCall(method, Map.unmodifiable(arguments));
    _calls.add(call);
    if (failure?.call(call) case final error?) throw error;
  }

  FakeLiveUpdate _requireShown(String id) => switch (byId(id)) {
    final update? when update._state != null => update,
    _ => throw _missing(id, 'shown'),
  };

  // Ids differ from keys in the fake (as on iOS), so a key passed as an id
  // is the likely mistake: say so.
  StateError _missing(String id, String what) {
    final hint = byKey(id) != null
        ? ' "$id" is a key: pass fake.byKey("$id")!.id instead.'
        : '';
    return StateError('No live update with id "$id" is $what.$hint');
  }

  bool _takes(String updateId) =>
      _deliverAction != null &&
      (_actionKeys == null || _actionKeys!.contains(updateId));

  /// Hands queued presses to the listeners that now take them, in order.
  void _deliverQueuedActions() {
    final queued = List.of(_queuedActions);
    _queuedActions.clear();
    for (final press in queued) {
      _takes(press.$1) ? _deliverAction!(press) : _queuedActions.add(press);
    }
  }

  /// Shows new [content] for a running [update]: it is stale when the
  /// content's end time has passed, else active.
  void _showContent(FakeLiveUpdate update, LiveUpdateContent content) {
    update._contents.add(content);
    final state = _stateFor(content);
    if (state != update._state) {
      update._state = state;
      _events.add((update.id, state.name));
    }
  }

  /// Content past its [LiveUpdateContent.endAt] is shown as stale.
  LiveUpdateState _stateFor(LiveUpdateContent content) =>
      switch (content.endAt) {
        final endAt? when !endAt.isAfter(_clock()) => LiveUpdateState.stale,
        _ => LiveUpdateState.active,
      };

  void _requireScheduling() {
    if (!schedulingSupported) {
      throw const LiveUpdateException(
        'Scheduling live updates is not supported.',
        reason: LiveUpdateFailure.unsupported,
      );
    }
  }

  FakeLiveUpdate _show(
    LiveUpdateContent content, {
    String? key,
    bool pushUpdates = false,
    String? iosChannelId,
    bool remote = false,
  }) {
    final update = FakeLiveUpdate._(
      'fake-${_nextId++}',
      key,
      content,
      pushUpdates: pushUpdates,
      iosChannelId: iosChannelId,
      remote: remote,
    );
    _updates.add(update);
    _events.add((update.id, 'started'));
    if (_stateFor(content) == LiveUpdateState.stale) {
      update._state = LiveUpdateState.stale;
      _events.add((update.id, LiveUpdateState.stale.name));
    }
    return update;
  }

  /// As both platforms: a running update with [key] is updated, a dismissed
  /// one is left alone until the app ends it or calls endAll, and an ended
  /// one is replaced.
  FakeLiveUpdate _startOrUpdate(
    String key,
    LiveUpdateContent content, {
    bool pushUpdates = false,
    String? iosChannelId,
    bool remote = false,
  }) {
    final existing = byKey(key);
    if (existing != null && existing._state != null) {
      if (existing._running) {
        _showContent(existing, content);
        return existing;
      }
      if (existing._state == LiveUpdateState.dismissed && !existing._ended) {
        return existing;
      }
      // Ended and still shown: replaced by the new one.
      existing._state = null;
    }
    return _show(
      content,
      key: key,
      pushUpdates: pushUpdates,
      iosChannelId: iosChannelId,
      remote: remote,
    );
  }

  /// State of the update with [key] as [LiveUpdates.stateOf] reports it: a
  /// running one, else one that ended and is still shown, else a dismissed
  /// one.
  LiveUpdateState? _shownWithKey(String key) {
    final shown = [
      for (final u in _updates)
        if (u.key == key && u._state != null) u._state!,
    ];
    for (final state in const [
      LiveUpdateState.active,
      LiveUpdateState.stale,
      LiveUpdateState.ended,
      LiveUpdateState.dismissed,
    ]) {
      if (shown.contains(state)) return state;
    }
    return null;
  }

  _TokenStream _pushTokenStream(String id) =>
      _pushTokens.putIfAbsent(id, _TokenStream.new);

  void _closePushTokens(String id) =>
      unawaited(_pushTokens.remove(id)?.values.close());

  static int _byTime(FakeScheduledLiveUpdate a, FakeScheduledLiveUpdate b) {
    final byTime = a.at.compareTo(b.at);
    return byTime != 0 ? byTime : a.key.compareTo(b.key);
  }

  static DateTime _toMillis(DateTime at) =>
      DateTime.fromMillisecondsSinceEpoch(at.millisecondsSinceEpoch);
}

/// The push tokens of one live update, connected at once so a token
/// simulated before anything listens reaches the first listener.
class _TokenStream {
  _TokenStream() {
    values = LatestValueStream<LiveUpdatePushToken>((add) => this.add = add)
      ..stream;
  }

  late final LatestValueStream<LiveUpdatePushToken> values;
  late final void Function(LiveUpdatePushToken token) add;
}
