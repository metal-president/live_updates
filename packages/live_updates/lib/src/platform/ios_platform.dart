import 'dart:async';
import 'dart:convert';
import 'dart:ffi' show Void;
import 'dart:ui' show PlatformDispatcher;

import 'package:objective_c/objective_c.dart' as objc;

import '../diagnostics.dart';
import '../ios/bindings.g.dart';
import '../models.dart';
import 'buffered_broadcast.dart';
import 'observed_broadcast.dart';
import 'wire.dart';
import 'content_encoder.dart';
import 'lifecycle_events.dart';
import 'live_updates_platform.dart';
import 'token_store.dart';

/// iOS backend: FFIgen bindings to the Swift `LiveUpdatesBridge`.
class IosLiveUpdatesPlatform extends LiveUpdatesPlatform with ContentEncoder {
  @override
  String? get imageDirectory =>
      LiveUpdatesBridge.imageDirectory()?.toDartString();

  @override
  String get missingImageDirectoryHint =>
      'Images need an App Group shared with the widget extension. Run '
      '`dart run live_updates:create ios` and enable the App Group '
      'capability for Runner and the widget (see '
      'https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/ios-setup.md).';

  @override
  bool get storesIconAssets => true;

  @override
  Future<void> preloadIcons(List<String> assets) => storeIconAssets(assets);

  late final _taps = BufferedBroadcast<LiveUpdateTap>(
    (add) => LiveUpdatesBridge.observeTaps(
      ObjCBlock_ffiVoid_NSString.listener((t) {
        if (parseTap(t.toDartString()) case final tap?) add(tap);
      }),
      engineId: _engineId,
    ),
  );
  late final _tokens = TokenStore(
    (report) => LiveUpdatesBridge.observeTokens(
      ObjCBlock_ffiVoid_NSString.listener((t) {
        if (parseToken(t.toDartString()) case (
          final type,
          final update,
          final token,
        )) {
          report(type, update, token);
        }
      }),
      engineId: _engineId,
    ),
  );
  // Each press travels with its JSON, which goes back to the bridge as it
  // came when a press is handed back.
  late final _actions = ObservedBroadcast<(LiveUpdateActionEvent, String)>(
    keyOf: (e) => e.$1.updateId,
    attach: (add, keys, held) => LiveUpdatesBridge.observeActions(
      ObjCBlock_ffiVoid_NSString.listener((e) {
        final json = e.toDartString();
        if (parsePress(json) case final press?) add((press, json));
      }),
      activityIds: _nsList(keys),
      heldIds: _nsList(held),
      engineId: _engineId,
    ),
    setFilter: (keys, held) => LiveUpdatesBridge.setActionFilter(
      _nsList(keys),
      heldIds: _nsList(held),
      engineId: _engineId,
    ),
    detach: () => LiveUpdatesBridge.unobserveActions(_engineId),
    requeue: (events) => LiveUpdatesBridge.requeueActions(
      objc.NSArray.of([for (final (_, json) in events) json.toNSString()]),
    ),
  );
  late final _lifecycle = LifecycleEvents(
    (add) => LiveUpdatesBridge.observeActivities(
      ObjCBlock_ffiVoid_NSString.listener((e) {
        if (parseEvent(e.toDartString()) case (final id, final event)) {
          add(id, event);
        }
      }),
      engineId: _engineId,
    ),
  );

  /// Identifies this isolate's engine, so the plugin drops its handlers
  /// when the engine goes away.
  static int get _engineId => PlatformDispatcher.instance.engineId ?? 0;

  static objc.NSArray? _nsList(Set<String>? values) => values == null
      ? null
      : objc.NSArray.of([for (final v in values) v.toNSString()]);

  static objc.NSString _ns(String s) => s.toNSString();

  @override
  Future<bool> isSupported() async => LiveUpdatesBridge.isSupported();

  /// The request keys of [push].
  static Map<String, Object?> _push(LiveUpdatePush push) => {
    'enablePushUpdates': push.usesToken,
    'broadcastChannelId': ?push.channelId,
  };

  @override
  Future<String> start(
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async {
    final json = await encodeContent(content, _push(push));
    try {
      final id = LiveUpdatesBridge.start(_ns(json));
      if (id == null) throw StateError('ActivityKit returned no activity');
      return id.toDartString();
    } on objc.NSErrorException catch (e) {
      throw _exception(e.error);
    }
  }

  /// The exception for an error of the Swift bridge, whose code in its
  /// domain is the reason (`LiveUpdatesBridge.Failure`).
  static LiveUpdateException _exception(objc.NSError error) =>
      LiveUpdateException(
        error.localizedDescription.toDartString(),
        reason: error.domain.toDartString() == 'live_updates'
            ? failureFromCode(error.code)
            : LiveUpdateFailure.other,
      );

  Future<void> _await(
    void Function(objc.ObjCBlock<Void Function(objc.NSError?)>) call,
  ) {
    final done = Completer<void>();
    call(
      ObjCBlock_ffiVoid_NSError.listener((error) {
        error == null ? done.complete() : done.completeError(_exception(error));
      }),
    );
    return done.future;
  }

  @override
  Future<String?> startOrUpdate(
    String key,
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async {
    final json = await encodeContent(content, _push(push));
    final result = Completer<String?>();
    LiveUpdatesBridge.startOrUpdate(
      _ns(key),
      json: _ns(json),
      // Neither an id nor an error: the user dismissed the activity with
      // that key, so nothing is shown.
      completion: ObjCBlock_ffiVoid_NSString_NSError.listener((id, error) {
        if (error != null) {
          result.completeError(_exception(error));
        } else {
          result.complete(id?.toDartString());
        }
      }),
    );
    return result.future;
  }

  @override
  Future<String?> idForKey(String key) async =>
      LiveUpdatesBridge.idForKey(_ns(key))?.toDartString();

  @override
  Future<String?> idForKeyIncludingEnded(String key) async =>
      LiveUpdatesBridge.idForKeyIncludingEnded(_ns(key))?.toDartString();

  @override
  Future<String?> keyForId(String id) async => _keyForId(id);

  String? _keyForId(String id) =>
      LiveUpdatesBridge.keyForId(_ns(id))?.toDartString();

  @override
  Future<String?> stateForId(String id) async =>
      LiveUpdatesBridge.stateForId(_ns(id))?.toDartString();

  @override
  Future<String?> stateForKey(String key) async =>
      LiveUpdatesBridge.stateForKey(_ns(key))?.toDartString();

  @override
  Stream<LiveUpdateActionEvent> actions({String? updateId}) =>
      _actions.stream(updateId).map((e) => e.$1);

  @override
  Future<void> setBackgroundActionHandler(int dispatcher, int handler) async =>
      LiveUpdatesBridge.setBackgroundActionHandler(
        dispatcher,
        handler: handler,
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
    return [
      for (final o in LiveUpdatesBridge.takeQueuedActions().asDart())
        ?parsePress(objc.NSString.as(o).toDartString()),
    ];
  }

  @override
  Future<LiveUpdateActionEvent?> takeQueuedAction() async {
    LiveUpdatesBridge.markBackgroundEngine(_engineId);
    // A malformed press is skipped; the platform drops it after a few runs.
    while (true) {
      final json = LiveUpdatesBridge.takeQueuedAction()?.toDartString();
      if (json == null) return null;
      if (parsePress(json) case final press?) return press;
    }
  }

  @override
  Future<void> queuedActionHandled(String id) async =>
      LiveUpdatesBridge.queuedActionHandled(id.toNSString());

  @override
  Future<void> backgroundActionsDone() async =>
      LiveUpdatesBridge.backgroundActionsDone();

  @override
  Future<void> update(String id, LiveUpdateContent content) async {
    final json = await encodeContent(content);
    await _await(
      (cb) =>
          LiveUpdatesBridge.update(_ns(id), json: _ns(json), completion: cb),
    );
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
    await _await(
      (cb) => LiveUpdatesBridge.end(
        _ns(id),
        json: json == null ? null : _ns(json),
        dismissAfter: dismissSeconds(dismissAfter),
        completion: cb,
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

  List<String> _activeIds({required bool includeEnded}) => [
    for (final o
        in (includeEnded
                ? LiveUpdatesBridge.activeIdsIncludingEnded()
                : LiveUpdatesBridge.activeIds())
            .asDart())
      objc.NSString.as(o).toDartString(),
  ];

  @override
  Future<void> endAll({bool forgetDismissed = false}) async {
    final done = Completer<void>();
    LiveUpdatesBridge.endAll(
      forgetDismissed,
      completion: ObjCBlock_ffiVoid.listener(done.complete),
    );
    await done.future;
  }

  @override
  Stream<(String, String)> get events => _lifecycle.events;

  @override
  Stream<String> get startedIds => _lifecycle.startedIds;

  @override
  Stream<LiveUpdateToken> get tokens => _tokens.stream;

  @override
  Stream<LiveUpdateTap> get taps => _taps.stream;

  // The native answer waits until the launch is decided, and never changes
  // afterwards.
  Future<LiveUpdateTap?>? _launchTap;

  @override
  Future<LiveUpdateTap?> launchTap() => _launchTap ??= () {
    final answer = Completer<String>();
    LiveUpdatesBridge.launchTap(
      ObjCBlock_ffiVoid_NSString.listener(
        (t) => answer.complete(t.toDartString()),
      ),
      engineId: _engineId,
    );
    return answer.future.then((json) => json.isEmpty ? null : parseTap(json));
  }();

  @override
  Future<bool> handleRemotePayload(Map<String, Object?> data) async => false;

  @override
  Future<bool> canSchedule() async => LiveUpdatesBridge.canSchedule();

  @override
  Future<void> schedule(
    String key,
    LiveUpdateContent content, {
    required DateTime at,
    LiveUpdatePush push = LiveUpdatePush.none,
    AndroidScheduleOptions android = const AndroidScheduleOptions(),
  }) async {
    final json = await encodeContent(content, _push(push), at);
    await _await(
      (cb) => LiveUpdatesBridge.schedule(
        _ns(key),
        json: _ns(json),
        at: at.millisecondsSinceEpoch / 1000,
        completion: cb,
      ),
    );
  }

  @override
  Future<void> reschedule(
    String key, {
    required DateTime at,
    LiveUpdateContent? content,
  }) async {
    final json = content == null
        ? null
        : await encodeContent(content, const {}, at);
    await _await(
      (cb) => LiveUpdatesBridge.reschedule(
        _ns(key),
        json: json == null ? null : _ns(json),
        at: at.millisecondsSinceEpoch / 1000,
        completion: cb,
      ),
    );
  }

  @override
  Future<bool> openSettings() {
    final done = Completer<bool>();
    LiveUpdatesBridge.openSettings(
      ObjCBlock_ffiVoid_bool.listener(done.complete),
    );
    return done.future;
  }

  @override
  Future<List<(String, DateTime)>> scheduled() async =>
      parseSchedules(LiveUpdatesBridge.scheduledJson().toDartString());

  @override
  Future<LiveUpdateDiagnostics> diagnose({
    String androidChannelId = AndroidLiveUpdateOptions.defaultChannelId,
  }) async => diagnoseIos();

  @override
  Future<void> cancelAllScheduled() async {
    final done = Completer<void>();
    LiveUpdatesBridge.cancelAllScheduled(
      ObjCBlock_ffiVoid.listener(done.complete),
    );
    await done.future;
  }

  @override
  Future<void> cancelScheduled(String key) async {
    final done = Completer<void>();
    LiveUpdatesBridge.cancelScheduled(
      _ns(key),
      completion: ObjCBlock_ffiVoid.listener(done.complete),
    );
    await done.future;
  }
}

/// [LiveUpdates.diagnose] on iOS, also below iOS 16.2.
LiveUpdateDiagnostics diagnoseIos() => iosDiagnostics(switch (jsonDecode(
  LiveUpdatesBridge.diagnosticsJson().toDartString(),
)) {
  final Map<String, Object?> facts => facts,
  _ => const {},
});
