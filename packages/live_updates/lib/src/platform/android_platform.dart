import 'dart:async';
import 'dart:convert';

import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:jni/jni.dart';

import '../android/bindings.g.dart';
import '../diagnostics.dart';
import '../models.dart';
import 'buffered_broadcast.dart';
import 'observed_broadcast.dart';
import 'wire.dart';
import 'content_encoder.dart';
import 'lifecycle_events.dart';
import 'live_updates_platform.dart';

/// Android backend: JNIgen bindings to the Java `LiveUpdatesBridge`.
class AndroidLiveUpdatesPlatform extends LiveUpdatesPlatform
    with ContentEncoder {
  @override
  String? get imageDirectory =>
      LiveUpdatesBridge.imageDirectory()?.toDartString(releaseOriginal: true);

  @override
  String get missingImageDirectoryHint => 'live_updates is not attached yet.';

  late final _taps = BufferedBroadcast<LiveUpdateTap>(
    (add) => LiveUpdatesBridge.observeTaps(
      LiveUpdatesBridge$RouteListener.implement(
        $LiveUpdatesBridge$RouteListener(
          onRoute: (t) {
            if (parseTap(t.toDartString(releaseOriginal: true))
                case final tap?) {
              add(tap);
            }
          },
          onRoute$async: true,
        ),
      ),
      _engineId,
    ),
  );
  // Each press travels with its JSON, which goes back to the bridge as it
  // came when a press is handed back.
  late final _actions = ObservedBroadcast<(LiveUpdateActionEvent, String)>(
    keyOf: (e) => e.$1.updateId,
    attach: (add, keys, held) => LiveUpdatesBridge.observeActions(
      LiveUpdatesBridge$ActionListener.implement(
        $LiveUpdatesBridge$ActionListener(
          onAction: (p) {
            final json = p.toDartString(releaseOriginal: true);
            if (parsePress(json) case final press?) add((press, json));
          },
          onAction$async: true,
        ),
      ),
      _engineId,
      _jList(keys),
      _jList(held),
    ),
    setFilter: (keys, held) => LiveUpdatesBridge.setActionFilter(
      _engineId,
      _jList(keys),
      _jList(held),
    ),
    detach: () => LiveUpdatesBridge.unobserveActions(_engineId),
    requeue: (events) => LiveUpdatesBridge.requeueActions(
      JArray.of(JString.type, [for (final (_, json) in events) _j(json)]),
    ),
  );
  late final _lifecycle = LifecycleEvents(
    (add) => LiveUpdatesBridge.observeEvents(
      LiveUpdatesBridge$EventListener.implement(
        $LiveUpdatesBridge$EventListener(
          onEvent: (e) {
            if (parseEvent(e.toDartString(releaseOriginal: true)) case (
              final id,
              final event,
            )) {
              add(id, event);
            }
          },
          onEvent$async: true,
        ),
      ),
      _engineId,
    ),
    // The bridge reports each start once; a keyed update starts again with
    // the same id.
    dedupeStarts: false,
  );

  static JArray<JString?>? _jList(Set<String>? values) => values == null
      ? null
      : JArray.of(JString.type, [for (final v in values) _j(v)]);

  /// Identifies this isolate's engine, so the plugin drops its listeners
  /// when the engine goes away.
  static int get _engineId => PlatformDispatcher.instance.engineId ?? 0;

  static JString _j(String s) => s.toJString();

  /// Runs a synchronous Java call, mapping Java exceptions to their message
  /// (the exception's class and text). The Java stack trace is left out; for
  /// an unexpected failure debug builds print it.
  static T _call<T>(T Function() call) {
    try {
      return call();
    } on JThrowable catch (e) {
      final reason = _reason(e);
      assert(() {
        if (reason == LiveUpdateFailure.other) {
          debugPrint('live_updates: ${e.message}\n${e.javaStackTrace}');
        }
        return true;
      }());
      throw LiveUpdateException(e.message, reason: reason);
    }
  }

  /// The reason the Java bridge gives for [e]
  /// (`LiveUpdatesBridge.failureReason`).
  static LiveUpdateFailure _reason(JThrowable e) {
    try {
      final throwable = e.as(Throwable.type);
      try {
        return failureFromName(
          LiveUpdatesBridge.failureReason(throwable)
              .toDartString(releaseOriginal: true),
        );
      } finally {
        throwable.release();
      }
    } on Object {
      return LiveUpdateFailure.other;
    }
  }

  @override
  Future<bool> isSupported() async => LiveUpdatesBridge.isSupported;

  @override
  Future<bool> requestPermission() {
    final result = Completer<bool>();
    LiveUpdatesBridge.requestPermission(
      LiveUpdatesBridge$ResultListener.implement(
        $LiveUpdatesBridge$ResultListener(
          onResult: result.complete,
          onResult$async: true,
        ),
      ),
    );
    return result.future;
  }

  @override
  Future<bool> canPostPromotedNotifications() async =>
      LiveUpdatesBridge.canPostPromotedNotifications();

  @override
  Future<bool> isPromoted(String id) async =>
      _call(() => LiveUpdatesBridge.isPromoted(_j(id)));

  @override
  Future<String> start(
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async {
    warnIfUntitled(content);
    final json = await encodeContent(content);
    return _call(
      () =>
          LiveUpdatesBridge.start(_j(json)).toDartString(releaseOriginal: true),
    );
  }

  @override
  Future<String?> startOrUpdate(
    String key,
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async {
    warnIfUntitled(content);
    final json = await encodeContent(content);
    return _call(
      () => LiveUpdatesBridge.startOrUpdate(
        _j(key),
        _j(json),
      )?.toDartString(releaseOriginal: true),
    );
  }

  @override
  Future<String?> idForKey(String key) async =>
      LiveUpdatesBridge.idForKey(_j(key))?.toDartString(releaseOriginal: true);

  @override
  Future<String?> idForKeyIncludingEnded(String key) async =>
      LiveUpdatesBridge.idForKeyIncludingEnded(_j(key))
          ?.toDartString(releaseOriginal: true);

  @override
  Future<String?> keyForId(String id) async => _keyForId(id);

  String? _keyForId(String id) =>
      LiveUpdatesBridge.keyForId(_j(id))?.toDartString(releaseOriginal: true);

  @override
  Future<String?> stateForId(String id) async =>
      LiveUpdatesBridge.stateOf(_j(id))?.toDartString(releaseOriginal: true);

  // The key of a keyed update is its id.
  @override
  Future<String?> stateForKey(String key) => stateForId(key);

  @override
  Stream<LiveUpdateActionEvent> actions({String? updateId}) =>
      _actions.stream(updateId).map((e) => e.$1);

  @override
  Future<void> setBackgroundActionHandler(int dispatcher, int handler) async =>
      _call(
        () => LiveUpdatesBridge.setBackgroundActionHandler(dispatcher, handler),
      );

  @override
  Future<int?> backgroundActionHandler() async {
    final raw = LiveUpdatesBridge.backgroundActionHandler();
    return raw == 0 ? null : raw;
  }

  @override
  Future<List<LiveUpdateActionEvent>> takeQueuedActions() async {
    // Only the background engine takes presses: it gets no starts or taps
    // kept for the app's engine.
    LiveUpdatesBridge.markBackgroundEngine(_engineId);
    final queued = LiveUpdatesBridge.takeQueuedActions();
    return [
      for (var i = 0; i < queued.length; i++)
        if (queued[i]?.toDartString(releaseOriginal: true) case final s?)
          ?parsePress(s),
    ];
  }

  @override
  Future<LiveUpdateActionEvent?> takeQueuedAction() async {
    LiveUpdatesBridge.markBackgroundEngine(_engineId);
    // A malformed press is skipped; the platform drops it after a few runs.
    while (true) {
      final json = LiveUpdatesBridge.takeQueuedAction()?.toDartString(
        releaseOriginal: true,
      );
      if (json == null) return null;
      if (parsePress(json) case final press?) return press;
    }
  }

  @override
  Future<void> queuedActionHandled(String id) async =>
      LiveUpdatesBridge.queuedActionHandled(_j(id));

  @override
  Future<void> backgroundActionsDone() async =>
      LiveUpdatesBridge.backgroundActionsDone();

  @override
  Future<void> update(String id, LiveUpdateContent content) async {
    warnIfUntitled(content);
    final json = await encodeContent(content);
    _call(() => LiveUpdatesBridge.update(_j(id), _j(json)));
  }

  @override
  Future<void> end(
    String id, {
    LiveUpdateContent? finalContent,
    Duration? dismissAfter,
  }) async {
    // A picture that cannot be stored is left out: the update still ends.
    final json = finalContent == null
        ? null
        : await encodeFinalContent(finalContent);
    _call(
      () => LiveUpdatesBridge.end(
        _j(id),
        json == null ? null : _j(json),
        // No duration given (-1) keeps the ended update for four hours, as
        // the iOS default policy does; 0 removes it immediately.
        dismissSeconds(dismissAfter),
      ),
    );
  }

  @override
  Future<List<String>> activeIds() async => _activeIds(includeEnded: false);

  @override
  Future<List<String>> activeIdsIncludingEnded() async =>
      _activeIds(includeEnded: true);

  @override
  Future<List<(String, String?)>> activeWithKeys({
    bool includeEnded = false,
  }) async => [
    for (final id in _activeIds(includeEnded: includeEnded))
      (id, _keyForId(id)),
  ];

  List<String> _activeIds({required bool includeEnded}) {
    final ids = includeEnded
        ? LiveUpdatesBridge.activeIdsIncludingEnded()
        : LiveUpdatesBridge.activeIds();
    return [
      for (var i = 0; i < ids.length; i++)
        ids[i]!.toDartString(releaseOriginal: true),
    ];
  }

  @override
  Future<void> remove(String key) async =>
      _call(() => LiveUpdatesBridge.remove(_j(key)));

  @override
  Future<void> endAll({bool forgetDismissed = false}) async =>
      _call(() => LiveUpdatesBridge.endAll(forgetDismissed));

  @override
  Stream<(String, String)> get events => _lifecycle.events;

  @override
  Stream<String> get startedIds => _lifecycle.startedIds;

  @override
  Stream<LiveUpdateTap> get taps => _taps.stream;

  @override
  Future<LiveUpdateTap?> launchTap() async =>
      switch (LiveUpdatesBridge.launchTap(_engineId)
          ?.toDartString(releaseOriginal: true)) {
        final json? => parseTap(json),
        null => null,
      };

  @override
  Future<bool> handleRemotePayload(Map<String, Object?> data) async =>
      _call(() => LiveUpdatesBridge.handleRemotePayload(_j(jsonEncode(data))));

  @override
  Future<bool> canSchedule() async => LiveUpdatesBridge.canSchedule();

  @override
  Future<bool> canScheduleExactly() async =>
      LiveUpdatesBridge.canScheduleExactly();

  @override
  Future<bool> openExactAlarmSettings() async =>
      LiveUpdatesBridge.openExactAlarmSettings();

  @override
  Future<bool> openSettings() async => LiveUpdatesBridge.openSettings();

  @override
  Future<LiveUpdateDiagnostics> diagnose({
    String androidChannelId = AndroidLiveUpdateOptions.defaultChannelId,
  }) async {
    final channel = _j(androidChannelId);
    final String json;
    try {
      json = LiveUpdatesBridge.diagnosticsJson(channel)
          .toDartString(releaseOriginal: true);
    } finally {
      channel.release();
    }
    return androidDiagnostics(switch (jsonDecode(json)) {
      final Map<String, Object?> facts => facts,
      _ => const {},
    }, channelId: androidChannelId);
  }

  @override
  Future<void> schedule(
    String key,
    LiveUpdateContent content, {
    required DateTime at,
    LiveUpdatePush push = LiveUpdatePush.none,
    AndroidScheduleOptions android = const AndroidScheduleOptions(),
  }) async {
    warnIfUntitled(content);
    final json = await encodeContent(content, const {}, at);
    _call(
      () => LiveUpdatesBridge.schedule(
        _j(key),
        _j(json),
        at.millisecondsSinceEpoch,
        android.exact,
        android.window.inMilliseconds,
      ),
    );
  }

  @override
  Future<void> reschedule(
    String key, {
    required DateTime at,
    LiveUpdateContent? content,
  }) async {
    if (content != null) warnIfUntitled(content);
    final json = content == null
        ? null
        : await encodeContent(content, const {}, at);
    _call(
      () => LiveUpdatesBridge.reschedule(
        _j(key),
        json == null ? null : _j(json),
        at.millisecondsSinceEpoch,
      ),
    );
  }

  @override
  Future<List<(String, DateTime)>> scheduled() async => parseSchedules(
    LiveUpdatesBridge.scheduledJson().toDartString(releaseOriginal: true),
  );

  @override
  Future<void> cancelAllScheduled() async =>
      _call(LiveUpdatesBridge.cancelAllScheduled);

  @override
  Future<void> cancelScheduled(String key) async =>
      _call(() => LiveUpdatesBridge.cancelScheduled(_j(key)));
}
