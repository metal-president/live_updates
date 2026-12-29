import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;

import 'background.dart';
import 'diagnostics.dart';
import 'log_id.dart';
import 'models.dart';
import 'platform/live_updates_platform.dart';

/// A live update that is running, or one that ended and is still shown
/// (from [LiveUpdates.find] or [LiveUpdates.active] with `includeEnded`).
final class LiveUpdate {
  LiveUpdate._(this.id, [this.key]);

  /// Platform identifier (ActivityKit activity id or notification id).
  final String id;

  /// The key given to [LiveUpdates.startOrUpdate], or set by the server when
  /// it started the update (push-to-start `attributes.key` on iOS,
  /// `live_updates_id` on Android). `null` for [LiveUpdates.start].
  ///
  /// Send it to your server with the update's push tokens so the server can
  /// address the update by your own id on both platforms. Keys appear in
  /// notification data and push payloads: do not put secrets in them.
  final String? key;

  LiveUpdatesPlatform get _platform => LiveUpdatesPlatform.instance;

  /// The queue of calls to this update (see [LiveUpdates]).
  String get _queue => key ?? id;

  /// Replaces the shown content. Throws a [LiveUpdateException] when the
  /// update has ended, the user dismissed it or the system no longer lists
  /// it ([LiveUpdateFailure.ended]), and on Android also while notifications
  /// are turned off for the app or for its channel
  /// ([LiveUpdateFailure.disabled]).
  ///
  /// On iOS the system drops content over ActivityKit's 4 KB limit without an
  /// error: this returns normally, and the old content and its buttons stay.
  ///
  /// Calls to one update run in the order they are made, also when they are
  /// not awaited (see [LiveUpdates]).
  Future<void> update(LiveUpdateContent content) =>
      _CallOrder.current.run(_queue, () => _platform.update(id, content));

  /// Ends the update. [finalContent] (or, without it, the content shown last)
  /// stays visible for [dismissAfter], at most four hours, which is also the
  /// default when [dismissAfter] is `null`; `Duration.zero` removes it
  /// immediately. It shows no buttons or running timers (nor timer or
  /// stopwatch metrics, nor the bar of a countdown with a start); a paused
  /// timer stays. On iOS it stays on the Lock Screen (the system may
  /// remove it earlier). On Android it becomes a regular notification that
  /// is no longer ongoing or promoted; the user can swipe it away, and its
  /// removal is not reported as [LiveUpdateState.dismissed]. Below Android
  /// 8.0 the system cannot remove it later: there only [finalContent] stays,
  /// until the user dismisses it.
  ///
  /// On iOS the system drops a [finalContent] over ActivityKit's 4 KB limit
  /// without an error: this returns normally, but the update does not end and
  /// keeps its buttons. Keep [finalContent] small, or leave it out; calling
  /// this again that way ends it.
  Future<void> end({LiveUpdateContent? finalContent, Duration? dismissAfter}) =>
      _CallOrder.current.run(
        _queue,
        () => _platform.end(
          id,
          finalContent: finalContent,
          dismissAfter: dismissAfter,
        ),
      );

  /// Whether Android promoted this update to a Live Update (status bar chip,
  /// top of the shade and Lock Screen) as it is shown now.
  ///
  /// This is the system's actual decision: besides the permission reported by
  /// [LiveUpdates.canPostPromotedNotifications], it depends on the promotion
  /// requirements (such as [AndroidLiveUpdateMode.liveUpdate] and a title),
  /// the user's settings and device maker criteria. `false` when the update
  /// is not shown, below Android 16 and on other platforms.
  ///
  /// It reflects the notification as the system currently lists it. The
  /// system decides on promotion after the notification is posted and updates
  /// its list asynchronously, so this may be `false` for a moment right after
  /// [LiveUpdates.start] or [update].
  ///
  /// Waits for earlier calls to this update (see [LiveUpdates]).
  Future<bool> isPromoted() =>
      _CallOrder.current.read(_queue, () => _platform.isPromoted(id));

  /// The current state of this live update, or `null` when the platform no
  /// longer knows it (it ended and is no longer shown, or was never shown).
  /// Use it to set up your UI, for example after an app restart, and [states]
  /// for later changes.
  ///
  /// [LiveUpdateState.ended] means it ended and is still shown (see
  /// [end]). [LiveUpdateState.dismissed] is reported until the app ends the
  /// update, calls [LiveUpdates.endAll] with `forgetDismissed: true` or a
  /// remote `start` shows its key again (the plugin remembers the dismissal,
  /// see [LiveUpdates.startOrUpdate]).
  ///
  /// Waits for earlier calls to this update (see [LiveUpdates]), so after
  /// [end] it is not the state from before.
  Future<LiveUpdateState?> state() async => switch (await _CallOrder.current
      .read(_queue, () => _platform.stateForId(id))) {
    final name? => _stateFromName(name),
    null => null,
  };

  /// The state of this live update: first its current state (as [state]
  /// reports it, unless a change arrives first), then each change, such as
  /// the user dismissing it or the update becoming stale at
  /// [LiveUpdateContent.endAt]. A state is not repeated.
  ///
  /// Nothing comes for an update the platform no longer knows (see
  /// [state]).
  Stream<LiveUpdateState> get states => Stream.multi((controller) {
    LiveUpdateState? last;
    void emit(LiveUpdateState state) {
      if (state == last) return;
      last = state;
      controller.add(state);
    }

    // Each change and each read of the current state counts; a read only
    // while nothing came after it.
    var turn = 0;
    void read() {
      final mine = ++turn;
      _platform.stateForId(id).then((name) {
        final state = name == null ? null : _stateFromName(name);
        if (mine == turn && state != null) emit(state);
      }, onError: controller.addError);
    }

    // Listens before reading the current state, so a change made in
    // between is not missed; the current state no longer counts then.
    final subscription = _platform.events.where((e) => e.$1 == id).listen((e) {
      // Started again (on Android a keyed update keeps its id): only the
      // start is reported, so its state is read.
      if (e.$2 == 'started') return read();
      final state = _stateFromName(e.$2);
      if (state == null) return;
      turn++;
      emit(state);
    }, onError: controller.addError);
    read();
    controller.onCancel = subscription.cancel;
  });

  /// Presses of this update's buttons ([LiveUpdateContent.actions]).
  ///
  /// While this is listened to, this update's presses go to the app instead
  /// of the background action handler. Presses of other updates go to
  /// [LiveUpdates.onAction] if it is listened to, else to the background
  /// handler. As [LiveUpdates.onAction], it gets no presses inside the
  /// background action handler.
  Stream<LiveUpdateActionEvent> get actions {
    warnIfListeningInBackground();
    return _platform.actions(updateId: id);
  }

  /// Per-activity APNs push tokens (iOS only; elsewhere the stream is empty
  /// and done at once). A new listener first receives the current token, if
  /// one is known. Requires starting with [LiveUpdatePush.token]. The
  /// stream is done once the update ends or is dismissed.
  /// [LiveUpdates.tokens] has the tokens of every update in one stream.
  Stream<LiveUpdatePushToken> get pushTokens => Stream.multi((controller) {
    late final StreamSubscription<Object?> tokens;
    late final StreamSubscription<Object?> ends;
    var closed = false;
    Future<void> close() async {
      if (closed) return;
      closed = true;
      await Future.wait([tokens.cancel(), ends.cancel()]);
      await controller.close();
    }

    // Not after the stream is done (the state read can fail later).
    void addError(Object error, StackTrace stack) {
      if (!closed) controller.addError(error, stack);
    }

    ends = _platform.events
        .where((e) => e.$1 == id && (e.$2 == 'ended' || e.$2 == 'dismissed'))
        .listen((_) => close());
    tokens = _platform.tokens
        .where(
          (t) => t.type == LiveUpdateTokenType.activity && t.updateId == id,
        )
        .listen(
          (t) => controller.add(LiveUpdatePushToken(t.value)),
          onError: addError,
          // No more tokens (none on Android).
          onDone: close,
        );
    // One that already ended gets no more tokens.
    _platform.stateForId(id).then((name) {
      if (name == null || name == 'ended' || name == 'dismissed') close();
    }, onError: addError);
    controller.onCancel = () => Future.wait([tokens.cancel(), ends.cancel()]);
  });

  @override
  bool operator ==(Object other) => other is LiveUpdate && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  // The key may be your own id, such as an order number: keep it out of logs
  // (on Android it is the id of an update started with a key).
  String toString() => 'LiveUpdate(${logId(id)})';
}

/// A live update scheduled with [LiveUpdates.schedule] that has not been
/// shown yet. It is identified by its [key]: scheduling again with that key
/// replaces it.
final class ScheduledLiveUpdate {
  // The platforms keep the time in milliseconds: local time with that
  // precision makes a handle equal to the one [LiveUpdates.findScheduled]
  // and [LiveUpdates.scheduled] return.
  ScheduledLiveUpdate._(this.key, DateTime at)
    : at = DateTime.fromMillisecondsSinceEpoch(at.millisecondsSinceEpoch);

  /// The key the update is shown with ([LiveUpdate.key] once it is shown).
  final String key;

  /// When the update is shown, in local time to the millisecond.
  final DateTime at;

  LiveUpdatesPlatform get _platform => LiveUpdatesPlatform.instance;

  /// Moves the update to [at] and, when given, replaces its content. With
  /// neither, it is scheduled again unchanged. A time that is not in the
  /// future shows it now.
  ///
  /// On iOS this ends the scheduled Live Activity and requests a new one
  /// (ActivityKit does not change the content of an activity before it
  /// starts), so it must be called while the app is in the foreground.
  ///
  /// Throws [LiveUpdateException] when nothing is scheduled with [key] any
  /// more, for example because it was shown or cancelled.
  Future<ScheduledLiveUpdate> reschedule({
    DateTime? at,
    LiveUpdateContent? content,
  }) async {
    final when = at ?? this.at;
    await _CallOrder.current.run(
      key,
      starts: true,
      () => _platform.reschedule(key, at: when, content: content),
    );
    return ScheduledLiveUpdate._(key, when);
  }

  /// Cancels the update, if it is still scheduled. A live update that was
  /// already shown keeps running: end it with [LiveUpdate.end].
  Future<void> cancel() => LiveUpdates.cancelScheduled(key);

  @override
  bool operator ==(Object other) =>
      other is ScheduledLiveUpdate && other.key == key && other.at == at;

  @override
  int get hashCode => Object.hash(key, at);

  @override
  // The key may be your own id, such as an order number: keep it out of logs.
  String toString() => 'ScheduledLiveUpdate(at: $at)';
}

LiveUpdateState? _stateFromName(String name) => switch (name) {
  'active' => LiveUpdateState.active,
  'stale' => LiveUpdateState.stale,
  'ended' => LiveUpdateState.ended,
  'dismissed' => LiveUpdateState.dismissed,
  _ => null,
};

/// Entry point of the plugin.
///
/// Calls that change one live update run one after another, in the order
/// they are made, also when they are not awaited (for example in a stream
/// listener), so the update shows what was sent last: [LiveUpdate.update]
/// and [LiveUpdate.end] of an update, and [startOrUpdate], [remove],
/// [schedule] and [cancelScheduled] with its key. A failed call does not
/// stop the next one, and one that takes longer than 10 seconds no longer
/// holds the ones after it. Calls to other live updates do not wait.
/// [endAll] and [cancelAllScheduled] wait for the calls made before them,
/// and calls made after them wait until they are done.
///
/// Reads wait for the calls made before them too, so they show what those
/// did: [find], [stateOf], [findScheduled], [LiveUpdate.state] and
/// [LiveUpdate.isPromoted] for the calls to that live update, [active] and
/// [scheduled] for all calls. A read holds no call made after it. [active]
/// and [scheduled] leave out what is added while they wait, by such a call or
/// from elsewhere (a push, a schedule that comes due, the background action
/// handler): the next read has it, and [watchActive] and [onStarted] report
/// an update that starts.
/// Streams such as [watchActive] and [LiveUpdate.states] do not wait: they
/// report each change when it happens.
///
/// All of this is for calls in the same isolate. Calls in another one, such
/// as in the background action handler, are not waited for.
abstract final class LiveUpdates {
  static LiveUpdatesPlatform get _platform => LiveUpdatesPlatform.instance;

  /// Whether live updates can be shown on this device right now. Always
  /// `false` below iOS 16.2 and on platforms other than iOS and Android.
  static Future<bool> isSupported() => _platform.isSupported();

  /// Asks for the permission needed to show live updates and returns whether
  /// they can be shown. Android 13+ shows the notification permission prompt;
  /// on iOS Live Activities need no prompt, so this returns [isSupported].
  ///
  /// On Android 13+, while the permission is not granted, it returns `false`
  /// without a prompt when no activity is attached to the Flutter engine
  /// (for example in a background handler), and when the user has denied
  /// the permission more than once: the system then no longer shows the
  /// prompt, and the user can only allow notifications in Settings
  /// ([openSettings]).
  ///
  /// On every Android version it also returns `false` when no prompt is
  /// needed but notifications are turned off for the app; below Android 13
  /// there is no prompt and it returns [isSupported].
  static Future<bool> requestPermission() => _platform.requestPermission();

  /// Whether Android shows this app's live updates as promoted Live Updates
  /// (status bar chip, top of the shade and Lock Screen). Requires an
  /// Android 16 build with promoted notification support (QPR1 and later)
  /// and the user's permission, which they can revoke in Settings. When it
  /// is `false`, updates still appear as regular ongoing notifications.
  /// Always `false` on other platforms.
  static Future<bool> canPostPromotedNotifications() =>
      _platform.canPostPromotedNotifications();

  /// Starts a live update. Each call starts a new one: to show one live
  /// update per item of your own data, such as an order, use
  /// [startOrUpdate] with a key, so a second call (after a restart of the
  /// app or a double tap) updates it instead of adding another.
  ///
  /// Throws a [LiveUpdateException] when it cannot be shown: on iOS when Live
  /// Activities are turned off for the app, the system limit of running
  /// activities is reached, the app is in the background or the device or
  /// iOS version does not support the call; on Android when
  /// notifications are turned off for the app or for its channel. Check
  /// [isSupported] before you offer to track something on the Lock Screen
  /// (it does not cover a turned-off Android channel).
  /// [LiveUpdateException.reason] tells these cases apart:
  /// [LiveUpdateFailure.disabled] (offer [openSettings]),
  /// [LiveUpdateFailure.limitReached], [LiveUpdateFailure.notInForeground]
  /// and [LiveUpdateFailure.unsupported].
  ///
  /// Before iOS 16.2 and on platforms other than iOS and Android it returns a
  /// [LiveUpdate] too, but shows nothing.
  ///
  /// [push] sets how the update receives pushes from your server on iOS:
  /// its own token ([LiveUpdatePush.token]) or a broadcast channel
  /// ([LiveUpdatePush.channel]). It has no effect on Android, where remote
  /// updates arrive as payloads (see [handleRemotePayload]).
  static Future<LiveUpdate> start(
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async {
    // Checked inside the future, as the other failures are.
    _checkPush(push);
    return LiveUpdate._(
      await _CallOrder.current.runStart(
        () => _platform.start(content, push: push),
      ),
    );
  }

  /// A key identifies the app's own data, such as an order number: an empty
  /// one is a mistake in the code. Checked inside the future, as the other
  /// failures are.
  static void _checkKey(String key) {
    if (key.isEmpty) throw ArgumentError.value(key, 'key', 'Must not be empty');
  }

  static void _checkPush(LiveUpdatePush push) {
    if (push.channelId case final channel? when channel.isEmpty) {
      throw ArgumentError.value(
        push,
        'push',
        'The channel id must not be empty',
      );
    }
  }

  /// Updates the running live update identified by [key], or starts a new
  /// one with that key. Use it when your own data has an id, such as an
  /// order number, so repeated calls never create duplicates.
  ///
  /// On Android the key is the update's [LiveUpdate.id] and matches
  /// `live_updates_id` in remote payloads. On iOS the key is stored in the
  /// activity's attributes; push-to-start can set it with
  /// `"attributes": {"key": "..."}`.
  ///
  /// A live update with this key that ended ([LiveUpdate.end]) and is still
  /// visible is replaced by the new one. One that the user dismissed is not
  /// shown again (platform guidance): then nothing is shown and this returns
  /// `null`. The key shows again after [endAll] with `forgetDismissed: true`,
  /// for example when the user logs out, after [LiveUpdate.end] of that
  /// update (one the app still holds: [find] does not return a dismissed
  /// update), or once a remote `start` (on iOS a push-to-start) shows the
  /// key again. Use a new key for a new activity.
  ///
  /// iOS tells the app of a dismissal while it runs. One made while the app
  /// was terminated is not reported, and one made while it was suspended in
  /// the background may not be if it is terminated before it runs again:
  /// then the key shows again. An activity that ended without the app (for
  /// example by a push `end`) and then left the screen counts as dismissed
  /// when the app was told only of its removal, as the plugin cannot tell
  /// the two apart. A push-to-start shows the key again once the app sees
  /// the new activity: while it runs, or when it starts or comes to the
  /// foreground while the activity is still shown.
  ///
  /// Throws a [LiveUpdateException] when a new live update cannot be shown,
  /// as [start] does; on Android also when updating a running one while
  /// notifications are turned off for the app or for its channel (as
  /// [LiveUpdate.update]). See [LiveUpdateException.reason].
  ///
  /// On iOS the system drops content over ActivityKit's 4 KB limit without an
  /// error when the live update is running: this returns normally, and the old
  /// content and its buttons stay.
  ///
  /// [push] (see [start]) only applies when a new activity is started: an
  /// existing activity keeps the push setting it was started with.
  ///
  /// An empty [key] fails with an [ArgumentError], as with every method that
  /// takes a key.
  static Future<LiveUpdate?> startOrUpdate(
    String key,
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async {
    _checkKey(key);
    _checkPush(push);
    return _CallOrder.current.run(key, starts: true, () async {
      final id = await _platform.startOrUpdate(key, content, push: push);
      return id == null ? null : LiveUpdate._(id, key);
    });
  }

  /// The current state of the live update with [key], as [LiveUpdate.state]:
  /// a running one if there is one, else one that ended and is still shown,
  /// else one the user dismissed. Unlike [find], it also reports updates that
  /// have ended.
  ///
  /// Waits for earlier calls with [key] (see [LiveUpdates]).
  static Future<LiveUpdateState?> stateOf(String key) async {
    _checkKey(key);
    return switch (await _CallOrder.current.read(
      key,
      () => _platform.stateForKey(key),
    )) {
      final name? => _stateFromName(name),
      null => null,
    };
  }

  /// The live update identified by [key], if any: a running one, or with
  /// [includeEnded] one that ended and is still shown.
  ///
  /// A live update that ended can still be shown: after [LiveUpdate.end]
  /// for its `dismissAfter`, and on iOS also after an end by push or by the
  /// system, which ends a Live Activity after eight hours and keeps it on
  /// the Lock Screen for up to four more. It is not returned unless
  /// [includeEnded] is `true`; then a running one comes first, else one that
  /// ended and is still shown. Remove that one with
  /// `end(dismissAfter: Duration.zero)` (or use [remove]); it can no longer
  /// be updated. Dismissed ones are never returned.
  ///
  /// Waits for earlier calls with [key] (see [LiveUpdates]), such as a
  /// [startOrUpdate] that still prepares an image.
  static Future<LiveUpdate?> find(
    String key, {
    bool includeEnded = false,
  }) async {
    _checkKey(key);
    return switch (await _CallOrder.current.read(
      key,
      () => includeEnded
          ? _platform.idForKeyIncludingEnded(key)
          : _platform.idForKey(key),
    )) {
      final id? => LiveUpdate._(id, key),
      null => null,
    };
  }

  /// Button presses on any live update, while the app is in the foreground.
  /// Presses made while it was in the background are run by the background
  /// action handler, or, without one, delivered here once the app listens in
  /// the foreground.
  ///
  /// Presses of buttons that open the app ([LiveUpdateAction.opensApp]) are
  /// always delivered here (or to that update's [LiveUpdate.actions]), never
  /// to the background action handler: they wait until the app listens,
  /// however long it takes to start.
  ///
  /// A press handed to a listener normally does not come again, also when
  /// the app is stopped right after. While the only subscriptions that want
  /// a press are paused, such as an `await for` loop busy with the previous
  /// press, they do not take it: it waits until one of them resumes, and goes
  /// to the background action handler once none of them listens any more.
  /// Presses made while the app is in the background go to the background
  /// action handler; the run they start also takes the presses that were
  /// waiting.
  ///
  /// Presses reach the listeners of one Flutter engine: the app's. Inside
  /// the background action handler, which gets each press as its argument,
  /// this gets no presses (debug builds say so), so code the handler shares
  /// with the app cannot take the app's presses. In an app with more than
  /// one engine (Flutter added to an existing app), listen in one of them
  /// only: the last one that starts listening gets the presses.
  static Stream<LiveUpdateActionEvent> get onAction {
    warnIfListeningInBackground();
    return _platform.actions();
  }

  /// Runs [handler] for button presses made while the app is in the
  /// background or not running: the plugin starts a headless Flutter engine,
  /// calls [handler] for each press, one at a time, and shuts the engine
  /// down. Call it early, for example in `main`, before `runApp`.
  ///
  /// [handler] must be a top-level or static function annotated with
  /// `@pragma('vm:entry-point')`. It has a few seconds to finish (the system
  /// limits background work). A press whose handler has not returned when
  /// the run stops (its time is up, or the app is stopped) comes again in a
  /// later run, at most three runs in all, so use [LiveUpdateActionEvent.id]
  /// to recognize it; a handler that throws has handled its press. That run
  /// starts when another press goes to the handler, or when the app starts
  /// or stops listening to presses (a listener that takes the press gets it
  /// instead): possibly hours later, also after the update ended, so check
  /// [LiveUpdateActionEvent.pressedAt] before acting on a press that may be
  /// out of date.
  ///
  /// It also runs while the app is open for presses that no [onAction] (or
  /// that update's [LiveUpdate.actions]) listener takes. Presses of buttons
  /// that open the app ([LiveUpdateAction.opensApp]) never reach it: they
  /// wait for those listeners.
  ///
  /// Buttons can be pressed on the Lock Screen, so the handler may run
  /// without the device being unlocked. Make destructive actions require an
  /// unlock with [LiveUpdateAction.requiresUnlock], and keep server-side
  /// actions idempotent and authorized. On iOS, plugins that use platform channels are
  /// only available to it if the app registers them for background engines
  /// (see [Handling presses while the app is not running](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/usage.md#handling-presses-while-the-app-is-not-running)).
  ///
  /// ```dart
  /// @pragma('vm:entry-point')
  /// Future<void> onBackgroundAction(LiveUpdateActionEvent event) async {
  ///   // The key passed to startOrUpdate, such as your order id.
  ///   if (event.actionId == 'cancel') await api.cancelOrder(event.key);
  /// }
  /// ```
  static Future<void> setBackgroundActionHandler(
    LiveUpdateActionHandler handler,
  ) => registerBackgroundActionHandler(handler);

  /// Currently running live updates started by this app, including ones
  /// started remotely with a push-to-start token. Dismissed ones are not
  /// included, nor scheduled ones that have not been shown yet (see
  /// [scheduled]).
  ///
  /// Ended ones that are still shown (see [find]) are included only when
  /// [includeEnded] is `true`, for example to remove them with
  /// `end(dismissAfter: Duration.zero)`; [LiveUpdate.state] tells them
  /// apart.
  ///
  /// Waits for all earlier calls, and leaves out the updates that start
  /// meanwhile, by a later call or from elsewhere (a push, a schedule that
  /// comes due, the background action handler). The next read has them, and
  /// [watchActive] and [onStarted] report them.
  static Future<List<LiveUpdate>> active({bool includeEnded = false}) =>
      _CallOrder.current.list(
        () => _activeNow(includeEnded),
        idOf: (update) => update.id,
        keyOf: (update) => update.key,
      );

  static Future<List<LiveUpdate>> _activeNow(bool includeEnded) async => [
    for (final (id, key) in await _platform.activeWithKeys(
      includeEnded: includeEnded,
    ))
      LiveUpdate._(id, key),
  ];

  /// Live updates that appear while the app runs, including ones started by
  /// a push-to-start notification (iOS), a remote payload (Android) or a
  /// schedule ([schedule]) when its time comes.
  ///
  /// Starts made before anything listens are delivered to the first
  /// listener, one at a time; the ones it does not take because it stops
  /// listening (such as with `first`) go to the next listener. Ones that
  /// were already running when the app started are not reported: list them
  /// with [active], or use [watchActive], which covers both.
  static Stream<LiveUpdate> get onStarted =>
      Stream<LiveUpdate>.multi((controller) {
        // As asyncMap, but a pause of the listener also reaches startedIds,
        // which then keeps the starts that come meanwhile (asyncMap of a
        // broadcast stream does not pass pauses on). A start counts as taken
        // once its key is being read, which the platforms answer at once.
        late final StreamSubscription<String> subscription;
        subscription = _platform.startedIds.listen(
          (id) {
            subscription.pause();
            _keyOrNull(id)
                .then((key) => controller.addSync(LiveUpdate._(id, key)))
                .whenComplete(subscription.resume);
          },
          onError: controller.addError,
          onDone: controller.close,
        );
        controller
          ..onPause = subscription.pause
          ..onResume = subscription.resume
          ..onCancel = subscription.cancel;
      }, isBroadcast: true);

  /// The running live updates ([active]): first the current list, then the
  /// list again each time one starts or ends. With [includeEnded], also
  /// those that ended and are still shown. When one of those is removed,
  /// the list comes again on iOS; Android reports no event for that, so
  /// read [active] again where it matters, for example when the app
  /// resumes.
  ///
  /// It does not miss a start or an end that happens while it reads the
  /// list. A list equal to the previous one is not repeated.
  static Stream<List<LiveUpdate>> watchActive({bool includeEnded = false}) =>
      Stream.multi((controller) {
        List<LiveUpdate>? last;
        var reading = false;
        var again = false;
        var cancelled = false;
        Future<void> read() async {
          if (reading) {
            again = true;
            return;
          }
          reading = true;
          try {
            do {
              again = false;
              // Without waiting: what the calls still to come change is an
              // event, which reads the list again.
              final list = await _activeNow(includeEnded);
              if (cancelled) return;
              if (last == null || !_sameUpdates(last!, list)) {
                last = list;
                controller.add(List.unmodifiable(list));
              }
            } while (again && !cancelled);
          } on Object catch (error, stackTrace) {
            if (!cancelled) controller.addError(error, stackTrace);
          } finally {
            reading = false;
          }
        }

        // Listens before the first read, so nothing that happens during it
        // is missed.
        final subscription = _platform.events.listen(
          (_) => read(),
          onError: controller.addError,
        );
        read();
        controller.onCancel = () {
          cancelled = true;
          return subscription.cancel();
        };
      });

  static bool _sameUpdates(List<LiveUpdate> a, List<LiveUpdate> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].id != b[i].id || a[i].key != b[i].key) return false;
    }
    return true;
  }

  static Future<String?> _keyOrNull(String id) async {
    try {
      return await _platform.keyForId(id);
    } on Object catch (error) {
      // A missing key must not drop the update from the stream.
      debugPrint(
        'live_updates: the key of ${logId(id)} could not be read (${logError(error)}); calls '
        'through this LiveUpdate are not ordered with calls made with its '
        'key.',
      );
      return null;
    }
  }

  /// Removes the live updates with [key] at once, as
  /// `end(dismissAfter: Duration.zero)` does: running ones and ones that
  /// ended and are still shown (see [find]), also more than one with the
  /// same key (on iOS a push-to-start can add a second one). Unless
  /// [includeScheduled] is `false`, the schedule with [key] that has not
  /// been shown yet is cancelled first ([cancelScheduled]), so one that
  /// starts meanwhile is removed too.
  ///
  /// The dismissal of a live update the user dismissed is not forgotten:
  /// [startOrUpdate] still does not show that key until the app ends it
  /// with [LiveUpdate.end] or calls [endAll] with `forgetDismissed: true`.
  ///
  /// When cancelling the schedule or removing a live update fails, the rest
  /// is still done, and then the first error is thrown.
  static Future<void> remove(String key, {bool includeScheduled = true}) async {
    _checkKey(key);
    return _CallOrder.current.run(key, () async {
      (Object, StackTrace)? failure;
      if (includeScheduled) {
        try {
          await _platform.cancelScheduled(key);
        } on Object catch (error, stackTrace) {
          failure = (error, stackTrace);
        }
      }
      try {
        await _platform.remove(key);
      } on Object catch (error, stackTrace) {
        failure ??= (error, stackTrace);
      }
      if (failure case (final error, final stackTrace)) {
        Error.throwWithStackTrace(error, stackTrace);
      }
    });
  }

  /// Ends and removes every live update started by this app, also ended
  /// ones that are still visible ([LiveUpdate.end]), and, unless
  /// [includeScheduled] is `false`, cancels every scheduled one that has not
  /// been shown yet ([cancelAllScheduled]), for example to clean up at
  /// launch what the last run left. On Android it also reports
  /// [LiveUpdateState.ended] for an update that is no longer shown, as
  /// [LiveUpdate.end] does, if it started or was updated since the app's
  /// process last started.
  ///
  /// Keys of live updates the user dismissed stay dismissed: [startOrUpdate]
  /// still does not show them. A dismissal the platform reports only after
  /// [endAll] counts as ended by [endAll], so it does not hide its key. With
  /// [forgetDismissed], for example when the user logs out or switches
  /// accounts, those are forgotten too, so [startOrUpdate], and a schedule
  /// kept with `includeScheduled: false`, show them again.
  static Future<void> endAll({
    bool includeScheduled = true,
    bool forgetDismissed = false,
  }) => _CallOrder.current.runAll(() async {
    if (includeScheduled) await _platform.cancelAllScheduled();
    await _platform.endAll(forgetDismissed: forgetDismissed);
  });

  /// Whether live updates can be scheduled with [schedule] on this device
  /// right now: on iOS 26 and later when Live Activities are enabled for the
  /// app, on Android when [isSupported]. Always `false` before iOS 26 and on
  /// platforms other than iOS and Android.
  static Future<bool> canSchedule() => _platform.canSchedule();

  /// Shows [content] as the live update identified by [key] at [at], as
  /// [startOrUpdate] would at that time: a running live update with [key] is
  /// updated, otherwise a new one starts. Scheduling again with the same key
  /// replaces the earlier schedule. When [at] is not in the future, the
  /// update is shown now.
  ///
  /// The app does not need to run at that time. A scheduled update is not
  /// part of [active] or [find] until it is shown; it then appears on
  /// [onStarted] while the app runs. Use [scheduled] and [findScheduled] to
  /// list or look up schedules. [startOrUpdate] with the same key does not
  /// cancel a schedule; [cancelScheduled], [cancelAllScheduled] and [endAll]
  /// do.
  ///
  /// iOS (26 and later): the system starts the Live Activity and presents
  /// an alert: [LiveUpdateContent.alert], else the public text
  /// ([LiveUpdateContent.publicContent]) or the title and body.
  /// Call this while the app is in the foreground; it throws
  /// [LiveUpdateException] in the background
  /// ([LiveUpdateFailure.notInForeground]), before iOS 26
  /// ([LiveUpdateFailure.unsupported]; check [canSchedule]) and when too
  /// many activities are running or scheduled
  /// ([LiveUpdateFailure.limitReached]); a scheduled activity counts toward
  /// that limit until it starts. When the limit is reached while replacing
  /// the schedule with [key] for a time in the future, the earlier schedule
  /// is cancelled and the request tried again; if that fails too, the error
  /// is thrown and the earlier schedule restored if the limit allows.
  /// [push] works as for [start], except that [LiveUpdatePush.channel]
  /// throws [LiveUpdateException] ([LiveUpdateFailure.unsupported]) on every
  /// platform: Apple documents only token pushes for scheduled activities. A token
  /// ([LiveUpdatePush.token]) is issued only once the activity starts
  /// ([LiveUpdate.pushTokens] of the update from [onStarted] or [find]). If
  /// a live update with [key] is running at that time, the system shows
  /// both until the app runs; the plugin then ends the older one. If none is
  /// running and the user dismissed one with [key], the plugin ends the new
  /// one instead, as [startOrUpdate] shows nothing then.
  ///
  /// Android: an alarm posts the notification. It is on time only with
  /// exact alarms ([canScheduleExactly], [AndroidScheduleOptions]),
  /// otherwise within [AndroidScheduleOptions.window], or later while the
  /// device is in Doze. Schedules survive
  /// reboots, app updates and time zone changes. A force-stopped app gets no
  /// alarms; the plugin sets them again the next time the app starts and
  /// shows overdue ones then.
  ///
  /// On other platforms this does nothing.
  static Future<ScheduledLiveUpdate> schedule(
    String key,
    LiveUpdateContent content, {
    required DateTime at,
    LiveUpdatePush push = LiveUpdatePush.none,
    AndroidScheduleOptions android = const AndroidScheduleOptions(),
  }) async {
    _checkKey(key);
    if (android.window.isNegative) {
      throw ArgumentError.value(
        android.window,
        'android.window',
        'Must not be negative',
      );
    }
    _checkPush(push);
    if (push.channelId != null) {
      // On every platform, so that apps do not depend on it working on one.
      throw const LiveUpdateException(
        'A scheduled live update cannot join a broadcast channel; start it '
        'with the channel when it is due instead.',
        reason: LiveUpdateFailure.unsupported,
      );
    }
    await _CallOrder.current.run(
      key,
      starts: true,
      () => _platform.schedule(
        key,
        content,
        at: at,
        push: push,
        android: android,
      ),
    );
    return ScheduledLiveUpdate._(key, at);
  }

  /// Live updates scheduled with [schedule] that have not been shown yet,
  /// in the order they are due.
  ///
  /// Waits for all earlier calls, and leaves out what is scheduled meanwhile,
  /// by a later call or in the background action handler: the next read has
  /// it.
  static Future<List<ScheduledLiveUpdate>> scheduled() async {
    final schedules = await _CallOrder.current.list(
      _platform.scheduled,
      idOf: (schedule) => schedule.$1,
      keyOf: (schedule) => schedule.$1,
    );
    // Same time: by key, so the order does not depend on the platform.
    final list = [...schedules]
      ..sort((a, b) {
        final byTime = a.$2.compareTo(b.$2);
        return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
      });
    return [for (final (key, at) in list) ScheduledLiveUpdate._(key, at)];
  }

  /// The live update scheduled with [key] that has not been shown yet, if
  /// any.
  ///
  /// Waits for earlier calls with [key] (see [LiveUpdates]).
  static Future<ScheduledLiveUpdate?> findScheduled(String key) async {
    _checkKey(key);
    for (final (k, at) in await _CallOrder.current.read(
      key,
      _platform.scheduled,
    )) {
      if (k == key) return ScheduledLiveUpdate._(k, at);
    }
    return null;
  }

  /// Cancels the live update scheduled with [key], if any. Same as
  /// [ScheduledLiveUpdate.cancel].
  static Future<void> cancelScheduled(String key) async {
    _checkKey(key);
    return _CallOrder.current.run(key, () => _platform.cancelScheduled(key));
  }

  /// Cancels every live update scheduled with [schedule] that has not been
  /// shown yet. Running live updates are not affected; [endAll] ends those
  /// and cancels schedules too.
  static Future<void> cancelAllScheduled() =>
      _CallOrder.current.runAll(_platform.cancelAllScheduled);

  /// Whether scheduled live updates are shown on time on Android, which
  /// needs exact alarms: the app must declare the `SCHEDULE_EXACT_ALARM`
  /// permission (this package does not), and from Android 14 on the user
  /// must allow it, as it is denied by default for most apps (see
  /// [openExactAlarmSettings]). Always `true` below Android 12, where
  /// every app may set exact alarms. When it is `false`, scheduled updates
  /// appear within [AndroidScheduleOptions.window]. Always `false` on
  /// other platforms.
  static Future<bool> canScheduleExactly() => _platform.canScheduleExactly();

  /// Opens the system screen where the user allows this app to set exact
  /// alarms (Android 12 and later), and returns whether it was opened.
  /// `false` below Android 12, when the app does not declare
  /// `SCHEDULE_EXACT_ALARM`, and on other platforms. Check
  /// [canScheduleExactly] again when the app returns to the foreground.
  static Future<bool> openExactAlarmSettings() =>
      _platform.openExactAlarmSettings();

  /// Opens the system screen where the user turns live updates back on, and
  /// returns whether it was opened: the app's page in Settings on iOS, the
  /// app's notification settings on Android 8.0 and later, and the app's
  /// details below Android 8.0.
  /// Offer it when a call fails with [LiveUpdateFailure.disabled], or on
  /// Android when [isSupported] or [requestPermission] returns `false`, and
  /// check again when the app returns to the foreground. Call it while the
  /// app is in the foreground; from the background Android may not open the
  /// screen even when this returns `true`. Returns `false` on other
  /// platforms and on iOS versions where the plugin does nothing (below
  /// iOS 16.2, or when the widget extension does not support the running
  /// iOS).
  static Future<bool> openSettings() => _platform.openSettings();

  /// Checks, in one call, why live updates may not appear on this device,
  /// and returns one item per check with a status and a hint. Print it while
  /// setting up (its `toString()` is a readable report), or show it in a
  /// debug screen.
  ///
  /// iOS: the iOS version (16.2 for Live Activities; buttons need 17.0,
  /// push-to-start 17.2 and scheduling 26), the widget extension made by
  /// `create ios`, `NSSupportsLiveActivities`, whether the user allows Live
  /// Activities, the App Group and the tap URL scheme.
  ///
  /// Android: the Android version (Live Updates from Android 16 QPR1, else
  /// an ongoing notification), notifications and the permission, the
  /// notification channel [androidChannelId] (use the
  /// [AndroidLiveUpdateOptions.channelId] you pass), promoted notifications
  /// ([canPostPromotedNotifications]), exact alarms ([canScheduleExactly])
  /// and the default icon meta-data.
  ///
  /// Elsewhere it reports that live updates do nothing on this platform.
  ///
  /// The device remains the reference: a check that passes does not mean
  /// the system shows every update (for example, iOS limits how many Live
  /// Activities run, and Android decides on promotion).
  static Future<LiveUpdateDiagnostics> diagnose({
    String androidChannelId = AndroidLiveUpdateOptions.defaultChannelId,
  }) => _platform.diagnose(androidChannelId: androidChannelId);

  /// Copies Flutter assets used as [LiveUpdateIcon.asset] icons into the
  /// App Group shared with the iOS widget extension, so that content sent by
  /// a push can name them.
  ///
  /// A push updates the Live Activity without running the app, so the
  /// widget can only show asset icons that the app stored before. Local
  /// [LiveUpdates.start] and [LiveUpdate.update] calls store their own
  /// icons, so this is only needed for icons that first appear in a push.
  ///
  /// [assets] are asset names such as `assets/icons/parcel.png`, or folders
  /// ending in `/` such as `assets/icons/` for every image under them. Call
  /// it at app start: it also refreshes icons whose asset changed in an app
  /// update. On Android (which reads assets from the app package) it does
  /// nothing.
  ///
  /// Throws a [LiveUpdateException] on iOS when no App Group is set up (see
  /// `create ios`).
  static Future<void> preloadIcons(List<String> assets) =>
      _platform.preloadIcons(assets);

  /// iOS push-to-start tokens (iOS 17.2+, empty elsewhere). A new listener
  /// first receives the current token, if one is known.
  static Stream<LiveUpdatePushToken> get pushToStartTokens => _platform.tokens
      .where((t) => t.type == LiveUpdateTokenType.pushToStart)
      .map((t) => LiveUpdatePushToken(t.value));

  /// Every iOS push token in one stream, to register with your server: the
  /// push-to-start token ([pushToStartTokens]) and the token of each running
  /// live update started with [LiveUpdatePush.token] ([LiveUpdate.pushTokens]),
  /// with the update's id and key. Empty on other platforms.
  ///
  /// The plugin watches for tokens from the app's start, also of updates
  /// started by push-to-start or a schedule, so none is missed however late
  /// this is listened to. A new listener first receives the current tokens,
  /// then each new one. A token equal to the current one of its kind is not
  /// repeated, so the server can store the latest per device,
  /// [LiveUpdateToken.type] and [LiveUpdateToken.key]
  /// ([LiveUpdateToken.updateId] for an update started without a key), and
  /// drop the token of an update once it ends.
  static Stream<LiveUpdateToken> get tokens => _platform.tokens;

  /// Taps on a live update, outside its buttons, made
  /// while the app runs. The tap that launched the app comes from
  /// [launchTap] instead. Taps made before anything listens are delivered to
  /// the first listener, one at a time; the ones it does not take because it
  /// stops listening (such as with `first`) go to the next listener.
  ///
  /// On iOS, a tap on an update without a [LiveUpdateContent.route] is
  /// reported only with a layout file made by `create ios` of version 0.8.0
  /// or later (see `diagnose()`).
  static Stream<LiveUpdateTap> get onTap => _platform.taps;

  /// The tap that launched the app, or `null` when the app was not launched
  /// by a tap on a live update. It returns the same tap every time, so every
  /// part of the app (a router, analytics) can read it.
  ///
  /// It can be called as early as `main`. On iOS it waits until the launch
  /// is decided: until the app becomes active, at most 5 seconds after the
  /// launch. When the system started the app in the background, it returns
  /// `null`, and a tap that brings the app up later reaches [onTap].
  static Future<LiveUpdateTap?> launchTap() => _platform.launchTap();

  /// Applies a remote payload received by the app on Android, for example
  /// from an FCM data message, and returns whether it was a live_updates
  /// message. Always `false` on iOS, where APNs updates the activity
  /// directly.
  ///
  /// Payload keys: `live_updates_event` (`start`, `update` or `end`),
  /// `live_updates_id` (chosen by the server for remote starts) and
  /// `live_updates_content` (the content as a JSON string, same keys as the
  /// iOS `content-state`), plus `live_updates_dismiss_after` (seconds) for
  /// `end`: how long the ended update stays, at most and by default four
  /// hours, as `dismissAfter` of [LiveUpdate.end].
  ///
  /// With `live_updates_timestamp` (when the server sent the message, in
  /// seconds since 1970, a number or its text), messages apply in the order
  /// the server sent them: one sent before the message applied last for the
  /// same id is dropped, and so is one sent in the same second or before
  /// once the app or the user changed the update since. Only the server's
  /// times are compared. A dropped message still returns `true`. Send it with
  /// every message: without it, messages apply as they arrive, so an older one
  /// can bring back its content and buttons.
  ///
  /// A payload without `live_updates_event` is not a live_updates message.
  /// On Android, a live_updates message that cannot be applied throws a
  /// [LiveUpdateException] and changes nothing: an event other than `start`,
  /// `update` or `end`, no `live_updates_id`, `start` or `update` without
  /// `live_updates_content`, or content that is not a JSON object. It also
  /// throws when the system rejects the notification itself. The message counts
  /// then: older ones are dropped, and the same one can be applied again. When
  /// the user turned off notifications or the channel, it does not throw: it
  /// returns `true`, and nothing is shown.
  static Future<bool> handleRemotePayload(Map<String, Object?> data) =>
      _platform.handleRemotePayload(data);
}

/// Runs the calls that change one live update in the order they are made,
/// and reads after the calls made before them (see [LiveUpdates]). One per
/// platform instance, so replacing the platform (in tests) starts afresh.
final class _CallOrder {
  static final _byPlatform = Expando<_CallOrder>();

  static _CallOrder get current =>
      _byPlatform[LiveUpdatesPlatform.instance] ??= _CallOrder();

  /// How long a running call holds the calls after it at most, so that one
  /// that never finishes (a native call that hangs) does not hold them
  /// forever.
  static const runLimit = Duration(seconds: 10);

  /// The last call of each queue (a key, or the id of an update without
  /// one), done when it is, failed or not, or after [runLimit].
  final _last = <String, Future<void>>{};

  /// The last [runAll] call, until it is done. No future is kept after that:
  /// one of a widget test that finished never calls back in the next test.
  Future<void>? _all;

  /// Runs [call] after the earlier calls of [queue] and the last [runAll].
  /// [starts]: it can start or schedule an update with the key [queue].
  Future<T> run<T>(
    String queue,
    Future<T> Function() call, {
    bool starts = false,
  }) {
    final (result, done) = _schedule(_before(queue), call);
    if (starts) _addStart(_Start(key: queue), done);
    _last[queue] = done;
    done.then((_) {
      if (identical(_last[queue], done)) _last.remove(queue);
    });
    return result;
  }

  /// Calls that can start an update, until they are done.
  final _starts = <_Start, Future<void>>{};

  void _addStart(_Start start, Future<void> done) {
    _starts[start] = done;
    done.then((_) => _starts.remove(start));
  }

  /// Runs [call], which starts a new update (no queue yet) and returns its
  /// id, after the last [runAll].
  Future<String> runStart(Future<String> Function() call) {
    final start = _Start();
    final (result, done) = _schedule([
      ?_all,
    ], () async => start.id = await call());
    _addStart(start, done);
    return result;
  }

  /// Runs [call] after every call made before it; calls made after it wait
  /// for it.
  Future<T> runAll<T>(Future<T> Function() call) {
    final (result, done) = _schedule(_beforeAll, call);
    _all = done;
    done.then((_) {
      if (identical(_all, done)) _all = null;
    });
    return result;
  }

  /// Runs [call], which only reads the live update of [queue], after the
  /// calls [run] would wait for. No later call waits for it.
  Future<T> read<T>(String queue, Future<T> Function() call) {
    final before = _before(queue);
    return before.isEmpty ? call() : Future.wait(before).then((_) => call());
  }

  /// Reads a list of updates with [call] after every call made before it. No
  /// later call waits for it, so the updates that later calls add meanwhile
  /// are left out: an app that ends all it gets would end those too. One that
  /// a later call starts again with the same id stays: a [LiveUpdate] with
  /// that id controls it, whenever it was made.
  Future<List<T>> list<T>(
    Future<List<T>> Function() call, {
    required String Function(T) idOf,
    required String? Function(T) keyOf,
  }) async {
    final before = _beforeAll;
    if (before.isEmpty) return call();
    final ready = Future.wait(before);
    final starts = [..._starts.keys];
    final known = {for (final update in await call()) idOf(update)};
    await ready;
    return [
      for (final update in await call())
        if (known.contains(idOf(update)) ||
            starts.any((s) => s.started(idOf(update), keyOf(update))))
          update,
    ];
  }

  List<Future<void>> _before(String queue) => [?_last[queue], ?_all];

  List<Future<void>> get _beforeAll => [
    ..._last.values,
    ..._starts.values,
    ?_all,
  ];

  /// Runs [call] once [before] are done. Returns its result, and a future
  /// that is done when the call is, failed or not, or [runLimit] after it
  /// started. The result gets no error handler here, so an error of a call
  /// that nobody awaits still reaches the zone, as without the queue.
  static (Future<T>, Future<void>) _schedule<T>(
    List<Future<void>> before,
    Future<T> Function() call,
  ) {
    final finished = Completer<void>();
    final ready = Future.wait(before);
    final result = ready.then((_) async {
      try {
        return await call();
      } finally {
        finished.complete();
      }
    });
    final done = ready.then(
      (_) => finished.future.timeout(runLimit, onTimeout: () {}),
    );
    return (result, done);
  }
}

/// A call that can start an update: with [key], or a new one without a key,
/// whose [id] is known once it is shown.
final class _Start {
  _Start({this.key});

  final String? key;
  String? id;

  /// Whether this call can have started the update [id] with [key].
  bool started(String id, String? key) =>
      this.key == null ? this.id == id : this.key == key;
}
