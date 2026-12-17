import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/src/platform/buffered_broadcast.dart';

void main() {
  test(
    'keeps events until someone listens, including between listeners',
    () async {
      late void Function(int) add;
      var starts = 0;
      final b = BufferedBroadcast<int>((a) {
        starts++;
        add = a;
      });
      final stream = b.stream;
      add(1);
      add(2);
      expect(await stream.take(2).toList(), [1, 2]);
      add(3); // nobody listening now
      expect(await b.stream.first, 3);
      expect(starts, 1);
    },
  );

  test('events a listener left behind go to the next listener', () async {
    late void Function(int) add;
    final b = BufferedBroadcast<int>((a) => add = a);
    final stream = b.stream;
    add(1);
    add(2);
    // The first listener stops after one event.
    expect(await stream.first, 1);
    expect(await b.stream.first.timeout(const Duration(seconds: 1)), 2);
  });

  test(
    'events that come while an await-for loop is busy stay kept when it stops',
    () async {
      late void Function(int) add;
      final b = BufferedBroadcast<int>((a) => add = a);
      final stream = b.stream;
      final busy = Completer<void>();
      final got = <int>[];
      final loop = () async {
        await for (final event in stream) {
          got.add(event);
          await busy.future;
          break;
        }
      }();
      await pumpEventQueue();
      add(1);
      await pumpEventQueue();
      // The loop is paused on the first event when the second comes.
      add(2);
      busy.complete();
      await loop;
      expect(got, [1]);
      expect(await b.stream.first.timeout(const Duration(seconds: 1)), 2);
    },
  );

  test('asyncMap with first leaves the rest for the next listener', () async {
    late void Function(int) add;
    final b = BufferedBroadcast<int>((a) => add = a);
    final stream = b.stream;
    add(1);
    add(2);
    // asyncMap pauses while it maps the first event.
    expect(await stream.asyncMap((e) async => e).first, 1);
    expect(await b.stream.first.timeout(const Duration(seconds: 1)), 2);
  });

  test('a paused listener gets the events another listener takes', () async {
    late void Function(int) add;
    final b = BufferedBroadcast<int>((a) => add = a);
    final stream = b.stream;
    final paused = <int>[];
    final active = <int>[];
    final subPaused = stream.listen(paused.add);
    final subActive = stream.listen(active.add);
    await pumpEventQueue();
    subPaused.pause();
    add(1);
    expect(active, [1]);
    subPaused.resume();
    await pumpEventQueue();
    expect(paused, [1]);
    await subPaused.cancel();
    await subActive.cancel();
  });

  test('keeps at most maxKept events, dropping the oldest', () async {
    final b = BufferedBroadcast<int>(null, 2);
    b
      ..add(1)
      ..add(2)
      ..add(3);
    expect(await b.stream.take(2).toList(), [2, 3]);
  });
}
