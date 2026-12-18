// Events, presses, taps and tokens reach the app once, whenever it listens
// (API review E1-E5, A1, A2, F4, F5, B4).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/live_updates_platform_interface.dart';
import 'package:live_updates/src/platform/lifecycle_events.dart';
import 'package:live_updates/src/platform/token_store.dart';
import 'package:live_updates/testing.dart';

const _content = LiveUpdateContent(title: 'Order', route: '/orders/1');

const _buttons = LiveUpdateContent(
  title: 'Ride',
  actions: [
    LiveUpdateAction(id: 'details', title: 'Details', opensApp: true),
    LiveUpdateAction(id: 'cancel', title: 'Cancel'),
  ],
);

@pragma('vm:entry-point')
Future<void> _onBackground(LiveUpdateActionEvent event) async {}

void main() {
  late FakeLiveUpdates fake;
  setUp(() {
    fake = FakeLiveUpdates(clock: () => DateTime(2026, 12, 16, 12))..install();
    addTearDown(fake.uninstall);
  });

  group('states (E1)', () {
    test('a listener first gets the current state', () async {
      final u = await LiveUpdates.start(_content);
      fake.simulateState(u.id, LiveUpdateState.stale);
      // Listened to after the change: it still learns the state.
      expect(await u.states.first, LiveUpdateState.stale);
    });

    test('a change right after start is not missed', () async {
      final u = await LiveUpdates.start(_content);
      // The user dismisses it before the app listens.
      fake.simulateState(u.id, LiveUpdateState.dismissed);
      final states = <LiveUpdateState>[];
      final sub = u.states.listen(states.add);
      await pumpEventQueue();
      expect(states, [LiveUpdateState.dismissed]);
      await sub.cancel();
    });

    test('a change while the current state is read wins', () async {
      final slow = _SlowStatePlatform();
      fake.uninstall();
      final previous = LiveUpdatesPlatform.instance;
      addTearDown(() => LiveUpdatesPlatform.instance = previous);
      LiveUpdatesPlatform.instance = slow;
      final u = (await LiveUpdates.active()).single;
      final states = <LiveUpdateState>[];
      final sub = u.states.listen(states.add);
      // The change arrives before the read, which returns the old state.
      slow.events$.add(('u1', 'stale'));
      await pumpEventQueue();
      slow.state.complete('active');
      await pumpEventQueue();
      expect(states, [LiveUpdateState.stale]);
      await sub.cancel();
    });

    test('a change after the read follows the current state', () async {
      final u = await LiveUpdates.start(_content);
      final states = <LiveUpdateState>[];
      final sub = u.states.listen(states.add);
      fake.simulateState(u.id, LiveUpdateState.stale);
      await pumpEventQueue();
      expect(states, [LiveUpdateState.active, LiveUpdateState.stale]);
      await sub.cancel();
    });

    test('an update that starts again reports its states again', () async {
      // On Android a keyed update keeps its id (the key) when it starts
      // again, and only `started` reports the new start.
      final platform = _EventsPlatform()..stateOf['order-1'] = 'active';
      fake.uninstall();
      final previous = LiveUpdatesPlatform.instance;
      addTearDown(() => LiveUpdatesPlatform.instance = previous);
      LiveUpdatesPlatform.instance = platform;
      final u = (await LiveUpdates.find('order-1'))!;
      final states = <LiveUpdateState>[];
      final sub = u.states.listen(states.add);
      await pumpEventQueue();
      platform.stateOf['order-1'] = 'ended';
      platform.events$.add(('order-1', 'ended'));
      await pumpEventQueue();
      platform.stateOf['order-1'] = 'active';
      platform.events$.add(('order-1', 'started'));
      await pumpEventQueue();
      platform.stateOf['order-1'] = 'ended';
      platform.events$.add(('order-1', 'ended'));
      await pumpEventQueue();
      expect(states, [
        LiveUpdateState.active,
        LiveUpdateState.ended,
        LiveUpdateState.active,
        LiveUpdateState.ended,
      ]);
      await sub.cancel();
    });

    test('a start that is stale at once reports stale', () async {
      final platform = _EventsPlatform()..stateOf['order-1'] = 'ended';
      fake.uninstall();
      final previous = LiveUpdatesPlatform.instance;
      addTearDown(() => LiveUpdatesPlatform.instance = previous);
      LiveUpdatesPlatform.instance = platform;
      final u = (await LiveUpdates.find('order-1'))!;
      final states = <LiveUpdateState>[];
      final sub = u.states.listen(states.add);
      await pumpEventQueue();
      platform.stateOf['order-1'] = 'stale';
      platform.events$.add(('order-1', 'started'));
      await pumpEventQueue();
      expect(states, [LiveUpdateState.ended, LiveUpdateState.stale]);
      await sub.cancel();
    });

    test('a state is not repeated', () async {
      final u = await LiveUpdates.start(_content);
      final states = <LiveUpdateState>[];
      final sub = u.states.listen(states.add);
      await pumpEventQueue();
      fake.simulateState(u.id, LiveUpdateState.stale);
      await u.update(_content.copyWith(endAt: DateTime(2026, 12, 16, 11)));
      await pumpEventQueue();
      expect(states, [LiveUpdateState.active, LiveUpdateState.stale]);
      await sub.cancel();
    });
  });

  group('starts (E1)', () {
    test('starts before anything listens reach the first listener', () async {
      fake.simulateRemoteStart(_content, key: 'a');
      fake.simulateRemoteStart(_content, key: 'b');
      final started = await LiveUpdates.onStarted.take(2).toList();
      expect(started.map((u) => u.key), ['a', 'b']);
    });

    test(
      'onStarted with first leaves the rest for the next listener',
      () async {
        fake.simulateRemoteStart(_content, key: 'a');
        fake.simulateRemoteStart(_content, key: 'b');
        expect((await LiveUpdates.onStarted.first).key, 'a');
        final next = await LiveUpdates.onStarted.first.timeout(
          const Duration(seconds: 1),
        );
        expect(next.key, 'b');
      },
    );

    test(
      'an await-for loop on onStarted that stops leaves the starts that came '
      'meanwhile',
      () async {
        final got = <String?>[];
        final busy = Completer<void>();
        final loop = () async {
          await for (final u in LiveUpdates.onStarted) {
            got.add(u.key);
            await busy.future;
            break;
          }
        }();
        await pumpEventQueue();
        fake.simulateRemoteStart(_content, key: 'a');
        await pumpEventQueue();
        // The loop is busy with the first start when the second comes.
        fake.simulateRemoteStart(_content, key: 'b');
        await pumpEventQueue();
        busy.complete();
        await loop;
        expect(got, ['a']);
        final next = await LiveUpdates.onStarted.first.timeout(
          const Duration(seconds: 1),
        );
        expect(next.key, 'b');
      },
    );

    test('watchActive gives the list, then each change', () async {
      final a = (await LiveUpdates.startOrUpdate('a', _content))!;
      final lists = <List<String?>>[];
      final sub = LiveUpdates.watchActive().listen(
        (l) => lists.add([for (final u in l) u.key]),
      );
      await pumpEventQueue();
      fake.simulateRemoteStart(_content, key: 'b');
      await pumpEventQueue();
      await a.end();
      await pumpEventQueue();
      expect(lists, [
        ['a'],
        ['a', 'b'],
        ['b'],
      ]);
      await sub.cancel();
    });

    test('watchActive does not miss a start while it reads', () async {
      final lists = <List<String?>>[];
      final sub = LiveUpdates.watchActive().listen(
        (l) => lists.add([for (final u in l) u.key]),
      );
      // Before the first read completes.
      fake.simulateRemoteStart(_content, key: 'a');
      await pumpEventQueue();
      expect(lists.last, ['a']);
      // An equal list is not repeated.
      expect(lists.where((l) => l.length == 1), hasLength(1));
      await sub.cancel();
    });

    test('watchActive does not take the starts kept for onStarted', () async {
      fake.simulateRemoteStart(_content, key: 'a');
      final sub = LiveUpdates.watchActive().listen((_) {});
      await pumpEventQueue();
      final started = await LiveUpdates.onStarted.first;
      expect(started.key, 'a');
      await sub.cancel();
    });

    test('a start reported twice is delivered once', () async {
      final events = LifecycleEvents((_) {});
      events
        ..add('x', 'started')
        ..add('x', 'active')
        ..add('x', 'started');
      final ids = <String>[];
      final sub = events.startedIds.listen(ids.add);
      await pumpEventQueue();
      events.add('x', 'started');
      await pumpEventQueue();
      expect(ids, ['x']);
      await sub.cancel();
    });

    test(
      'an update that starts again after it ended is reported again',
      () async {
        // On Android a keyed update keeps its id (the key) when it starts
        // again.
        final events = LifecycleEvents((_) {});
        final ids = <String>[];
        final all = <(String, String)>[];
        final sub = events.startedIds.listen(ids.add);
        final allSub = events.events.listen(all.add);
        events
          ..add('order-1', 'started')
          ..add('order-1', 'ended')
          ..add('order-1', 'started')
          ..add('order-1', 'dismissed')
          ..add('order-1', 'started');
        await pumpEventQueue();
        expect(ids, ['order-1', 'order-1', 'order-1']);
        expect(all.where((e) => e.$2 == 'started'), hasLength(3));
        await sub.cancel();
        await allSub.cancel();
      },
    );

    test('a kept start of an update that ended is not delivered', () async {
      final events = LifecycleEvents((_) {});
      events
        ..add('a', 'started')
        ..add('b', 'started')
        ..add('a', 'ended')
        ..add('c', 'started')
        ..add('c', 'dismissed');
      final ids = <String>[];
      final sub = events.startedIds.listen(ids.add);
      await pumpEventQueue();
      expect(ids, ['b']);
      await sub.cancel();
    });

    test('on Android every start is reported, also of a kept id', () async {
      // Android reports each start once and keeps a keyed update's id (the
      // key) when it starts again: a start the native side kept, whose end
      // it did not keep, must not hide the next start.
      final events = LifecycleEvents((_) {}, dedupeStarts: false);
      final ids = <String>[];
      events.add('order-1', 'started');
      final sub = events.startedIds.listen(ids.add);
      await pumpEventQueue();
      events.add('order-1', 'started');
      await pumpEventQueue();
      expect(ids, ['order-1', 'order-1']);
      await sub.cancel();
    });

    test('kept starts a listener left behind go to the next one', () async {
      final events = LifecycleEvents((_) {});
      events
        ..add('a', 'started')
        ..add('b', 'started');
      // The first listener stops after one start.
      expect(await events.startedIds.first, 'a');
      expect(
        await events.startedIds.first.timeout(const Duration(seconds: 1)),
        'b',
      );
    });

    test('kept starts stay kept while the only listener is paused', () async {
      final events = LifecycleEvents((_) {});
      events
        ..add('a', 'started')
        ..add('b', 'started');
      // As LiveUpdates.onStarted: asyncMap pauses while it maps a start.
      expect(await events.startedIds.asyncMap((id) async => id).first, 'a');
      expect(
        await events.startedIds.first.timeout(const Duration(seconds: 1)),
        'b',
      );
    });

    test('kept starts are bounded', () async {
      final events = LifecycleEvents((_) {});
      for (var i = 0; i < LifecycleEvents.maxKeptStarts + 5; i++) {
        events.add('u$i', 'started');
      }
      final ids = <String>[];
      final sub = events.startedIds.listen(ids.add);
      await pumpEventQueue();
      expect(ids, hasLength(LifecycleEvents.maxKeptStarts));
      expect(ids.first, 'u5');
      await sub.cancel();
    });
  });

  group('taps (A1, E5)', () {
    test('a tap carries the update id, key and route', () async {
      final u = (await LiveUpdates.startOrUpdate('order-1', _content))!;
      final next = LiveUpdates.onTap.first;
      fake.simulateTap(u.id);
      expect(
        await next,
        LiveUpdateTap(updateId: u.id, key: 'order-1', route: '/orders/1'),
      );
    });

    test('an await-for loop on onTap that stops leaves the taps that came '
        'meanwhile', () async {
      final a = (await LiveUpdates.startOrUpdate('a', _content))!;
      final b = (await LiveUpdates.startOrUpdate('b', _content))!;
      final got = <String?>[];
      final busy = Completer<void>();
      final loop = () async {
        await for (final tap in LiveUpdates.onTap) {
          got.add(tap.key);
          await busy.future;
          break;
        }
      }();
      await pumpEventQueue();
      fake.simulateTap(a.id);
      await pumpEventQueue();
      // The loop is busy with the first tap when the second comes.
      fake.simulateTap(b.id);
      await pumpEventQueue();
      busy.complete();
      await loop;
      expect(got, ['a']);
      final next = await LiveUpdates.onTap.first.timeout(
        const Duration(seconds: 1),
      );
      expect(next.key, 'b');
    });

    test('a tap on an update without a route is reported', () async {
      final u = await LiveUpdates.start(const LiveUpdateContent(title: 'T'));
      final next = LiveUpdates.onTap.first;
      fake.simulateTap(u.id);
      expect((await next).route, isNull);
    });

    test('the launch tap can be read from anywhere, any number of times', () {
      return Future(() async {
        final u = (await LiveUpdates.startOrUpdate('order-1', _content))!;
        fake.simulateLaunchTap(u.id);
        final router = await LiveUpdates.launchTap();
        final analytics = await LiveUpdates.launchTap();
        expect(router, analytics);
        expect(router?.key, 'order-1');
      });
    });
  });

  group('presses (A2, E2, F4)', () {
    test('a press carries the key, a unique id and the time', () async {
      final u = (await LiveUpdates.startOrUpdate('ride-1', _buttons))!;
      final presses = u.actions.take(2).toList();
      fake
        ..simulateAction(u.id, 'cancel')
        ..simulateAction(u.id, 'cancel');
      final [first, second] = await presses;
      expect(first.key, 'ride-1');
      expect(first.actionId, 'cancel');
      expect(first.pressedAt, DateTime(2026, 12, 16, 12));
      expect(first.id, isNot(second.id));
    });

    test('an open-app press never goes to the background handler', () async {
      await LiveUpdates.setBackgroundActionHandler(_onBackground);
      final u = await LiveUpdates.start(_buttons);
      expect(fake.simulateAction(u.id, 'details'), isFalse);
      expect(fake.backgroundActions, isEmpty);
      // However late the app listens, it gets the press.
      final press = await LiveUpdates.onAction.first;
      await pumpEventQueue(); // Lets the listener go.
      expect(press.actionId, 'details');
      expect(fake.queuedActions, isEmpty);
      // Other presses still go to the background handler.
      expect(fake.simulateAction(u.id, 'cancel'), isFalse);
      expect(fake.backgroundActions.single.actionId, 'cancel');
    });

    test('open-app presses of an update go when it is removed', () async {
      final u = await LiveUpdates.start(_buttons);
      fake
        ..simulateAction(u.id, 'details')
        // No background handler: this one waits for a listener too.
        ..simulateAction(u.id, 'cancel');
      await u.end(dismissAfter: Duration.zero);
      expect(fake.queuedActions.map((p) => p.actionId), ['cancel']);
      final v = await LiveUpdates.start(_buttons);
      fake.simulateAction(v.id, 'details');
      await LiveUpdates.endAll();
      expect(fake.queuedActions.map((p) => p.actionId), ['cancel']);
      final w = await LiveUpdates.start(_buttons);
      fake
        ..simulateAction(w.id, 'details')
        ..simulateState(w.id, LiveUpdateState.dismissed);
      expect(fake.queuedActions.map((p) => p.actionId), ['cancel']);
    });

    test('only the latest open-app presses of an update wait', () async {
      final u = await LiveUpdates.start(_buttons);
      final v = await LiveUpdates.start(_buttons);
      for (var i = 0; i < 7; i++) {
        fake.simulateAction(u.id, 'details');
      }
      fake.simulateAction(v.id, 'details');
      final waiting = fake.queuedActions;
      expect(waiting.where((p) => p.updateId == u.id), hasLength(5));
      // The oldest went; other updates keep theirs.
      expect(waiting.first.id, 'fake-press-3');
      expect(waiting.where((p) => p.updateId == v.id), hasLength(1));
    });

    test('a listener gets every waiting press before the limit', () async {
      final u = await LiveUpdates.start(_buttons);
      for (var i = 0; i < 5; i++) {
        fake.simulateAction(u.id, 'details');
      }
      final got = <LiveUpdateActionEvent>[];
      final sub = LiveUpdates.onAction.listen(got.add);
      // Pressed again before the waiting presses reach the new listener.
      expect(fake.simulateAction(u.id, 'details'), isTrue);
      await pumpEventQueue();
      expect(got.map((p) => p.id), [
        for (var i = 1; i <= 6; i++) 'fake-press-$i',
      ]);
      expect(fake.queuedActions, isEmpty);
      await sub.cancel();
    });
  });

  group('tokens (B4, E3, F5)', () {
    test('one stream has every token, with the update id and key', () async {
      final u = (await LiveUpdates.startOrUpdate(
        'order-1',
        _content,
        push: LiveUpdatePush.token,
      ))!;
      fake
        ..simulatePushToStartToken(const LiveUpdatePushToken('aa'))
        ..simulatePushToken(u.id, const LiveUpdatePushToken('bb'));
      // Listened to late: the current tokens come first.
      final tokens = await LiveUpdates.tokens.take(2).toList();
      expect(tokens, [
        const LiveUpdateToken(
          type: LiveUpdateTokenType.pushToStart,
          value: 'aa',
        ),
        LiveUpdateToken(
          type: LiveUpdateTokenType.activity,
          value: 'bb',
          updateId: u.id,
          key: 'order-1',
        ),
      ]);
    });

    test('a token equal to the current one is not repeated', () async {
      final tokens = <LiveUpdateToken>[];
      final sub = LiveUpdates.tokens.listen(tokens.add);
      fake
        ..simulatePushToStartToken(const LiveUpdatePushToken('aa'))
        ..simulatePushToStartToken(const LiveUpdatePushToken('aa'))
        ..simulatePushToStartToken(const LiveUpdatePushToken('bb'))
        ..simulatePushToStartToken(const LiveUpdatePushToken('aa'));
      await pumpEventQueue();
      expect(tokens.map((t) => t.value), ['aa', 'bb', 'aa']);
      await sub.cancel();
    });

    test('the token of an ended update is not replayed', () async {
      final u = await LiveUpdates.start(_content, push: LiveUpdatePush.token);
      fake.simulatePushToken(u.id, const LiveUpdatePushToken('bb'));
      await u.end();
      final tokens = <LiveUpdateToken>[];
      final sub = LiveUpdates.tokens.listen(tokens.add);
      await pumpEventQueue();
      expect(tokens, isEmpty);
      await sub.cancel();
    });

    test('a token reported while replaying comes after the replay', () async {
      final store = TokenStore((_) {});
      const a = LiveUpdateToken(
        type: LiveUpdateTokenType.pushToStart,
        value: 'a',
      );
      const b = LiveUpdateToken(
        type: LiveUpdateTokenType.pushToStart,
        value: 'b',
      );
      store.report(LiveUpdateTokenType.pushToStart, null, a);
      final tokens = <LiveUpdateToken>[];
      final sub = store.stream.listen(tokens.add);
      store.report(LiveUpdateTokenType.pushToStart, null, b);
      await pumpEventQueue();
      expect(tokens, [a, b]);
      await sub.cancel();
    });
  });

  test('a platform without the new members still works', () async {
    fake.uninstall();
    final previous = LiveUpdatesPlatform.instance;
    addTearDown(() => LiveUpdatesPlatform.instance = previous);
    LiveUpdatesPlatform.instance = NoopLiveUpdatesPlatform();
    expect(await LiveUpdates.launchTap(), isNull);
    expect(await LiveUpdates.tokens.isEmpty, isTrue);
    expect(await LiveUpdates.watchActive().first, isEmpty);
  });
}

class _EventsPlatform extends NoopLiveUpdatesPlatform {
  final events$ = StreamController<(String, String)>.broadcast();
  final stateOf = <String, String>{};

  @override
  Stream<(String, String)> get events => events$.stream;

  @override
  Future<List<String>> activeIdsIncludingEnded() async => [...stateOf.keys];

  @override
  Future<String?> stateForId(String id) async => stateOf[id];

  @override
  Future<String?> idForKey(String key) async =>
      stateOf.containsKey(key) ? key : null;

  @override
  Future<String?> keyForId(String id) async => id;
}

class _SlowStatePlatform extends NoopLiveUpdatesPlatform {
  final events$ = StreamController<(String, String)>.broadcast();
  final state = Completer<String?>();

  @override
  Stream<(String, String)> get events => events$.stream;

  @override
  Future<List<String>> activeIds() async => ['u1'];

  @override
  Future<String?> stateForId(String id) => state.future;
}
