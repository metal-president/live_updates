/// @docImport '../live_updates.dart';
library;

import 'dart:async';
import 'dart:convert';

import '../diagnostics.dart';
import '../models.dart';
import '../platform/buffered_broadcast.dart';
import '../platform/lifecycle_events.dart';
import '../platform/live_updates_platform.dart';
import '../platform/observed_broadcast.dart';
import '../platform/token_store.dart';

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
    required this.push,
    required this.remote,
  }) : _contents = [content];

  /// The id that [LiveUpdate.id] reports.
  final String id;

  /// The key it was started with, or `null` for [LiveUpdates.start].
  final String? key;

  /// How it receives pushes ([LiveUpdates.start]'s `push`).
  final LiveUpdatePush push;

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
    required this.push,
    required this.android,
  });

  /// The key it is shown with.
  final String key;

  /// The content it is shown with.
  final LiveUpdateContent content;

  /// When it is due.
  final DateTime at;

  /// How it receives pushes once shown ([LiveUpdates.schedule]'s `push`).
  final LiveUpdatePush push;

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
    _actions = ObservedBroadcast<LiveUpdateActionEvent>(
      keyOf: (e) => e.updateId,
      attach: (add, keys, held) {
        _deliverAction = add;
        _actionKeys = keys;
        _heldKeys = held;
        scheduleMicrotask(_deliverQueuedActions);
      },
      setFilter: (keys, held) {
        _actionKeys = keys;
        _heldKeys = held;
        scheduleMicrotask(_deliverQueuedActions);
      },
      detach: () {
        _deliverAction = null;
        _heldKeys = const {};
        scheduleMicrotask(_deliverQueuedActions);
      },
      // In the order they were pressed, as on both platforms.
      requeue: (presses) {
        for (final press in presses) {
          final at = _queuedActions.indexWhere(
            (p) => p.pressedAt.isAfter(press.pressedAt),
          );
          _queuedActions.insert(at < 0 ? _queuedActions.length : at, press);
        }
      },
    );
    // Connects the streams now, so events simulated before anything listens
    // are kept for the first listener, as on a device.
    _taps = BufferedBroadcast<LiveUpdateTap>((add) => _addTap = add)..stream;
    _lifecycle = LifecycleEvents((add) => _addEvent = add)..events;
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
  late final LifecycleEvents _lifecycle;
  late final void Function(String id, String event) _addEvent;
  late final BufferedBroadcast<LiveUpdateTap> _taps;
  late final void Function(LiveUpdateTap tap) _addTap;
  LiveUpdateTap? _launchTap;
  final _tokens = TokenStore((_) {});
  late final ObservedBroadcast<LiveUpdateActionEvent> _actions;
  void Function(LiveUpdateActionEvent press)? _deliverAction;
  Set<String>? _actionKeys;
  // Updates whose presses wait for a paused listener (null: all).
  Set<String>? _heldKeys = const {};
  final _queuedActions = <LiveUpdateActionEvent>[];
  final _backgroundActions = <LiveUpdateActionEvent>[];
  // Presses of buttons that open the app: they never go to the background
  // handler (a subset of _queuedActions).
  final _openAppPresses = <String>{};
  // How many of them wait per update, as on both platforms.
  static const _maxOpenAppPresses = 5;

  /// The most presses that wait, and for how long at most (as on both
  /// platforms).
  static const _maxQueuedPresses = 100;
  static const _maxPressAge = Duration(days: 1);
  // Updates with a new open-app press, whose oldest waiting ones go after
  // the next delivery.
  final _trimOpenAppPressesOf = <String>{};
  var _nextPress = 1;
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
  /// `includeScheduled` is `false`), then `endAll`. [LiveUpdates.remove]
  /// records `cancelScheduled` (unless `includeScheduled` is `false`), then
  /// `end` with `dismissAfter: Duration.zero` for each live update shown
  /// with the key.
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

  /// Button presses that no listener took, oldest first: presses of buttons
  /// that open the app ([LiveUpdateAction.opensApp]), presses that wait for
  /// a paused listener (such as an `await for` loop busy with the previous
  /// press), and others while no background action handler was registered.
  /// Each goes to the first listener that takes it. As on a device, at most
  /// the latest 100 wait, none longer than a day.
  List<LiveUpdateActionEvent> get queuedActions =>
      List.unmodifiable(_queuedActions.where((p) => !_isStale(p)));

  /// Button presses that the background action handler would have run,
  /// because no listener took them, oldest first.
  List<LiveUpdateActionEvent> get backgroundActions =>
      List.unmodifiable(_backgroundActions);

  /// Whether the app registered a background action handler
  /// ([LiveUpdates.setBackgroundActionHandler]). The fake does not run it
  /// (see [backgroundActions]): test the handler by calling it with a
  /// [LiveUpdateActionEvent].
  bool get hasBackgroundActionHandler => _backgroundHandler != null;

  // Simulations -------------------------------------------------------------

  /// The user taps the live update [id] while the app runs
  /// ([LiveUpdates.onTap]). The tap carries the update's key and the
  /// [LiveUpdateContent.route] of the content it shows. As on a device, a
  /// tap made before anything listens is delivered to the first listener.
  ///
  /// Returns the tap. Throws a [StateError] when no live update with [id]
  /// is shown.
  LiveUpdateTap simulateTap(String id) {
    final tap = _tapOf(_requireShown(id));
    _addTap(tap);
    return tap;
  }

  /// The user launches the app by tapping the live update [id]: from now on
  /// [LiveUpdates.launchTap] returns this tap. Throws a [StateError] when no
  /// live update with [id] is shown.
  LiveUpdateTap simulateLaunchTap(String id) =>
      _launchTap = _tapOf(_requireShown(id));

  LiveUpdateTap _tapOf(FakeLiveUpdate update) => LiveUpdateTap(
    updateId: update.id,
    key: update.key,
    route: update.content.route,
  );

  /// The user presses the button [actionId] of the live update [updateId].
  /// Returns whether a listener ([LiveUpdates.onAction] or that update's
  /// [LiveUpdate.actions]) took it.
  ///
  /// Otherwise, as on a device, the background action handler runs it when
  /// one is registered (see [backgroundActions]); without one, while the
  /// only listeners that want it are paused, and always for a button that
  /// opens the app ([LiveUpdateAction.opensApp]), it is queued (see
  /// [queuedActions]) and goes to the first listener that takes it, before
  /// any later press. As on a device, only the latest 5 presses
  /// of an update's buttons that open the app wait, and they are dropped
  /// when the update is no longer shown (dismissed, removed or ended by
  /// [LiveUpdates.endAll]).
  ///
  /// Called by a listener while it gets an earlier press, it returns whether
  /// a listener takes presses of [updateId] at that moment; the press comes
  /// after the presses that were waiting.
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
    final action = update.content.actions
        .where((a) => a.id == actionId)
        .firstOrNull;
    if (action == null) {
      throw StateError('The live update has no button with this id.');
    }
    final press = LiveUpdateActionEvent(
      id: 'fake-press-${_nextPress++}',
      updateId: updateId,
      actionId: actionId,
      key: update.key,
      pressedAt: _clock(),
    );
    // After the presses that wait, in order.
    _queuedActions.add(press);
    // Not while a delivery loop walks the queue: it drops them after.
    if (!_deliveringActions) {
      _dropStalePresses();
      // The latest ones, as on both platforms when a press comes (not when
      // presses are handed back).
      while (_queuedActions.length > _maxQueuedPresses) {
        _openAppPresses.remove(_queuedActions.removeAt(0).id);
      }
    }
    if (action.opensApp) {
      _openAppPresses.add(press.id);
      // Only the latest few of an update wait, as on both platforms: the
      // delivery trims them once listeners have taken theirs.
      _trimOpenAppPressesOf.add(updateId);
    }
    if (_deliveringActions) {
      // Pressed while a listener gets an earlier press: the running
      // delivery hands this one out after the presses before it.
      return _takes(updateId);
    }
    _deliverQueuedActions();
    final taken = _takenPresses.remove(press.id);
    _takenPresses.clear();
    return taken;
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
      _forget(id);
      return;
    }
    update._state = state;
    if (state == LiveUpdateState.ended) update._ended = true;
    if (state == LiveUpdateState.ended || state == LiveUpdateState.dismissed) {
      _forgetToken(id);
    }
    if (state == LiveUpdateState.dismissed) _dropOpenAppPresses(id);
    _addEvent(id, state.name);
  }

  /// Your server starts a live update ([LiveUpdates.onStarted] reports it),
  /// as push-to-start does on iOS and a remote payload on Android.
  ///
  /// With a [key], a running update with that key is updated instead (and
  /// not reported on [LiveUpdates.onStarted]). Unlike
  /// [LiveUpdates.startOrUpdate], a remote start also shows an update whose
  /// key the user dismissed.
  ///
  /// [push] is [LiveUpdatePush.token] by default, as iOS issues a push
  /// token ([simulatePushToken]) to activities that push-to-start started.
  FakeLiveUpdate simulateRemoteStart(
    LiveUpdateContent content, {
    String? key,
    LiveUpdatePush push = LiveUpdatePush.token,
  }) {
    if (key == null) return _show(content, push: push, remote: true);
    final existing = byKey(key);
    if (existing != null && existing._state == LiveUpdateState.dismissed) {
      existing._state = null;
    }
    return _startOrUpdate(key, content, push: push, remote: true);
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
      push: schedule.push,
      remote: true,
    );
  }

  /// The system issues an APNs push token for the live update [id]
  /// ([LiveUpdate.pushTokens], [LiveUpdates.tokens]). Throws a [StateError]
  /// when no live update with [id] is running, or when it was not started
  /// with [LiveUpdatePush.token] (the system issues no token then; remote
  /// starts have it by default).
  void simulatePushToken(String id, LiveUpdatePushToken token) {
    final update = byId(id);
    if (update == null || !update._running) {
      throw _missing(id, 'running');
    }
    if (!update.push.usesToken) {
      throw StateError(
        'The live update was started without LiveUpdatePush.token.',
      );
    }
    _tokens.report(
      LiveUpdateTokenType.activity,
      id,
      LiveUpdateToken(
        type: LiveUpdateTokenType.activity,
        value: token.hex,
        updateId: id,
        key: update.key,
      ),
    );
  }

  /// The system issues a push-to-start token
  /// ([LiveUpdates.pushToStartTokens], [LiveUpdates.tokens]).
  void simulatePushToStartToken(LiveUpdatePushToken token) => _tokens.report(
    LiveUpdateTokenType.pushToStart,
    null,
    LiveUpdateToken(type: LiveUpdateTokenType.pushToStart, value: token.hex),
  );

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
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async {
    _record('start', {'content': content, 'push': push});
    return _show(content, push: push).id;
  }

  /// `null` when the user dismissed the update with [key] ([simulateState]),
  /// as on both platforms.
  @override
  Future<String?> startOrUpdate(
    String key,
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async {
    _record('startOrUpdate', {'key': key, 'content': content, 'push': push});
    final update = _startOrUpdate(key, content, push: push);
    return update._state == LiveUpdateState.dismissed ? null : update.id;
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
  Stream<LiveUpdateActionEvent> actions({String? updateId}) =>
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
  Future<List<LiveUpdateActionEvent>> takeQueuedActions() async {
    final queued = List.of(_backgroundActions);
    _backgroundActions.clear();
    return queued;
  }

  @override
  Future<LiveUpdateActionEvent?> takeQueuedAction() async =>
      _backgroundActions.isEmpty ? null : _backgroundActions.removeAt(0);

  /// Throws a [LiveUpdateException] with [LiveUpdateFailure.ended] when the
  /// update ended, the user dismissed it ([simulateState]) or it is no
  /// longer shown, as both platforms do.
  @override
  Future<void> update(String id, LiveUpdateContent content) async {
    _record('update', {'id': id, 'content': content});
    final update = byId(id);
    if (update == null || !update._running) {
      throw const LiveUpdateException(
        'The live update is not running.',
        reason: LiveUpdateFailure.ended,
      );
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
      if (update._state == null) _forget(id);
      return;
    }
    if (finalContent != null) update._contents.add(finalContent);
    update._state = LiveUpdateState.ended;
    _forgetToken(id);
    _addEvent(id, LiveUpdateState.ended.name);
    if (dismissAfter == Duration.zero) {
      update._state = null;
      _forget(id);
    }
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
  Future<List<(String, String?)>> activeWithKeys({
    bool includeEnded = false,
  }) async => [
    for (final u in _updates)
      if (u._running || (includeEnded && u._state == LiveUpdateState.ended))
        (u.id, u.key),
  ];

  @override
  Future<void> preloadIcons(List<String> assets) async =>
      _record('preloadIcons', {'assets': List.of(assets)});

  @override
  Future<void> endAll({bool forgetDismissed = false}) async {
    _record('endAll', {'forgetDismissed': forgetDismissed});
    for (final u in _updates) {
      // A dismissed one stays dismissed unless forgetDismissed: then its key
      // shows again (as on both platforms); it was already reported
      // dismissed.
      if (u._state == null ||
          (u._state == LiveUpdateState.dismissed && !forgetDismissed)) {
        continue;
      }
      final wasRunning = u._running;
      u
        .._ended = true
        .._state = null;
      _forget(u.id);
      if (wasRunning) _addEvent(u.id, LiveUpdateState.ended.name);
    }
  }

  @override
  Stream<(String, String)> get events => _lifecycle.events;

  @override
  Stream<String> get startedIds => _lifecycle.startedIds;

  @override
  Stream<LiveUpdateToken> get tokens => _tokens.stream;

  @override
  Stream<LiveUpdateTap> get taps => _taps.stream;

  @override
  Future<LiveUpdateTap?> launchTap() async => _launchTap;

  /// Recorded, and returns whether [data] is a live_updates message (one
  /// with a `live_updates_event`), as Android does. As on Android, it throws
  /// a [LiveUpdateException] for such a message that cannot be applied: an
  /// event other than `start`, `update` or `end`, no `live_updates_id`,
  /// `start` or `update` without `live_updates_content`, or content (also
  /// a `null` one) that is not a JSON object. It does not change the fake's
  /// live updates: use [simulateRemoteStart] or the [LiveUpdate] methods
  /// for that.
  @override
  Future<bool> handleRemotePayload(Map<String, Object?> data) async {
    _record('handleRemotePayload', {'data': Map.of(data)});
    // Without live_updates_event it is not a live_updates message.
    if (!data.containsKey('live_updates_event')) return false;
    // As on Android, a live_updates message that cannot be applied fails,
    // changes nothing, and the error does not quote it. Android reads the
    // values as text (a null value as the text "null").
    final event = '${data['live_updates_event']}';
    if (event != 'start' && event != 'update' && event != 'end') {
      throw const LiveUpdateException(
        'live_updates_event is not start, update or end',
      );
    }
    if ('${data['live_updates_id'] ?? ''}'.isEmpty) {
      throw const LiveUpdateException('live_updates_id is missing');
    }
    if (!data.containsKey('live_updates_content')) {
      if (event == 'end') return true;
      throw const LiveUpdateException('live_updates_content is missing');
    }
    if (!_isJsonObject(data['live_updates_content'])) {
      throw const LiveUpdateException(
        'live_updates_content is not a JSON object',
      );
    }
    return true;
  }

  /// Whether remote [content] is a JSON object (a map, or its text).
  static bool _isJsonObject(Object? content) {
    if (content == null) return false;
    if (content is Map) return true;
    try {
      return jsonDecode('$content') is Map;
    } on FormatException {
      return false;
    }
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
    String androidChannelId = AndroidLiveUpdateOptions.defaultChannelId,
  }) async {
    _record('diagnose', {'androidChannelId': androidChannelId});
    return diagnostics;
  }

  @override
  Future<void> schedule(
    String key,
    LiveUpdateContent content, {
    required DateTime at,
    LiveUpdatePush push = LiveUpdatePush.none,
    AndroidScheduleOptions android = const AndroidScheduleOptions(),
  }) async {
    _record('schedule', {
      'key': key,
      'content': content,
      'at': at,
      'push': push,
      'android': android,
    });
    _requireScheduling();
    if (push.channelId != null) {
      // As on iOS, where a scheduled activity cannot join a channel.
      throw const LiveUpdateException(
        'A scheduled live update cannot join a broadcast channel.',
        reason: LiveUpdateFailure.unsupported,
      );
    }
    _schedules.remove(key);
    if (!at.isAfter(_clock())) {
      _startOrUpdate(key, content, push: push, remote: true);
      return;
    }
    _schedules[key] = FakeScheduledLiveUpdate._(
      key,
      content,
      _toMillis(at),
      push: push,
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
      _startOrUpdate(key, shown, push: old.push, remote: true);
      return;
    }
    _schedules[key] = FakeScheduledLiveUpdate._(
      key,
      shown,
      _toMillis(at),
      push: old.push,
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

  bool _holds(String updateId) =>
      _deliverAction != null &&
      (_heldKeys == null || _heldKeys!.contains(updateId));

  // Presses handed to a listener while simulateAction runs (it returns
  // whether its press was taken).
  final _takenPresses = <String>{};
  var _deliveringActions = false;

  /// Hands queued presses to the listeners that now take them, in order,
  /// and those that no listener wants to the background action handler.
  /// Each leaves the queue just before it goes, so a press simulated while
  /// a listener gets one (an awaited `first` resumes inside the delivery)
  /// comes after the rest.
  void _deliverQueuedActions() {
    if (_deliveringActions) return; // The running loop gets to it.
    _dropStalePresses();
    _deliveringActions = true;
    try {
      var i = 0;
      while (i < _queuedActions.length) {
        final press = _queuedActions[i];
        if (_isStale(press)) {
          _queuedActions.removeAt(i);
          _openAppPresses.remove(press.id);
        } else if (_takes(press.updateId)) {
          _queuedActions.removeAt(i);
          _openAppPresses.remove(press.id);
          _takenPresses.add(press.id);
          _deliverAction!(press);
        } else if (_backgroundHandler != null &&
            !_openAppPresses.contains(press.id) &&
            !_holds(press.updateId)) {
          _queuedActions.removeAt(i);
          _backgroundActions.add(press);
        } else {
          i++;
        }
      }
    } finally {
      _deliveringActions = false;
      _keepLatestOpenAppPresses();
      _dropStalePresses();
    }
  }

  /// Drops the waiting presses older than a day, as both platforms do.
  void _dropStalePresses() {
    _queuedActions.removeWhere((p) {
      final stale = _isStale(p);
      if (stale) _openAppPresses.remove(p.id);
      return stale;
    });
  }

  /// Whether [press] waited longer than a day.
  bool _isStale(LiveUpdateActionEvent press) =>
      press.pressedAt.isBefore(_clock().subtract(_maxPressAge));

  /// Drops the oldest waiting presses of buttons that open the app beyond
  /// the most, for the updates with a new one (as both platforms do when
  /// such a press comes; presses handed back stay).
  void _keepLatestOpenAppPresses() {
    for (final updateId in _trimOpenAppPressesOf) {
      final waiting = [
        for (final p in _queuedActions)
          if (p.updateId == updateId && _openAppPresses.contains(p.id)) p,
      ];
      for (var i = 0; i < waiting.length - _maxOpenAppPresses; i++) {
        _queuedActions.remove(waiting[i]);
        _openAppPresses.remove(waiting[i].id);
      }
    }
    _trimOpenAppPressesOf.clear();
  }

  /// The update [id] is no longer shown: its token and the queued presses
  /// of its buttons that open the app go (other presses stay for a listener
  /// or the background handler, as on both platforms).
  void _forget(String id) {
    _forgetToken(id);
    _dropOpenAppPresses(id);
  }

  void _forgetToken(String id) =>
      _tokens.report(LiveUpdateTokenType.activity, id, null);

  void _dropOpenAppPresses(String id) => _queuedActions.removeWhere(
    (p) => p.updateId == id && _openAppPresses.remove(p.id),
  );

  /// Shows new [content] for a running [update]: it is stale when the
  /// content's end time has passed, else active.
  void _showContent(FakeLiveUpdate update, LiveUpdateContent content) {
    update._contents.add(content);
    final state = _stateFor(content);
    if (state != update._state) {
      update._state = state;
      _addEvent(update.id, state.name);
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
    LiveUpdatePush push = LiveUpdatePush.none,
    bool remote = false,
  }) {
    final update = FakeLiveUpdate._(
      'fake-${_nextId++}',
      key,
      content,
      push: push,
      remote: remote,
    );
    _updates.add(update);
    _addEvent(update.id, 'started');
    if (_stateFor(content) == LiveUpdateState.stale) {
      update._state = LiveUpdateState.stale;
      _addEvent(update.id, LiveUpdateState.stale.name);
    }
    return update;
  }

  /// As both platforms: a running update with [key] is updated, a dismissed
  /// one is left alone (and returned) until the app ends it or calls endAll
  /// with forgetDismissed, and an ended one is replaced.
  FakeLiveUpdate _startOrUpdate(
    String key,
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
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
      _forget(existing.id);
    }
    return _show(content, key: key, push: push, remote: remote);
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

  static int _byTime(FakeScheduledLiveUpdate a, FakeScheduledLiveUpdate b) {
    final byTime = a.at.compareTo(b.at);
    return byTime != 0 ? byTime : a.key.compareTo(b.key);
  }

  static DateTime _toMillis(DateTime at) =>
      DateTime.fromMillisecondsSinceEpoch(at.millisecondsSinceEpoch);
}
