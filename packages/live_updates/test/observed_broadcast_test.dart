import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/src/platform/observed_broadcast.dart';

/// Native side as the iOS and Android bridges implement it: a persistent
/// queue, a filter of the update ids Dart takes and one of those it holds,
/// and the background handler for presses Dart neither takes nor holds.
class FakeNative {
  final queue = <(String, String)>[];
  final background = <(String, String)>[];
  void Function((String, String))? handler;
  Set<String>? filter;
  Set<String>? held = const {};

  bool takes((String, String) p) =>
      handler != null && (filter == null || filter!.contains(p.$1));

  bool holds((String, String) p) =>
      handler != null && (held == null || held!.contains(p.$1));

  void drain() {
    final taken = queue.where(takes).toList();
    queue.removeWhere(takes);
    taken.forEach(handler!);
    runBackground();
  }

  /// Whether a background handler runs the presses Dart does not take.
  var backgroundRuns = true;

  void runBackground() {
    if (!backgroundRuns) return;
    bool forBackground((String, String) p) => !takes(p) && !holds(p);
    background.addAll(queue.where(forBackground));
    queue.removeWhere(forBackground);
  }

  void press(String update, String action) {
    queue.add((update, action));
    if (handler != null) {
      drain();
    } else {
      runBackground();
    }
  }

  late final broadcast = ObservedBroadcast<(String, String)>(
    keyOf: (e) => e.$1,
    attach: (add, keys, held) {
      handler = add;
      filter = keys;
      this.held = held;
      drain();
    },
    setFilter: (keys, held) {
      filter = keys;
      this.held = held;
      drain();
    },
    detach: () {
      handler = null;
      filter = null;
      held = const {};
      runBackground();
    },
    requeue: (events) {
      queue.addAll(events);
      if (handler != null) {
        drain();
      } else {
        runBackground();
      }
    },
  );
}

void main() {
  late FakeNative native;
  setUp(() => native = FakeNative());

  test('without listeners presses go to the background handler', () {
    native.press('a', 'x');
    expect(native.background, [('a', 'x')]);
  });

  test('onAction takes every press while listened to, then stops', () async {
    final got = <(String, String)>[];
    final sub = native.broadcast.stream().listen(got.add);
    native
      ..press('a', 'x')
      ..press('b', 'y');
    expect(got, [('a', 'x'), ('b', 'y')]);
    await sub.cancel();
    native.press('a', 'z');
    expect(native.background, [('a', 'z')]);
  });

  test(
    'a per-update listener leaves other presses to the background',
    () async {
      final a = <(String, String)>[];
      final sub = native.broadcast.stream('a').listen(a.add);
      native
        ..press('a', 'x')
        ..press('b', 'y');
      expect(a, [('a', 'x')]);
      // Not parked in Dart: B's press reached the background handler.
      expect(native.background, [('b', 'y')]);
      await sub.cancel();
    },
  );

  test('queued presses go to the listener that wants them', () async {
    native.handler = null;
    native.queue.addAll([('a', 'x'), ('b', 'y')]);
    final b = <(String, String)>[];
    final sub = native.broadcast.stream('b').listen(b.add);
    // After the listen call: inside it the press would wait in the
    // subscription's buffer.
    await pumpEventQueue();
    expect(b, [('b', 'y')]);
    expect(native.background, [('a', 'x')]);
    await sub.cancel();
  });

  test('widening the filter hands over newly wanted presses', () async {
    final a = <(String, String)>[];
    final all = <(String, String)>[];
    final subA = native.broadcast.stream('a').listen(a.add);
    final subAll = native.broadcast.stream().listen(all.add);
    native.press('b', 'y');
    expect(all, [('b', 'y')]);
    expect(a, isEmpty);
    await subAll.cancel();
    native.press('b', 'z');
    expect(native.background, [('b', 'z')]);
    await subA.cancel();
  });

  test(
    'presses that come while an await-for loop is busy are not lost',
    () async {
      final got = <(String, String)>[];
      final busy = Completer<void>();
      final loop = () async {
        await for (final press in native.broadcast.stream()) {
          got.add(press);
          await busy.future;
          break;
        }
      }();
      await pumpEventQueue();
      native.press('a', 'x');
      await pumpEventQueue();
      // The loop is busy with the first press when the second comes: it is not
      // parked in the paused subscription, which the loop then leaves, but
      // waits natively for it.
      native.press('b', 'y');
      expect(native.queue, [('b', 'y')]);
      expect(native.background, isEmpty);
      busy.complete();
      await loop;
      expect(got, [('a', 'x')]);
      expect(native.background, [('b', 'y')]);
    },
  );

  test(
    'a paused listener gets the presses that waited once it resumes',
    () async {
      // No background handler: presses wait in the native queue.
      native.backgroundRuns = false;
      final got = <(String, String)>[];
      final sub = native.broadcast.stream().listen(got.add);
      sub.pause();
      native.press('a', 'x');
      expect(got, isEmpty);
      expect(native.queue, [('a', 'x')]);
      sub.resume();
      await pumpEventQueue();
      expect(got, [('a', 'x')]);
      await sub.cancel();
    },
  );

  test(
    'a listener that stops after one press leaves the rest queued',
    () async {
      native.handler = null;
      native.backgroundRuns = false;
      native.queue.addAll([('a', 'x'), ('a', 'y')]);
      expect(await native.broadcast.stream().first, ('a', 'x'));
      // `first` resumes inside the delivery; the rest goes back after it.
      await pumpEventQueue();
      expect(native.queue, [('a', 'y')]);
    },
  );

  test('a paused listener gets the presses another listener takes', () async {
    final paused = <(String, String)>[];
    final active = <(String, String)>[];
    final subPaused = native.broadcast.stream().listen(paused.add);
    final subActive = native.broadcast.stream('a').listen(active.add);
    subPaused.pause();
    native
      ..press('a', 'x')
      ..press('b', 'y');
    expect(active, [('a', 'x')]);
    // B's press has no listener that takes it now: it waits for the paused
    // one, not for the background handler.
    expect(native.background, isEmpty);
    expect(native.queue, [('b', 'y')]);
    subPaused.resume();
    await pumpEventQueue();
    expect(paused, [('a', 'x'), ('b', 'y')]);
    await subPaused.cancel();
    await subActive.cancel();
  });

  test('a paused listener holds its presses from the background', () async {
    final got = <(String, String)>[];
    final sub = native.broadcast.stream().listen(got.add);
    sub.pause();
    native.press('a', 'x');
    expect(native.background, isEmpty);
    expect(native.queue, [('a', 'x')]);
    sub.resume();
    await pumpEventQueue();
    expect(got, [('a', 'x')]);
    await sub.cancel();
  });

  test('a paused per-update listener holds only its presses', () async {
    final got = <(String, String)>[];
    final sub = native.broadcast.stream('a').listen(got.add);
    sub.pause();
    native
      ..press('a', 'x')
      ..press('b', 'y');
    expect(native.background, [('b', 'y')]);
    expect(native.queue, [('a', 'x')]);
    sub.resume();
    await pumpEventQueue();
    expect(got, [('a', 'x')]);
    await sub.cancel();
  });

  test(
    'held presses go to the background once the paused listener stops',
    () async {
      final sub = native.broadcast.stream().listen((_) {});
      sub.pause();
      native.press('a', 'x');
      expect(native.background, isEmpty);
      await sub.cancel();
      expect(native.background, [('a', 'x')]);
      expect(native.queue, isEmpty);
    },
  );

  test('a press that arrives after its listener left is handed back', () async {
    final sub = native.broadcast.stream('a').listen((_) {});
    final add = native.handler!;
    await sub.cancel();
    add(('a', 'late'));
    expect(native.background, [('a', 'late')]);
  });
}
