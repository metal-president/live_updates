import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/live_updates_platform_interface.dart';
import 'package:live_updates/testing.dart';

/// A platform whose calls finish only when the test lets them, recording
/// when each one starts and finishes.
class _GatedPlatform extends NoopLiveUpdatesPlatform {
  final log = <String>[];
  final _gates = <String, Completer<void>>{};
  final failing = <String>{};

  /// Lets the call named [name] finish.
  void open(String name) => _gates.putIfAbsent(name, Completer.new).complete();

  Future<void> _run(String name) async {
    log.add('start $name');
    await _gates.putIfAbsent(name, Completer.new).future;
    log.add('done $name');
    if (failing.contains(name)) throw LiveUpdateException('$name failed');
  }

  @override
  Future<bool> isSupported() async => true;

  @override
  Future<String> start(
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async {
    // Only starts whose title says so wait for the test.
    if (content.title.startsWith('slow')) await _run('start ${content.title}');
    return 'id-${content.title}';
  }

  @override
  Future<String?> startOrUpdate(
    String key,
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) async {
    await _run('startOrUpdate ${content.title}');
    // As on iOS: the id is not the key.
    return 'id-$key';
  }

  @override
  Future<void> update(String id, LiveUpdateContent content) =>
      _run('update ${content.title}');

  @override
  Future<void> end(
    String id, {
    LiveUpdateContent? finalContent,
    Duration? dismissAfter,
  }) => _run('end $id');

  @override
  Future<String?> idForKey(String key) async => 'id-$key';

  @override
  Future<String?> keyForId(String id) async =>
      id.startsWith('id-k') ? id.substring(3) : null;

  @override
  Future<List<String>> activeIds() async => ['id-k1'];

  @override
  Future<List<String>> activeIdsIncludingEnded() async => ['id-k1'];

  @override
  Future<void> remove(String key) => _run('remove $key');

  @override
  Future<void> endAll({bool forgetDismissed = false}) => _run('endAll');

  @override
  Future<void> schedule(
    String key,
    LiveUpdateContent content, {
    required DateTime at,
    LiveUpdatePush push = LiveUpdatePush.none,
    AndroidScheduleOptions android = const AndroidScheduleOptions(),
  }) => _run('schedule ${content.title}');

  @override
  Future<void> reschedule(
    String key, {
    required DateTime at,
    LiveUpdateContent? content,
  }) => _run('reschedule ${content?.title}');

  @override
  Future<List<(String, DateTime)>> scheduled() async => [
    ('k1', DateTime(2030)),
  ];

  @override
  Future<void> cancelScheduled(String key) => _run('cancelScheduled $key');

  @override
  Future<void> cancelAllScheduled() => _run('cancelAllScheduled');
}

/// The fake for apps' tests, with calls that wait before they do something
/// (as while an image is prepared) and can fail.
class _SlowFake extends FakeLiveUpdates {
  /// The calls wait for this; none when `null`.
  Completer<void>? gate;
  bool failing = false;

  Future<T> _slow<T>(Future<T> Function() call) async {
    if (gate case final gate?) await gate.future;
    if (failing) throw const LiveUpdateException('failed');
    return call();
  }

  @override
  Future<String> start(
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) => _slow(() => super.start(content, push: push));

  @override
  Future<String?> startOrUpdate(
    String key,
    LiveUpdateContent content, {
    LiveUpdatePush push = LiveUpdatePush.none,
  }) => _slow(() => super.startOrUpdate(key, content, push: push));

  @override
  Future<void> update(String id, LiveUpdateContent content) =>
      _slow(() => super.update(id, content));

  @override
  Future<void> end(
    String id, {
    LiveUpdateContent? finalContent,
    Duration? dismissAfter,
  }) => _slow(
    () => super.end(id, finalContent: finalContent, dismissAfter: dismissAfter),
  );

  @override
  Future<void> endAll({bool forgetDismissed = false}) =>
      _slow(() => super.endAll(forgetDismissed: forgetDismissed));

  @override
  Future<void> schedule(
    String key,
    LiveUpdateContent content, {
    required DateTime at,
    LiveUpdatePush push = LiveUpdatePush.none,
    AndroidScheduleOptions android = const AndroidScheduleOptions(),
  }) => _slow(
    () => super.schedule(key, content, at: at, push: push, android: android),
  );
}

LiveUpdateContent _c(String title) => LiveUpdateContent(title: title);

void main() {
  late _GatedPlatform platform;
  setUp(() => LiveUpdatesPlatform.instance = platform = _GatedPlatform());

  test('calls to one update run in the order they were made', () async {
    final u = await LiveUpdates.start(_c('a'));
    final first = u.update(_c('1'));
    final second = u.update(_c('2'));
    final end = u.end();
    await pumpEventQueue();
    // The second update waits for the first, and the end for both.
    expect(platform.log, ['start update 1']);
    platform
      ..open('update 1')
      ..open('update 2')
      ..open('end id-a');
    await Future.wait([first, second, end]);
    expect(platform.log, [
      'start update 1',
      'done update 1',
      'start update 2',
      'done update 2',
      'start end id-a',
      'done end id-a',
    ]);
  });

  test('calls to other updates do not wait', () async {
    final a = await LiveUpdates.start(_c('a'));
    final b = await LiveUpdates.start(_c('b'));
    final first = a.update(_c('1'));
    final second = b.update(_c('2'));
    await pumpEventQueue();
    expect(platform.log, ['start update 1', 'start update 2']);
    platform
      ..open('update 2')
      ..open('update 1');
    await Future.wait([first, second]);
  });

  test('the key and the id of an update share the order', () async {
    // The same update found by its key, and listed by its id.
    final found = await LiveUpdates.find('k1');
    final [listed] = await LiveUpdates.active();
    final first = LiveUpdates.startOrUpdate('k1', _c('1'));
    final second = found!.update(_c('2'));
    final third = listed.end();
    final again = LiveUpdates.startOrUpdate('k1', _c('3'));
    await pumpEventQueue();
    expect(platform.log, ['start startOrUpdate 1']);
    platform
      ..open('startOrUpdate 1')
      ..open('update 2')
      ..open('end id-k1')
      ..open('startOrUpdate 3');
    await Future.wait([first, second, third, again]);
    expect(
      [
        for (final l in platform.log)
          if (l.startsWith('start ')) l,
      ],
      [
        'start startOrUpdate 1',
        'start update 2',
        'start end id-k1',
        'start startOrUpdate 3',
      ],
    );
  });

  test('a failed call does not stop the next one', () async {
    final u = await LiveUpdates.start(_c('a'));
    platform.failing.add('update 1');
    final first = u.update(_c('1'));
    final second = u.update(_c('2'));
    platform
      ..open('update 1')
      ..open('update 2');
    await expectLater(first, throwsA(isA<LiveUpdateException>()));
    await second;
    expect(platform.log.last, 'done update 2');
  });

  test(
    'the error of a call that nobody awaits still reaches the zone',
    () async {
      final errors = Completer<Object>();
      runZonedGuarded(() async {
        final u = await LiveUpdates.start(_c('a'));
        platform
          ..failing.add('update 1')
          ..open('update 1');
        unawaited(u.update(_c('1')));
      }, (error, _) => errors.complete(error));
      expect(await errors.future, isA<LiveUpdateException>());
    },
  );

  testWidgets('a call that does not finish holds the next ones 10 seconds '
      'at most', (tester) async {
    final u = await LiveUpdates.start(_c('a'));
    final stuck = u.update(_c('stuck'));
    final next = u.update(_c('2'));
    final all = LiveUpdates.endAll(includeScheduled: false);
    await tester.pump(const Duration(seconds: 9));
    expect(platform.log, ['start update stuck']);
    await tester.pump(const Duration(seconds: 2));
    expect(platform.log, ['start update stuck', 'start update 2']);
    platform.open('update 2');
    await tester.pump();
    expect(platform.log.last, 'start endAll');
    platform
      ..open('endAll')
      ..open('update stuck');
    await Future.wait([stuck, next, all]);
  });

  test('remove waits for the calls to that key', () async {
    final update = LiveUpdates.startOrUpdate('k1', _c('1'));
    final removed = LiveUpdates.remove('k1', includeScheduled: false);
    await pumpEventQueue();
    expect(platform.log, ['start startOrUpdate 1']);
    platform
      ..open('startOrUpdate 1')
      ..open('remove k1');
    await Future.wait([update, removed]);
    expect(platform.log.last, 'done remove k1');
  });

  test('endAll waits for every pending call, and later calls for it', () async {
    final a = await LiveUpdates.start(_c('a'));
    final first = a.update(_c('1'));
    final other = LiveUpdates.startOrUpdate('k2', _c('2'));
    final all = LiveUpdates.endAll(includeScheduled: false);
    final later = a.update(_c('3'));
    await pumpEventQueue();
    expect(platform.log, ['start update 1', 'start startOrUpdate 2']);
    platform
      ..open('update 1')
      ..open('startOrUpdate 2');
    await pumpEventQueue();
    expect(platform.log.last, 'start endAll');
    platform
      ..open('endAll')
      ..open('update 3');
    await Future.wait([first, other, all, later]);
    expect(platform.log.sublist(platform.log.length - 4), [
      'start endAll',
      'done endAll',
      'start update 3',
      'done update 3',
    ]);
  });
  test('endAll waits for a start that is not awaited, and starts after it '
      'wait for endAll', () async {
    final started = LiveUpdates.start(_c('slow a'));
    final all = LiveUpdates.endAll(includeScheduled: false);
    final later = LiveUpdates.start(_c('slow b'));
    await pumpEventQueue();
    expect(platform.log, ['start start slow a']);
    platform.open('start slow a');
    await pumpEventQueue();
    expect(platform.log.last, 'start endAll');
    platform.open('endAll');
    await pumpEventQueue();
    expect(platform.log.last, 'start start slow b');
    platform.open('start slow b');
    await Future.wait([started, all, later]);
    expect(platform.log, [
      'start start slow a',
      'done start slow a',
      'start endAll',
      'done endAll',
      'start start slow b',
      'done start slow b',
    ]);
  });

  test('schedule calls of a key run in the order they were made', () async {
    // A handle for the same key.
    final handle = (await LiveUpdates.findScheduled('k1'))!;
    final update = LiveUpdates.startOrUpdate('k1', _c('1'));
    final scheduled = LiveUpdates.schedule('k1', _c('2'), at: DateTime(2030));
    final moved = handle.reschedule(content: _c('3'));
    final cancelled = LiveUpdates.cancelScheduled('k1');
    await pumpEventQueue();
    expect(platform.log, ['start startOrUpdate 1']);
    platform
      ..open('startOrUpdate 1')
      ..open('schedule 2')
      ..open('reschedule 3')
      ..open('cancelScheduled k1');
    await Future.wait([update, scheduled, moved, cancelled]);
    expect(platform.log, [
      'start startOrUpdate 1',
      'done startOrUpdate 1',
      'start schedule 2',
      'done schedule 2',
      'start reschedule 3',
      'done reschedule 3',
      'start cancelScheduled k1',
      'done cancelScheduled k1',
    ]);
  });

  test('cancelAllScheduled waits for earlier schedules, and later ones for '
      'it', () async {
    final first = LiveUpdates.schedule('k1', _c('1'), at: DateTime(2030));
    final all = LiveUpdates.cancelAllScheduled();
    final later = LiveUpdates.schedule('k2', _c('2'), at: DateTime(2030));
    await pumpEventQueue();
    expect(platform.log, ['start schedule 1']);
    platform.open('schedule 1');
    await pumpEventQueue();
    expect(platform.log.last, 'start cancelAllScheduled');
    platform.open('cancelAllScheduled');
    await pumpEventQueue();
    expect(platform.log.last, 'start schedule 2');
    platform.open('schedule 2');
    await Future.wait([first, all, later]);
  });

  group('reads wait for the calls made before them', () {
    late _SlowFake fake;
    setUp(() => LiveUpdatesPlatform.instance = fake = _SlowFake());

    /// Whether [read] is still waiting while the calls before it are.
    Future<T> afterGate<T>(Future<T> read) async {
      var done = false;
      unawaited(read.whenComplete(() => done = true).then((_) {}));
      await pumpEventQueue();
      expect(done, isFalse);
      fake.gate!.complete();
      return read;
    }

    test('find, of an update being started', () async {
      fake.gate = Completer();
      final started = LiveUpdates.startOrUpdate('k1', _c('1'));
      final found = await afterGate(LiveUpdates.find('k1'));
      expect(found, isNotNull);
      expect(found, await started);
    });

    test('stateOf, state and isPromoted, of an update being ended', () async {
      final update = (await LiveUpdates.startOrUpdate('k1', _c('1')))!;
      fake.gate = Completer();
      unawaited(update.end());
      final state = update.state();
      final promoted = update.isPromoted();
      expect(await afterGate(LiveUpdates.stateOf('k1')), LiveUpdateState.ended);
      expect(await state, LiveUpdateState.ended);
      expect(await promoted, isFalse);
    });

    test('state, of an update without a key', () async {
      final update = await LiveUpdates.start(_c('1'));
      fake.gate = Completer();
      unawaited(update.end());
      expect(await afterGate(update.state()), LiveUpdateState.ended);
    });

    test('findScheduled and scheduled', () async {
      fake.gate = Completer();
      final at = DateTime(2100);
      unawaited(LiveUpdates.schedule('k1', _c('1'), at: at));
      unawaited(LiveUpdates.schedule('k2', _c('2'), at: at));
      final all = LiveUpdates.scheduled();
      expect((await afterGate(LiveUpdates.findScheduled('k1')))?.at, at);
      expect([for (final s in await all) s.key], ['k1', 'k2']);
    });

    test('active, for every update', () async {
      fake.gate = Completer();
      unawaited(LiveUpdates.startOrUpdate('k1', _c('1')));
      unawaited(LiveUpdates.startOrUpdate('k2', _c('2')));
      unawaited(LiveUpdates.start(_c('3')));
      final active = await afterGate(LiveUpdates.active());
      expect([for (final u in active) u.key], ['k1', 'k2', null]);
    });

    test('active, without what later calls started meanwhile', () async {
      final running = (await LiveUpdates.startOrUpdate('k0', _c('0')))!;
      final gate = fake.gate = Completer();
      final earlier = LiveUpdates.start(_c('1'));
      unawaited(LiveUpdates.startOrUpdate('k2', _c('2')));
      // Shown at once: its time has passed.
      unawaited(LiveUpdates.schedule('k3', _c('3'), at: DateTime(2020)));
      await pumpEventQueue();
      final active = LiveUpdates.active();
      fake.gate = null;
      // The read does not hold these, and an app that ends every update in
      // the list must not end them.
      await LiveUpdates.start(_c('4'));
      await LiveUpdates.startOrUpdate('k5', _c('5'));
      await running.update(_c('6'));
      gate.complete();
      expect(
        {for (final u in await active) (u.id, u.key)},
        {
          (running.id, 'k0'),
          ((await earlier).id, null),
          (fake.byKey('k2')!.id, 'k2'),
          (fake.byKey('k3')!.id, 'k3'),
        },
      );
      expect(await LiveUpdates.active(), hasLength(6));
    });

    test(
      'active, without what a push or a schedule started meanwhile',
      () async {
        await LiveUpdates.schedule('due', _c('0'), at: DateTime(2100));
        final gate = fake.gate = Completer();
        unawaited(LiveUpdates.startOrUpdate('k1', _c('1')));
        await pumpEventQueue();
        final active = LiveUpdates.active();
        fake
          ..simulateRemoteStart(_c('2'), key: 'remote')
          ..simulateScheduleDue('due');
        gate.complete();
        expect([for (final u in await active) u.key], ['k1']);
        expect(
          {for (final u in await LiveUpdates.active()) u.key},
          {'k1', 'remote', 'due'},
        );
      },
    );

    test('scheduled, without what later calls scheduled meanwhile', () async {
      final at = DateTime(2100);
      await LiveUpdates.schedule('k0', _c('0'), at: at);
      final gate = fake.gate = Completer();
      unawaited(LiveUpdates.schedule('k1', _c('1'), at: at));
      await pumpEventQueue();
      final scheduled = LiveUpdates.scheduled();
      fake.gate = null;
      await LiveUpdates.schedule('k2', _c('2'), at: at);
      // A key that was in use stays.
      await LiveUpdates.cancelScheduled('k0');
      await LiveUpdates.schedule('k0', _c('3'), at: at);
      gate.complete();
      expect([for (final s in await scheduled) s.key], ['k0', 'k1']);
    });

    for (final (name, end) in [
      ('end', (LiveUpdate u) => u.end(dismissAfter: Duration.zero)),
      ('endAll', (LiveUpdate u) => LiveUpdates.endAll()),
    ]) {
      test(
        'active, with the keys also when $name is called after it',
        () async {
          final first = (await LiveUpdates.startOrUpdate('k1', _c('1')))!;
          await LiveUpdates.startOrUpdate('k2', _c('2'));
          final gate = fake.gate = Completer();
          unawaited(first.update(_c('3')));
          await pumpEventQueue();
          final active = LiveUpdates.active();
          // Runs right after the update, as the read does.
          fake.gate = null;
          final ended = end(first);
          gate.complete();
          final list = await active;
          expect([for (final u in list) u.key], ['k1', 'k2']);
          await ended;
        },
      );
    }

    test('all of them, for endAll', () async {
      await LiveUpdates.startOrUpdate('k1', _c('1'));
      fake.gate = Completer();
      unawaited(LiveUpdates.endAll());
      final active = LiveUpdates.active();
      expect(await afterGate(LiveUpdates.find('k1')), isNull);
      expect(await active, isEmpty);
    });

    test('but not for calls to other updates', () async {
      await LiveUpdates.startOrUpdate('k1', _c('1'));
      fake.gate = Completer();
      unawaited(LiveUpdates.startOrUpdate('k2', _c('2')));
      expect(await LiveUpdates.find('k1'), isNotNull);
      fake.gate!.complete();
    });

    test('also when those fail', () async {
      await LiveUpdates.startOrUpdate('k1', _c('1'));
      fake
        ..gate = Completer()
        ..failing = true;
      final failed = expectLater(
        LiveUpdates.startOrUpdate('k1', _c('2')),
        throwsA(isA<LiveUpdateException>()),
      );
      expect(await afterGate(LiveUpdates.find('k1')), isNotNull);
      await failed;
    });

    test('watchActive lists the updates without waiting', () async {
      await LiveUpdates.startOrUpdate('k1', _c('1'));
      fake.gate = Completer();
      unawaited(LiveUpdates.startOrUpdate('k2', _c('2')));
      final lists = <int>[];
      final subscription = LiveUpdates.watchActive().listen(
        (list) => lists.add(list.length),
      );
      await pumpEventQueue();
      expect(lists, [1]);
      fake.gate!.complete();
      await pumpEventQueue();
      expect(lists, [1, 2]);
      await subscription.cancel();
    });
  });

  test('a call made after a read does not wait for it', () async {
    final reading = Completer<void>();
    LiveUpdatesPlatform.instance = platform = _SlowReads(reading.future);
    final read = LiveUpdates.find('k1');
    platform.open('startOrUpdate 1');
    await LiveUpdates.startOrUpdate('k1', _c('1'));
    reading.complete();
    expect(await read, isNotNull);
  });

  testWidgets('a call that does not finish holds a read 10 seconds at most', (
    tester,
  ) async {
    final stuck = LiveUpdates.startOrUpdate('k1', _c('1'));
    LiveUpdate? found;
    unawaited(LiveUpdates.find('k1').then((u) => found = u));
    await tester.pump(const Duration(seconds: 9));
    expect(found, isNull);
    await tester.pump(const Duration(seconds: 2));
    expect(found, isNotNull);
    platform.open('startOrUpdate 1');
    await stuck;
  });

  // The platform is the same one in tests that do not replace it, and what a
  // finished widget test left never completes.
  group('nothing is left to wait for in the next widget test', () {
    final shared = NoopLiveUpdatesPlatform();
    setUp(() => LiveUpdatesPlatform.instance = shared);
    for (final n in [1, 2]) {
      testWidgets('$n', (tester) async {
        var done = 0;
        unawaited(LiveUpdates.active().then((_) => done++));
        unawaited(LiveUpdates.endAll().then((_) => done++));
        unawaited(LiveUpdates.startOrUpdate('k', _c('1')).then((_) => done++));
        unawaited(LiveUpdates.find('k').then((_) => done++));
        await tester.pump();
        expect(done, 4);
      });
    }
  });
}

class _SlowReads extends _GatedPlatform {
  _SlowReads(this.ready);

  final Future<void> ready;

  @override
  Future<String?> idForKey(String key) async {
    await ready;
    return super.idForKey(key);
  }
}
