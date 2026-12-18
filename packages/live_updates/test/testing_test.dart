import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/live_updates_platform_interface.dart';
import 'package:live_updates/testing.dart';

const _content = LiveUpdateContent(title: 'Preparing');
const _next = LiveUpdateContent(title: 'On the way', progress: .5);
const _buttons = LiveUpdateContent(
  title: 'Timer',
  actions: [
    LiveUpdateAction(id: 'pause', title: 'Pause'),
    LiveUpdateAction(id: 'cancel', title: 'Cancel'),
  ],
);

const _routed = LiveUpdateContent(title: 'Order', route: '/orders/1');

void main() {
  late FakeLiveUpdates fake;
  setUp(() {
    fake = FakeLiveUpdates(clock: () => DateTime(2026, 12, 1, 12))..install();
    addTearDown(fake.uninstall);
  });

  test('install and uninstall swap the backend', () {
    final other = FakeLiveUpdates()..install();
    expect(LiveUpdatesPlatform.instance, same(other));
    expect(fake.uninstall, throwsStateError);
    other.uninstall();
    expect(LiveUpdatesPlatform.instance, same(fake));
    fake.uninstall();
    expect(LiveUpdatesPlatform.instance, isNot(same(fake)));
  });

  test('records start, update and end and keeps the state', () async {
    final u = await LiveUpdates.start(_content, push: LiveUpdatePush.token);
    await u.update(_next);
    expect(await u.state(), LiveUpdateState.active);
    expect(await LiveUpdates.active(), [u]);
    await u.end(dismissAfter: const Duration(minutes: 1));

    expect(fake.calls.map((c) => c.method), ['start', 'update', 'end']);
    expect(fake.calls.first.arguments['push'], LiveUpdatePush.token);
    final record = fake.byId(u.id)!;
    expect(record.contents, [_content, _next]);
    expect(record.content, _next);
    expect(record.ended, isTrue);
    expect(record.dismissAfter, const Duration(minutes: 1));
    expect(await u.state(), LiveUpdateState.ended);
    expect(await LiveUpdates.active(), isEmpty);
    await expectLater(u.update(_content), throwsA(isA<LiveUpdateException>()));
  });

  test('end with Duration.zero removes the update', () async {
    final u = await LiveUpdates.start(_content);
    await u.end(
      finalContent: const LiveUpdateContent(title: 'Delivered'),
      dismissAfter: Duration.zero,
    );
    expect(await u.state(), isNull);
    expect(fake.byId(u.id)!.finalContent?.title, 'Delivered');
  });

  test('startOrUpdate updates by key, replaces ended ones', () async {
    final a = (await LiveUpdates.startOrUpdate('order-1', _content))!;
    final b = (await LiveUpdates.startOrUpdate('order-1', _next))!;
    expect(b, a);
    expect(b.key, 'order-1');
    expect(await LiveUpdates.find('order-1'), a);
    expect(fake.byKey('order-1')!.content, _next);

    await a.end();
    expect(await LiveUpdates.stateOf('order-1'), LiveUpdateState.ended);
    expect(await LiveUpdates.find('order-1'), isNull);
    expect(await LiveUpdates.find('order-1', includeEnded: true), a);
    expect(await LiveUpdates.active(), isEmpty);
    expect(await LiveUpdates.active(includeEnded: true), [a]);
    final c = (await LiveUpdates.startOrUpdate('order-1', _content))!;
    expect(c, isNot(a));
    expect(await a.state(), isNull);
    expect(await LiveUpdates.stateOf('order-1'), LiveUpdateState.active);
  });

  test('a dismissed key stays hidden until the app ends it', () async {
    final a = (await LiveUpdates.startOrUpdate('order-1', _content))!;
    final states = a.states.firstWhere((s) => s == LiveUpdateState.dismissed);
    fake.simulateState(a.id, LiveUpdateState.dismissed);
    expect(await states, LiveUpdateState.dismissed);
    expect(await LiveUpdates.stateOf('order-1'), LiveUpdateState.dismissed);

    // Not shown: the app can tell from the result.
    expect(await LiveUpdates.startOrUpdate('order-1', _next), isNull);
    expect(fake.byId(a.id)!.content, _content);

    await a.end();
    final b = (await LiveUpdates.startOrUpdate('order-1', _next))!;
    expect(b, isNot(a));
  });

  test('includeEnded finds an ended update to remove it', () async {
    final a = (await LiveUpdates.startOrUpdate('order-1', _content))!;
    fake.simulateState(a.id, LiveUpdateState.ended);
    final ended = await LiveUpdates.find('order-1', includeEnded: true);
    expect(ended, a);
    await ended!.end(dismissAfter: Duration.zero);
    expect(await LiveUpdates.stateOf('order-1'), isNull);
    expect(await LiveUpdates.find('order-1', includeEnded: true), isNull);
    expect(await LiveUpdates.active(includeEnded: true), isEmpty);

    // A dismissed update is not shown, so it is never returned.
    final b = (await LiveUpdates.startOrUpdate('order-2', _content))!;
    fake.simulateState(b.id, LiveUpdateState.dismissed);
    expect(await LiveUpdates.find('order-2', includeEnded: true), isNull);
    expect(await LiveUpdates.active(includeEnded: true), isEmpty);
  });

  test('remove removes running and ended updates and the schedule', () async {
    final running = (await LiveUpdates.startOrUpdate('order-1', _content))!;
    final ended = (await LiveUpdates.startOrUpdate('order-2', _content))!;
    await ended.end();
    final other = (await LiveUpdates.startOrUpdate('other', _content))!;
    await LiveUpdates.schedule('order-1', _next, at: DateTime(2026, 12, 1, 13));

    final before = fake.calls.length;
    await LiveUpdates.remove('order-1');
    expect(fake.calls.skip(before).map((c) => c.method), [
      'cancelScheduled',
      'end',
    ]);
    expect(await running.state(), isNull);
    expect(fake.byId(running.id)!.dismissAfter, Duration.zero);
    expect(await LiveUpdates.findScheduled('order-1'), isNull);

    await LiveUpdates.remove('order-2');
    expect(await ended.state(), isNull);
    expect(await other.state(), LiveUpdateState.active);

    // includeScheduled: false keeps the schedule.
    await LiveUpdates.schedule('other', _next, at: DateTime(2026, 12, 1, 13));
    await LiveUpdates.remove('other', includeScheduled: false);
    expect(await other.state(), isNull);
    expect(await LiveUpdates.findScheduled('other'), isNotNull);
  });

  test('remove leaves a dismissal remembered', () async {
    final a = (await LiveUpdates.startOrUpdate('order-1', _content))!;
    fake.simulateState(a.id, LiveUpdateState.dismissed);
    await LiveUpdates.remove('order-1');
    expect(await LiveUpdates.stateOf('order-1'), LiveUpdateState.dismissed);
    expect(await LiveUpdates.startOrUpdate('order-1', _next), isNull);
  });

  test('updating a stale update makes it active again', () async {
    final u = await LiveUpdates.start(_content);
    fake.simulateState(u.id, LiveUpdateState.stale);
    expect(await u.state(), LiveUpdateState.stale);
    final states = u.states.firstWhere((s) => s == LiveUpdateState.active);
    await u.update(_next);
    expect(await states, LiveUpdateState.active);
  });

  test('onStarted reports local and remote starts', () async {
    final started = LiveUpdates.onStarted.take(2).toList();
    await LiveUpdates.start(_content);
    fake.simulateRemoteStart(_next, key: 'remote');
    final [local, remote] = await started;
    expect(local.key, isNull);
    expect(remote.key, 'remote');
    expect(fake.byKey('remote')!.remote, isTrue);
  });

  test('a tap before anyone listens reaches the first listener', () async {
    final u = (await LiveUpdates.startOrUpdate('order-1', _routed))!;
    final tap = fake.simulateTap(u.id);
    expect(
      tap,
      LiveUpdateTap(updateId: u.id, key: 'order-1', route: '/orders/1'),
    );
    expect(await LiveUpdates.onTap.first, tap);
  });

  test('the launch tap is the same for every reader', () async {
    expect(await LiveUpdates.launchTap(), isNull);
    final u = await LiveUpdates.start(_routed);
    final tap = fake.simulateLaunchTap(u.id);
    expect(await LiveUpdates.launchTap(), tap);
    expect(await LiveUpdates.launchTap(), tap);
    expect(tap.route, '/orders/1');
    expect(() => fake.simulateTap('nope'), throwsStateError);
  });

  test('button presses go to listeners, else to the queue', () async {
    final u = await LiveUpdates.start(_buttons);
    final v = await LiveUpdates.start(_buttons);
    expect(fake.simulateAction(u.id, 'cancel'), isFalse);
    expect(fake.simulateAction(v.id, 'pause'), isFalse);
    expect(fake.queuedActions.map((e) => (e.updateId, e.actionId)), [
      (u.id, 'cancel'),
      (v.id, 'pause'),
    ]);

    // A queued press reaches the listener that takes it first, in order.
    final own = u.actions.take(2).toList();
    expect(fake.simulateAction(u.id, 'pause'), isTrue);
    expect((await own).map((e) => e.actionId), ['cancel', 'pause']);
    expect(fake.queuedActions.single.updateId, v.id);

    final global = LiveUpdates.onAction.take(2).toList();
    expect(fake.simulateAction(v.id, 'cancel'), isTrue);
    expect((await global).map((e) => e.actionId), ['pause', 'cancel']);
    expect(fake.queuedActions, isEmpty);
  });

  test('presses go to the background handler when one is set', () async {
    await LiveUpdates.setBackgroundActionHandler(_onAction);
    final u = await LiveUpdates.start(_buttons);
    expect(fake.simulateAction(u.id, 'pause'), isFalse);
    expect(fake.backgroundActions.map((e) => (e.updateId, e.actionId)), [
      (u.id, 'pause'),
    ]);
    expect(fake.queuedActions, isEmpty);
  });

  test('a live update names itself by a short stand-in of its id', () async {
    final u = (await LiveUpdates.startOrUpdate('order-42', _content))!;
    expect('$u', matches(RegExp(r'^LiveUpdate\(#[0-9a-f]{8}\)$')));
    expect('$u', isNot(contains(u.id)));
  });

  test(
    'a press simulated right after first comes after the waiting ones',
    () async {
      final u = await LiveUpdates.start(_buttons);
      fake
        ..simulateAction(u.id, 'pause')
        ..simulateAction(u.id, 'cancel');
      // `first` resumes while the fake hands out the presses that waited.
      expect((await LiveUpdates.onAction.first).actionId, 'pause');
      fake.simulateAction(u.id, 'pause');
      await pumpEventQueue();
      expect((await LiveUpdates.onAction.first).actionId, 'cancel');
      expect((await LiveUpdates.onAction.first).actionId, 'pause');
    },
  );

  test('a press made by a listener is taken after the one it got', () async {
    final u = await LiveUpdates.start(_buttons);
    final got = <String>[];
    bool? taken;
    final sub = LiveUpdates.onAction.listen((e) {
      got.add(e.actionId);
      if (e.actionId == 'pause') taken = fake.simulateAction(u.id, 'cancel');
    });
    expect(fake.simulateAction(u.id, 'pause'), isTrue);
    await pumpEventQueue();
    expect(taken, isTrue);
    expect(got, ['pause', 'cancel']);
    await sub.cancel();
  });

  test('presses wait for a paused listener, not for the background '
      'handler', () async {
    await LiveUpdates.setBackgroundActionHandler(_onAction);
    final u = await LiveUpdates.start(_buttons);
    final got = <String>[];
    final sub = LiveUpdates.onAction.listen((e) => got.add(e.actionId));
    sub.pause();
    expect(fake.simulateAction(u.id, 'pause'), isFalse);
    expect(fake.backgroundActions, isEmpty);
    expect(fake.queuedActions.single.actionId, 'pause');
    sub.resume();
    await pumpEventQueue();
    expect(got, ['pause']);
    expect(fake.queuedActions, isEmpty);
    // Once the listener stops, the presses that waited for it go to the
    // background handler.
    sub.pause();
    fake.simulateAction(u.id, 'cancel');
    await sub.cancel();
    await pumpEventQueue();
    expect(fake.backgroundActions.map((e) => e.actionId), ['cancel']);
    expect(fake.queuedActions, isEmpty);
  });

  test('an await-for loop busy with a press gets the next one', () async {
    await LiveUpdates.setBackgroundActionHandler(_onAction);
    final u = await LiveUpdates.start(_buttons);
    final busy = Completer<void>();
    final got = <String>[];
    final loop = () async {
      await for (final e in LiveUpdates.onAction) {
        got.add(e.actionId);
        if (got.length == 2) break;
        await busy.future;
      }
    }();
    await pumpEventQueue();
    fake.simulateAction(u.id, 'pause');
    await pumpEventQueue();
    // The loop is busy with the first press.
    fake.simulateAction(u.id, 'cancel');
    expect(fake.backgroundActions, isEmpty);
    busy.complete();
    await loop;
    expect(got, ['pause', 'cancel']);
    expect(fake.backgroundActions, isEmpty);
  });

  test('only buttons of a running update can be pressed', () async {
    final u = await LiveUpdates.start(_buttons);
    expect(() => fake.simulateAction(u.id, 'nope'), throwsStateError);
    expect(() => fake.simulateAction('nope', 'pause'), throwsStateError);
    await u.end();
    expect(() => fake.simulateAction(u.id, 'pause'), throwsStateError);
  });

  test('a key passed as an id gets a hint', () async {
    await LiveUpdates.startOrUpdate('order-1', _buttons);
    expect(
      () => fake.simulateAction('order-1', 'pause'),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('fake.byKey("order-1")!.id'),
        ),
      ),
    );
    expect(
      () => fake.simulateState('nope', LiveUpdateState.dismissed),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          'No live update with id "nope" is shown.',
        ),
      ),
    );
  });

  test('push tokens are replayed to new listeners', () async {
    final u = await LiveUpdates.start(_content, push: LiveUpdatePush.token);
    fake.simulatePushToken(u.id, const LiveUpdatePushToken('ab'));
    expect(await u.pushTokens.first, const LiveUpdatePushToken('ab'));
    fake.simulatePushToStartToken(const LiveUpdatePushToken('cd'));
    expect(
      await LiveUpdates.pushToStartTokens.first,
      const LiveUpdatePushToken('cd'),
    );
  });

  test('content past its end time is stale', () async {
    final past = DateTime(2026, 12, 1, 11);
    final u = await LiveUpdates.start(
      LiveUpdateContent(title: 'Parking', endAt: past),
    );
    expect(await u.state(), LiveUpdateState.stale);
    final states = u.states.firstWhere((s) => s == LiveUpdateState.active);
    await u.update(
      LiveUpdateContent(
        title: 'Parking',
        endAt: past.add(const Duration(hours: 2)),
      ),
    );
    expect(await states, LiveUpdateState.active);
  });

  test('a state that does not change is not reported again', () async {
    final u = await LiveUpdates.start(_content);
    final states = <LiveUpdateState>[];
    final sub = u.states.listen(states.add);
    addTearDown(sub.cancel);
    fake
      ..simulateState(u.id, LiveUpdateState.stale)
      ..simulateState(u.id, LiveUpdateState.stale);
    await u.end();
    fake.simulateState(u.id, LiveUpdateState.ended);
    await pumpEventQueue();
    expect(states, [
      LiveUpdateState.active, // The state when it was listened to.
      LiveUpdateState.stale,
      LiveUpdateState.ended,
    ]);
  });

  test('endAll keeps a dismissed key unless asked to forget it', () async {
    final u = (await LiveUpdates.startOrUpdate('k', _content))!;
    fake.simulateState(u.id, LiveUpdateState.dismissed);
    final events = <String>[];
    final sub = LiveUpdatesPlatform.instance.events.listen(
      (e) => events.add(e.$2),
    );
    await LiveUpdates.endAll();
    expect(await LiveUpdates.stateOf('k'), LiveUpdateState.dismissed);
    expect(await LiveUpdates.startOrUpdate('k', _next), isNull);
    expect(fake.callsTo('endAll').single.arguments, {'forgetDismissed': false});

    await LiveUpdates.endAll(forgetDismissed: true);
    await pumpEventQueue();
    await sub.cancel();
    expect(events, isEmpty);
    expect(await u.state(), isNull);
    expect(await LiveUpdates.stateOf('k'), isNull);
    final again = (await LiveUpdates.startOrUpdate('k', _next))!;
    expect(again, isNot(u));
    expect(await again.state(), LiveUpdateState.active);
  });

  test('updating an ended or dismissed update fails with ended', () async {
    final u = (await LiveUpdates.startOrUpdate('k', _content))!;
    await u.end();
    await expectLater(
      u.update(_next),
      throwsA(
        isA<LiveUpdateException>().having(
          (e) => e.reason,
          'reason',
          LiveUpdateFailure.ended,
        ),
      ),
    );
    final d = await LiveUpdates.start(_content);
    fake.simulateState(d.id, LiveUpdateState.dismissed);
    await expectLater(
      d.update(_next),
      throwsA(
        isA<LiveUpdateException>().having(
          (e) => e.reason,
          'reason',
          LiveUpdateFailure.ended,
        ),
      ),
    );
  });

  test('push kinds are recorded and kept with the update', () async {
    final u = await LiveUpdates.start(
      _content,
      push: const LiveUpdatePush.channel('Q0g='),
    );
    expect(fake.byId(u.id)!.push, const LiveUpdatePush.channel('Q0g='));
    await LiveUpdates.schedule(
      'later',
      _content,
      at: DateTime(2026, 12, 2),
      push: LiveUpdatePush.token,
    );
    expect(fake.schedules.single.push, LiveUpdatePush.token);
    expect(
      fake.callsTo('schedule').single.arguments['push'],
      LiveUpdatePush.token,
    );
    // As with the plugin, a schedule cannot join a broadcast channel.
    await expectLater(
      LiveUpdates.schedule(
        'channel',
        _content,
        at: DateTime(2026, 12, 2),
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
    expect(fake.schedules.map((s) => s.key), ['later']);
  });

  test('a key is not reported once the update is gone', () async {
    final u = (await LiveUpdates.startOrUpdate('k', _content))!;
    await u.end(dismissAfter: Duration.zero);
    expect(await LiveUpdatesPlatform.instance.keyForId(u.id), isNull);
  });

  test('startOrUpdate makes a stale update active again', () async {
    final u = (await LiveUpdates.startOrUpdate('k', _content))!;
    fake.simulateState(u.id, LiveUpdateState.stale);
    final states = u.states.firstWhere((s) => s == LiveUpdateState.active);
    await LiveUpdates.startOrUpdate('k', _next);
    expect(await states, LiveUpdateState.active);
    expect(await LiveUpdates.stateOf('k'), LiveUpdateState.active);
  });

  test('ending a dismissed update removes it', () async {
    final u = (await LiveUpdates.startOrUpdate('k', _content))!;
    fake.simulateState(u.id, LiveUpdateState.dismissed);
    await expectLater(u.update(_next), throwsA(isA<LiveUpdateException>()));
    await u.end(finalContent: _next);
    expect(await u.state(), isNull);
    expect(await LiveUpdates.stateOf('k'), isNull);
    expect(fake.byId(u.id)!.content, _content);
    expect(fake.byId(u.id)!.finalContent, _next);
  });

  test('a remote start shows a key the user dismissed', () async {
    final u = (await LiveUpdates.startOrUpdate('k', _content))!;
    fake.simulateState(u.id, LiveUpdateState.dismissed);
    // The first start is not kept for the first listener: it is over.
    final started = LiveUpdates.onStarted.take(1).toList();
    final remote = fake.simulateRemoteStart(_next, key: 'k');
    expect(remote.id, isNot(u.id));
    expect((await started).map((u) => u.id), [remote.id]);
    expect(await LiveUpdates.stateOf('k'), LiveUpdateState.active);
  });

  test('push tokens need a token push', () async {
    final u = await LiveUpdates.start(_content);
    expect(
      () => fake.simulatePushToken(u.id, const LiveUpdatePushToken('ab')),
      throwsStateError,
    );
  });

  test('push tokens of an ended update are done at once', () async {
    final u = await LiveUpdates.start(_content, push: LiveUpdatePush.token);
    await u.end();
    expect(await u.pushTokens.toList(), isEmpty);
    expect(
      () => fake.simulatePushToken(u.id, const LiveUpdatePushToken('ab')),
      throwsStateError,
    );
  });

  test('ending closes the push token stream', () async {
    final u = await LiveUpdates.start(_content, push: LiveUpdatePush.token);
    final tokens = u.pushTokens.toList();
    fake.simulatePushToken(u.id, const LiveUpdatePushToken('ab'));
    await u.end();
    expect(await tokens, [const LiveUpdatePushToken('ab')]);
  });

  test('schedules are kept until due', () async {
    final at = DateTime(2026, 12, 1, 13);
    final s = await LiveUpdates.schedule('timer', _content, at: at);
    expect(await LiveUpdates.findScheduled('timer'), s);
    expect(fake.schedules.single.content, _content);

    await s.reschedule(content: _next);
    expect(fake.schedules.single.content, _next);
    expect(await LiveUpdates.find('timer'), isNull);

    final started = LiveUpdates.onStarted.first;
    fake.simulateScheduleDue('timer');
    expect((await started).key, 'timer');
    expect(fake.byKey('timer')!.content, _next);
    expect(await LiveUpdates.scheduled(), isEmpty);
    await expectLater(s.cancel(), completes);
    expect(() => fake.simulateScheduleDue('timer'), throwsStateError);
  });

  test('a schedule in the past is shown now', () async {
    await LiveUpdates.schedule('now', _content, at: DateTime(2026, 12, 1, 11));
    expect(fake.schedules, isEmpty);
    expect(await LiveUpdates.find('now'), isNotNull);
  });

  test('rescheduling a missing key and unsupported scheduling throw', () async {
    final s = await LiveUpdates.schedule(
      'k',
      _content,
      at: DateTime(2026, 12, 2),
    );
    await LiveUpdates.cancelScheduled('k');
    await expectLater(s.reschedule(), throwsA(isA<LiveUpdateException>()));

    fake.schedulingSupported = false;
    expect(await LiveUpdates.canSchedule(), isFalse);
    await expectLater(
      LiveUpdates.schedule('k', _content, at: DateTime(2026, 12, 2)),
      throwsA(
        isA<LiveUpdateException>().having(
          (e) => e.reason,
          'reason',
          LiveUpdateFailure.unsupported,
        ),
      ),
    );
  });

  test('endAll ends everything and cancels schedules', () async {
    final u = await LiveUpdates.start(_content);
    await LiveUpdates.schedule('k', _content, at: DateTime(2026, 12, 2));
    final states = u.states.firstWhere((s) => s == LiveUpdateState.ended);
    await LiveUpdates.endAll();
    expect(await states, LiveUpdateState.ended);
    expect(await u.state(), isNull);
    expect(fake.schedules, isEmpty);
    expect(fake.calls.map((c) => c.method).skip(2), [
      'cancelAllScheduled',
      'endAll',
    ]);
  });

  test('failure makes a call throw', () async {
    fake.failure = (call) => call.method == 'start'
        ? const LiveUpdateException('off', reason: LiveUpdateFailure.disabled)
        : null;
    await expectLater(
      LiveUpdates.start(_content),
      throwsA(
        isA<LiveUpdateException>().having(
          (e) => e.reason,
          'reason',
          LiveUpdateFailure.disabled,
        ),
      ),
    );
    expect(fake.callsTo('start'), hasLength(1));
    expect(fake.liveUpdates, isEmpty);
  });

  test('settings, permission and promotion follow the flags', () async {
    expect(await LiveUpdates.isSupported(), isTrue);
    expect(await LiveUpdates.requestPermission(), isTrue);
    fake.permissionGranted = false;
    expect(await LiveUpdates.requestPermission(), isFalse);

    final u = await LiveUpdates.start(_content);
    expect(await u.isPromoted(), isFalse);
    fake.promotedNotificationsAllowed = true;
    expect(await LiveUpdates.canPostPromotedNotifications(), isTrue);
    expect(await u.isPromoted(), isTrue);
    // Stale without ended content: nothing visible changes.
    fake.simulateState(u.id, LiveUpdateState.stale);
    expect(await u.isPromoted(), isTrue);
    // With ended content it has the ended look, which is not promoted.
    final ending = await LiveUpdates.start(
      LiveUpdateContent(
        title: 'Order',
        endAt: DateTime(2026, 12, 1, 11),
        endedContent: const LiveUpdateEndedContent(title: 'Delivered'),
      ),
    );
    expect(await ending.state(), LiveUpdateState.stale);
    expect(await ending.isPromoted(), isFalse);

    fake.canOpenSettings = false;
    expect(await LiveUpdates.openSettings(), isFalse);
    expect(fake.callsTo('openSettings'), hasLength(1));
  });

  test('handleRemotePayload is recorded and recognized', () async {
    expect(
      await LiveUpdates.handleRemotePayload({
        'live_updates_event': 'update',
        'live_updates_id': 'order-1',
        'live_updates_content': '{"title":"x"}',
      }),
      isTrue,
    );
    expect(
      await LiveUpdates.handleRemotePayload({
        'live_updates_event': 'end',
        'live_updates_id': 'order-1',
      }),
      isTrue,
    );
    expect(
      await LiveUpdates.handleRemotePayload({
        'live_updates_event': 'end',
        'live_updates_id': 42,
      }),
      isTrue,
    );
    expect(await LiveUpdates.handleRemotePayload({'other': 1}), isFalse);
    expect(fake.callsTo('handleRemotePayload'), hasLength(4));
  });

  test('handleRemotePayload throws for a live_updates message it cannot '
      'apply', () async {
    for (final data in <Map<String, Object?>>[
      // start and update need content.
      {'live_updates_event': 'start', 'live_updates_id': 'order-1'},
      {'live_updates_event': 'update', 'live_updates_id': 'order-1'},
      // An event that is not start, update or end.
      {
        'live_updates_event': 'pause',
        'live_updates_id': 'order-1',
        'live_updates_content': '{"title":"x"}',
      },
      {'live_updates_event': '', 'live_updates_id': 'order-1'},
      {'live_updates_event': null, 'live_updates_id': 'order-1'},
      // No id.
      {'live_updates_event': 'end'},
      {'live_updates_event': 'end', 'live_updates_id': ''},
    ]) {
      await expectLater(
        LiveUpdates.handleRemotePayload(data),
        throwsA(
          isA<LiveUpdateException>().having(
            (e) => e.message,
            'message',
            isNot(contains('order-1')),
          ),
        ),
        reason: '$data',
      );
    }
    // Without live_updates_event it is not a live_updates message.
    expect(
      await LiveUpdates.handleRemotePayload({'live_updates_id': 'order-1'}),
      isFalse,
    );
  });

  test('at most the latest 100 presses wait, none older than a day', () async {
    var now = DateTime(2026, 12, 1, 12);
    final timed = FakeLiveUpdates(clock: () => now)..install();
    addTearDown(timed.uninstall);
    final u = await LiveUpdates.start(_buttons);
    timed.simulateAction(u.id, 'pause');
    now = now.add(const Duration(days: 1, minutes: 1));
    for (var i = 0; i < 120; i++) {
      timed.simulateAction(u.id, 'cancel');
    }
    expect(timed.queuedActions, hasLength(100));
    // The pause press is older than a day, and the first 20 cancel presses
    // are beyond the limit.
    expect(timed.queuedActions.every((p) => p.actionId == 'cancel'), isTrue);
    expect(timed.queuedActions.first.id, 'fake-press-22');
    // Also without a new press, one older than a day is not delivered.
    now = now.add(const Duration(days: 1, minutes: 1));
    final got = <LiveUpdateActionEvent>[];
    LiveUpdates.onAction.listen(got.add);
    await pumpEventQueue();
    expect(got, isEmpty);
    expect(timed.queuedActions, isEmpty);
  });

  test(
    'handleRemotePayload throws for content that is not a JSON object',
    () async {
      for (final event in ['start', 'update', 'end']) {
        for (final content in ['oops', '[1]', '{"title":', 5, null]) {
          await expectLater(
            LiveUpdates.handleRemotePayload({
              'live_updates_event': event,
              'live_updates_id': 'order-1',
              'live_updates_content': content,
            }),
            throwsA(isA<LiveUpdateException>()),
            reason: '$event $content',
          );
        }
      }
      // Not a live_updates message: nothing is read.
      expect(
        await LiveUpdates.handleRemotePayload({
          'live_updates_id': 'order-1',
          'live_updates_content': 'oops',
        }),
        isFalse,
      );
      // A JSON object as a map, as Android reads it.
      expect(
        await LiveUpdates.handleRemotePayload({
          'live_updates_event': 'update',
          'live_updates_id': 'order-1',
          'live_updates_content': {'title': 'x'},
        }),
        isTrue,
      );
    },
  );

  test('diagnose returns the configured diagnostics', () async {
    final d = await LiveUpdates.diagnose(androidChannelId: 'orders');
    expect(d, same(fake.diagnostics));
    expect(fake.calls.single.arguments['androidChannelId'], 'orders');
  });

  test('background handler registration is recorded', () async {
    expect(fake.hasBackgroundActionHandler, isFalse);
    await LiveUpdates.setBackgroundActionHandler(_onAction);
    expect(fake.hasBackgroundActionHandler, isTrue);
    final args = fake.callsTo('setBackgroundActionHandler').single.arguments;
    expect(args['handler'], isA<int>());
  });

  test('a dismissed update stays dismissed', () async {
    final u = await LiveUpdates.start(_content);
    fake.simulateState(u.id, LiveUpdateState.dismissed);
    expect(
      () => fake.simulateState(u.id, LiveUpdateState.ended),
      throwsStateError,
    );
    expect(await u.state(), LiveUpdateState.dismissed);
  });

  test('remote starts get push tokens', () async {
    final remote = fake.simulateRemoteStart(_content, key: 'order');
    expect(remote.push, LiveUpdatePush.token);
    final tokens = <LiveUpdatePushToken>[];
    final u = (await LiveUpdates.find('order'))!;
    u.pushTokens.listen(tokens.add);
    fake.simulatePushToken(remote.id, const LiveUpdatePushToken('ab'));
    await pumpEventQueue();
    expect(tokens, [const LiveUpdatePushToken('ab')]);
    expect(
      fake.simulateRemoteStart(_next, push: LiveUpdatePush.none).push,
      LiveUpdatePush.none,
    );
  });

  test('recorded calls compare by value', () async {
    await LiveUpdates.start(_content);
    expect(fake.calls, [
      const FakeLiveUpdatesCall('start', {
        'content': _content,
        'push': LiveUpdatePush.none,
      }),
    ]);
    expect(
      const FakeLiveUpdatesCall('end', {
        'ids': ['a'],
      }),
      const FakeLiveUpdatesCall('end', {
        'ids': ['a'],
      }),
    );
  });

  test('states simulated for an update that is not shown throw', () async {
    expect(
      () => fake.simulateState('nope', LiveUpdateState.dismissed),
      throwsStateError,
    );
    final u = await LiveUpdates.start(_content);
    await u.end();
    expect(
      () => fake.simulateState(u.id, LiveUpdateState.stale),
      throwsStateError,
    );
    // Swiping away an ended update removes it, as on Android.
    final states = <LiveUpdateState>[];
    u.states.listen(states.add);
    fake.simulateState(u.id, LiveUpdateState.dismissed);
    await pumpEventQueue();
    expect(await u.state(), isNull);
    expect(states, isNot(contains(LiveUpdateState.dismissed)));
    expect(
      () => fake.simulateState(u.id, LiveUpdateState.dismissed),
      throwsStateError,
    );
  });

  test('a stale update with ended content has no buttons', () async {
    final u = await LiveUpdates.start(
      LiveUpdateContent(
        title: 'Timer',
        actions: _buttons.actions,
        endAt: DateTime(2026, 12, 1, 13),
        endedContent: const LiveUpdateEndedContent(title: 'Done'),
      ),
    );
    expect(fake.simulateAction(u.id, 'pause'), isFalse);
    fake.simulateState(u.id, LiveUpdateState.stale);
    expect(() => fake.simulateAction(u.id, 'pause'), throwsStateError);
  });
}

@pragma('vm:entry-point')
Future<void> _onAction(LiveUpdateActionEvent event) async {}
