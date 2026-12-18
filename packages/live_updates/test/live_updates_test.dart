import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/live_updates_platform_interface.dart';

class FakePlatform extends NoopLiveUpdatesPlatform {
  final calls = <String>[];
  final taps$ = StreamController<LiveUpdateTap>.broadcast();

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<String> start(
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async {
    calls.add('start:${content.title}');
    return 'a1';
  }

  @override
  Future<void> update(String id, LiveUpdateContent content) async =>
      calls.add('update:$id:${content.progress}');

  @override
  Future<void> end(
    String id, {
    LiveUpdateContent? finalContent,
    Duration? dismissAfter,
  }) async => calls.add('end:$id:${dismissAfter?.inSeconds}');

  @override
  Future<List<String>> activeIds() async => ['a1', 'a2'];

  @override
  Future<bool> isPromoted(String id) async => id == 'a1';

  @override
  Stream<LiveUpdateTap> get taps => taps$.stream;

  @override
  Future<String?> stateForId(String id) async =>
      {'a1': 'stale', 'a2': 'ended'}[id];

  @override
  Future<String?> stateForKey(String key) async =>
      {'order-1': 'dismissed', 'later': 'pending'}[key];
}

void main() {
  late FakePlatform fake;
  setUp(() => LiveUpdatesPlatform.instance = fake = FakePlatform());

  test('an empty key is an ArgumentError, in the returned future', () async {
    const content = LiveUpdateContent(title: 'T');
    final calls = <String, Future<Object?> Function()>{
      'startOrUpdate': () => LiveUpdates.startOrUpdate('', content),
      'stateOf': () => LiveUpdates.stateOf(''),
      'find': () => LiveUpdates.find('', includeEnded: true),
      'remove': () => LiveUpdates.remove(''),
      'schedule': () => LiveUpdates.schedule('', content, at: DateTime(2030)),
      'findScheduled': () => LiveUpdates.findScheduled(''),
      'cancelScheduled': () => LiveUpdates.cancelScheduled(''),
    };
    for (final MapEntry(:key, :value) in calls.entries) {
      await expectLater(value(), throwsArgumentError, reason: key);
    }
    expect(fake.calls, isEmpty);
  });

  test('start, update and end go to the platform', () async {
    expect(await LiveUpdates.isSupported(), isTrue);
    final u = await LiveUpdates.start(const LiveUpdateContent(title: 'Pizza'));
    expect(u.id, 'a1');
    await u.update(const LiveUpdateContent(title: 'Pizza', progress: .5));
    await u.end(dismissAfter: const Duration(seconds: 3));
    expect(fake.calls, ['start:Pizza', 'update:a1:0.5', 'end:a1:3']);
  });

  test('state and stateOf report the current state', () async {
    final [a1, a2] = await LiveUpdates.active();
    expect(await a1.state(), LiveUpdateState.stale);
    expect(await a2.state(), LiveUpdateState.ended);
    expect(await LiveUpdates.stateOf('order-1'), LiveUpdateState.dismissed);
    // A state the API does not know (such as a scheduled one) is null.
    expect(await LiveUpdates.stateOf('later'), isNull);
    expect(await LiveUpdates.stateOf('order-2'), isNull);
  });

  test('isPromoted asks the platform for that update', () async {
    final [a1, a2] = await LiveUpdates.active();
    expect(await a1.isPromoted(), isTrue);
    expect(await a2.isPromoted(), isFalse);
  });

  test('active returns handles', () async {
    expect((await LiveUpdates.active()).map((u) => u.id), ['a1', 'a2']);
  });

  test('includeEnded falls back to running updates by default', () async {
    // A platform without the new methods returns running ones only.
    expect((await LiveUpdates.active(includeEnded: true)).map((u) => u.id), [
      'a1',
      'a2',
    ]);
    LiveUpdatesPlatform.instance = _RunningOnlyPlatform();
    expect((await LiveUpdates.find('k', includeEnded: true))?.id, 'id-k');
    expect(await LiveUpdates.find('other', includeEnded: true), isNull);
  });

  test('taps are forwarded', () async {
    final next = LiveUpdates.onTap.first;
    const tap = LiveUpdateTap(updateId: 'a1', key: 'k', route: '/orders/1');
    fake.taps$.add(tap);
    expect(await next, tap);
  });

  group('events', eventTests);
  group('keys and actions', keyedTests);
  group('broadcast', broadcastTests);
  group('background handler', backgroundHandlerTests);

  test('noop platform is safe', () async {
    LiveUpdatesPlatform.instance = NoopLiveUpdatesPlatform();
    expect(await LiveUpdates.isSupported(), isFalse);
    final u = await LiveUpdates.start(const LiveUpdateContent(title: 'x'));
    await u.update(const LiveUpdateContent(title: 'y'));
    await u.end();
    expect(await u.isPromoted(), isFalse);
    expect(await LiveUpdates.active(), isEmpty);
  });
}

class EventsPlatform extends NoopLiveUpdatesPlatform {
  final controller = StreamController<(String, String)>.broadcast();
  bool endedAll = false;
  bool failingKeys = false;

  /// What [stateForId] reports for every id.
  String? state;

  /// Whether [stateForId] fails (a moment later).
  bool failingState = false;

  @override
  Stream<(String, String)> get events => controller.stream;

  @override
  Future<String?> stateForId(String id) async {
    if (failingState) {
      await Future<void>.delayed(Duration.zero);
      throw const LiveUpdateException('state failed');
    }
    return state;
  }

  @override
  Future<String?> keyForId(String id) async {
    if (failingKeys) throw const LiveUpdateException('key failed');
    return null;
  }

  @override
  Future<void> endAll({bool forgetDismissed = false}) async => endedAll = true;
}

void eventTests() {
  late EventsPlatform p;
  setUp(() => LiveUpdatesPlatform.instance = p = EventsPlatform());

  test('states are filtered by id and mapped', () async {
    final update = (await LiveUpdates.active()).firstOrNull;
    expect(update, isNull);
    final started = LiveUpdates.onStarted.first;
    p.controller.add(('x', 'started'));
    final u = await started;
    expect(u.id, 'x');
    final states = u.states.take(2).toList();
    p.controller
      ..add(('y', 'dismissed'))
      ..add(('x', 'stale'))
      ..add(('x', 'pending'))
      ..add(('x', 'dismissed'));
    expect(await states, [LiveUpdateState.stale, LiveUpdateState.dismissed]);
  });

  test('endAll', () async {
    await LiveUpdates.endAll();
    expect(p.endedAll, isTrue);
  });

  test('pushTokens is done once the platform has no more tokens', () async {
    p.state = 'active';
    final started = LiveUpdates.onStarted.first;
    p.controller.add(('x', 'started'));
    final u = await started;
    // Android has none: done at once, also while the update runs.
    expect(
      await u.pushTokens.toList().timeout(const Duration(seconds: 2)),
      isEmpty,
    );
  });

  test('a state read that fails after pushTokens is done is not '
      'reported', () async {
    final started = LiveUpdates.onStarted.first;
    p.controller.add(('x', 'started'));
    final u = await started;
    p.failingState = true;
    expect(
      await u.pushTokens.toList().timeout(const Duration(seconds: 2)),
      isEmpty,
    );
    // The read fails after the stream is done.
    await Future<void>.delayed(const Duration(milliseconds: 10));
  });

  test('a start whose key cannot be read comes without one, with a '
      'warning', () async {
    final printed = <String?>[];
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) => printed.add(message);
    addTearDown(() => debugPrint = original);
    p.failingKeys = true;
    final started = LiveUpdates.onStarted.first;
    // On Android the id of an update started with a key is the key.
    p.controller.add(('order-42', 'started'));
    final u = await started;
    expect(u.id, 'order-42');
    expect(u.key, isNull);
    expect(printed, hasLength(1));
    // The id is not printed, only the short stand-in of `toString()`.
    final stand = RegExp('#[0-9a-f]{8}').firstMatch('$u')?[0];
    expect(stand, isNotNull);
    expect(
      printed.single,
      startsWith('live_updates: the key of $stand could not'),
    );
    expect(printed.single, isNot(contains('order-42')));
  });
}

/// A platform that implements only the running-only lookups.
class _RunningOnlyPlatform extends NoopLiveUpdatesPlatform {
  @override
  Future<String?> idForKey(String key) async => key == 'k' ? 'id-k' : null;
}

class KeyedPlatform extends NoopLiveUpdatesPlatform {
  final ids = <String, String>{};

  /// Keys and ids of ended updates that are still shown.
  final endedIds = <String, String>{};

  /// Keys of more running updates, by id (a key can have more than one).
  final extraKeys = <String, String>{};
  final calls = <String>[];

  /// Ids whose end fails.
  final failingEnds = <String>{};
  var failingCancel = false;
  var failingList = false;

  @override
  Future<void> cancelScheduled(String key) async {
    if (failingCancel) throw const LiveUpdateException('cancel failed');
    calls.add('cancelScheduled:$key');
  }

  @override
  Future<void> end(
    String id, {
    LiveUpdateContent? finalContent,
    Duration? dismissAfter,
  }) async {
    if (failingEnds.contains(id)) throw const LiveUpdateException('failed');
    calls.add('end:$id:${dismissAfter?.inSeconds}');
  }

  final actionsController = StreamController<LiveUpdateActionEvent>.broadcast();
  var counter = 0;

  @override
  Future<String?> startOrUpdate(
    String key,
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async => ids.putIfAbsent(key, () => 'id${counter++}');

  @override
  Future<String?> idForKey(String key) async => ids[key];

  @override
  Future<String?> idForKeyIncludingEnded(String key) async =>
      ids[key] ?? endedIds[key];

  @override
  Future<List<String>> activeIdsIncludingEnded() async {
    if (failingList) throw const LiveUpdateException('list failed');
    return [...ids.values, ...extraKeys.keys, ...endedIds.values];
  }

  @override
  Future<String?> keyForId(String id) async =>
      extraKeys[id] ??
      [
        ...ids.entries,
        ...endedIds.entries,
      ].where((e) => e.value == id).firstOrNull?.key;

  @override
  Stream<LiveUpdateActionEvent> actions({String? updateId}) => actionsController
      .stream
      .where((e) => updateId == null || e.updateId == updateId);
}

void keyedTests() {
  late KeyedPlatform p;
  setUp(() => LiveUpdatesPlatform.instance = p = KeyedPlatform());

  test('startOrUpdate and find use the key', () async {
    const c = LiveUpdateContent(title: 'T');
    final a = (await LiveUpdates.startOrUpdate('k', c))!;
    final b = (await LiveUpdates.startOrUpdate('k', c))!;
    expect(b, a);
    expect(await LiveUpdates.find('k'), a);
    expect(await LiveUpdates.find('other'), isNull);
  });

  test(
    'remove cancels the schedule, then ends every update with the key',
    () async {
      p.ids['k'] = 'running';
      p.endedIds['k2'] = 'ended';
      p.extraKeys['dup'] = 'k';
      await LiveUpdates.remove('k');
      expect(p.calls, ['cancelScheduled:k', 'end:running:0', 'end:dup:0']);
      p.calls.clear();
      await LiveUpdates.remove('k2', includeScheduled: false);
      expect(p.calls, ['end:ended:0']);
    },
  );

  test('remove ends the others when one fails, then throws', () async {
    p.ids['k'] = 'running';
    p.extraKeys['dup'] = 'k';
    p.failingEnds.add('running');
    await expectLater(
      LiveUpdates.remove('k'),
      throwsA(isA<LiveUpdateException>()),
    );
    expect(p.calls, ['cancelScheduled:k', 'end:dup:0']);
  });

  test('remove ends updates when cancelling fails', () async {
    p.ids['k'] = 'running';
    p.failingCancel = true;
    p.failingEnds.add('running');
    p.extraKeys['dup'] = 'k';
    await expectLater(
      LiveUpdates.remove('k'),
      throwsA(
        isA<LiveUpdateException>().having(
          (e) => e.message,
          'message',
          'cancel failed',
        ),
      ),
    );
    expect(p.calls, ['end:dup:0']);
  });

  test('remove throws the first error when listing fails too', () async {
    p.failingCancel = true;
    p.failingList = true;
    await expectLater(
      LiveUpdates.remove('k'),
      throwsA(
        isA<LiveUpdateException>().having(
          (e) => e.message,
          'message',
          'cancel failed',
        ),
      ),
    );
  });

  test('includeEnded also returns ended updates still shown', () async {
    p.ids['k'] = 'running';
    p.endedIds['old'] = 'ended';
    expect(await LiveUpdates.find('old'), isNull);
    final ended = await LiveUpdates.find('old', includeEnded: true);
    expect(ended?.id, 'ended');
    expect(ended?.key, 'old');
    expect((await LiveUpdates.active()).map((u) => u.id), isEmpty);
    expect(
      (await LiveUpdates.active(includeEnded: true)).map((u) => (u.id, u.key)),
      [('running', 'k'), ('ended', 'old')],
    );
  });

  test('actions are routed', () async {
    final u = (await LiveUpdates.startOrUpdate(
      'k',
      const LiveUpdateContent(title: 'T'),
    ))!;
    final global = LiveUpdates.onAction.first;
    final own = u.actions.first;
    final other = LiveUpdateActionEvent(
      id: 'p1',
      updateId: 'other',
      actionId: 'x',
      pressedAt: DateTime(2026),
    );
    final cancel = LiveUpdateActionEvent(
      id: 'p2',
      updateId: u.id,
      actionId: 'cancel',
      key: 'k',
      pressedAt: DateTime(2026),
    );
    p.actionsController
      ..add(other)
      ..add(cancel);
    expect(await global, other);
    expect(await own, cancel);
  });
}

class _ChannelPlatform extends NoopLiveUpdatesPlatform {
  String? channel;

  @override
  Future<String> start(
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async {
    channel = push.channelId;
    return 'c1';
  }
}

void broadcastTests() {
  late _ChannelPlatform p;
  setUp(() => LiveUpdatesPlatform.instance = p = _ChannelPlatform());

  test('passes the broadcast channel to the platform', () async {
    await LiveUpdates.start(
      const LiveUpdateContent(title: 'Score'),
      push: const LiveUpdatePush.channel('Q0g='),
    );
    expect(p.channel, 'Q0g=');
  });

  test('rejects an empty channel id with a failed future', () async {
    const score = LiveUpdateContent(title: 'Score');
    const empty = LiveUpdatePush.channel('');
    // Futures, not exceptions thrown by the call itself.
    await expectLater(
      LiveUpdates.start(score, push: empty),
      throwsArgumentError,
    );
    await expectLater(
      LiveUpdates.startOrUpdate('k', score, push: empty),
      throwsArgumentError,
    );
    await expectLater(
      LiveUpdates.schedule('k', score, at: DateTime(2026), push: empty),
      throwsArgumentError,
    );
    // A schedule cannot join a broadcast channel, whatever the platform does.
    await expectLater(
      LiveUpdates.schedule(
        'k',
        score,
        at: DateTime(2026),
        push: const LiveUpdatePush.channel('Q0g='),
      ),
      throwsA(
        isA<LiveUpdateException>().having(
          (e) => e.reason,
          'reason',
          LiveUpdateFailure.unsupported,
        ),
      ),
    );
  });

  test('push kinds compare by value and tell what they request', () {
    expect(LiveUpdatePush.none.usesToken, isFalse);
    expect(LiveUpdatePush.none.channelId, isNull);
    expect(LiveUpdatePush.token.usesToken, isTrue);
    expect(LiveUpdatePush.token.channelId, isNull);
    const channel = LiveUpdatePush.channel('Q0g=');
    expect(channel.usesToken, isFalse);
    expect(channel.channelId, 'Q0g=');
    expect(channel, const LiveUpdatePush.channel('Q0g='));
    expect(channel, isNot(const LiveUpdatePush.channel('other')));
    expect(channel.hashCode, const LiveUpdatePush.channel('Q0g=').hashCode);
    expect(LiveUpdatePush.token, isNot(LiveUpdatePush.none));
  });
}

void backgroundHandlerTests() {
  test('background handler must be a top-level or static function', () {
    expect(
      () => LiveUpdates.setBackgroundActionHandler((event) async {}),
      throwsArgumentError,
    );
  });
}
