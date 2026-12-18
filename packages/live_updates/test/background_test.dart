import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/src/background.dart';
import 'package:live_updates/src/platform/live_updates_platform.dart';

/// A native queue for the background handler: [arrivals] come one batch at
/// each take, as presses made while the handler ran.
class QueuePlatform extends NoopLiveUpdatesPlatform {
  QueuePlatform(this.arrivals, {this.handle = 1});

  final List<List<LiveUpdateActionEvent>> arrivals;
  final queue = <LiveUpdateActionEvent>[];
  final handled = <String>[];
  final int? handle;
  var takes = 0;
  var done = 0;

  @override
  Future<int?> backgroundActionHandler() async => handle;

  @override
  Future<LiveUpdateActionEvent?> takeQueuedAction() async {
    takes++;
    if (arrivals.isNotEmpty) queue.addAll(arrivals.removeAt(0));
    return queue.isEmpty ? null : queue.removeAt(0);
  }

  @override
  Future<void> queuedActionHandled(String id) async => handled.add(id);

  @override
  Future<List<LiveUpdateActionEvent>> takeQueuedActions() async {
    final all = [...queue, for (final batch in arrivals) ...batch];
    queue.clear();
    arrivals.clear();
    return all;
  }

  @override
  Future<void> backgroundActionsDone() async => done++;
}

LiveUpdateActionEvent _press(String updateId, String actionId) =>
    LiveUpdateActionEvent(
      id: '$updateId-$actionId',
      updateId: updateId,
      actionId: actionId,
      pressedAt: DateTime(2026),
    );

final _handled = <String>[];

Future<void> _handler(LiveUpdateActionEvent e) async {
  if (e.actionId == 'boom') throw StateError('handler failed');
  _handled.add('${e.updateId}:${e.actionId}');
}

void main() {
  setUp(_handled.clear);

  test('takes one press at a time until none is left, then reports '
      'done', () async {
    final p = QueuePlatform([
      [_press('a', 'x')],
      [_press('b', 'y'), _press('c', 'z')], // arrived while the first ran
    ]);
    await runBackgroundActions(p, (_) => _handler);
    expect(_handled, ['a:x', 'b:y', 'c:z']);
    expect(p.handled, ['a-x', 'b-y', 'c-z']);
    expect(p.takes, 4);
    expect(p.done, 1);
  });

  test('a press is reported handled once its handler finished', () async {
    final gate = Completer<void>();
    final p = QueuePlatform([
      [_press('a', 'x'), _press('b', 'y')],
    ]);
    final run = runBackgroundActions(
      p,
      (_) => (LiveUpdateActionEvent e) async {
        if (e.actionId == 'y') await gate.future;
      },
    );
    await pumpEventQueue();
    // The run may stop while the second handler runs: that press is not
    // handled, so the platform queues it again.
    expect(p.handled, ['a-x']);
    gate.complete();
    await run;
    expect(p.handled, ['a-x', 'b-y']);
  });

  test('listening to presses inside the handler is reported once in debug '
      'builds', () async {
    final printed = <String?>[];
    final saved = debugPrint;
    debugPrint = (message, {wrapWidth}) => printed.add(message);
    addTearDown(() => debugPrint = saved);
    final p = QueuePlatform([
      [_press('a', 'x'), _press('b', 'y')],
    ]);
    LiveUpdatesPlatform.instance = p;
    final update = await LiveUpdates.start(const LiveUpdateContent(title: 'T'));
    await runBackgroundActions(
      p,
      (_) => (LiveUpdateActionEvent e) async {
        // Such as code the handler shares with the app.
        await LiveUpdates.onAction.listen((_) {}).cancel();
        await update.actions.listen((_) {}).cancel();
      },
    );
    expect(printed, [contains('inside the background action handler')]);
    // Outside a run, nothing is printed.
    printed.clear();
    await LiveUpdates.onAction.listen((_) {}).cancel();
    expect(printed, isEmpty);
  });

  test('a failing press does not stop the others', () async {
    final p = QueuePlatform([
      [_press('a', 'boom'), _press('b', 'y')],
    ]);
    await runBackgroundActions(p, (_) => _handler);
    expect(_handled, ['b:y']);
    // The handler finished it (with an error): it does not come again.
    expect(p.handled, ['a-boom', 'b-y']);
    expect(p.done, 1);
  });

  test('without a handler the presses are dropped, so no rerun', () async {
    final p = QueuePlatform([
      [_press('a', 'x')],
    ]);
    await runBackgroundActions(p, (_) => null);
    expect(p.arrivals, isEmpty); // taken out of the native queue
    expect(p.handled, isEmpty);
    expect(p.done, 1);
  });

  test('a handle of something else is not called', () async {
    final p = QueuePlatform([
      [_press('a', 'x')],
    ]);
    await runBackgroundActions(
      p,
      (_) =>
          (int x) => x,
    );
    expect(p.arrivals, isEmpty);
    expect(p.done, 1);
  });

  test(
    'a platform that only takes presses all at once still runs each',
    () async {
      final p = _BatchPlatform([_press('a', 'x'), _press('b', 'y')]);
      await runBackgroundActions(p, (_) => _handler);
      expect(_handled, ['a:x', 'b:y']);
      expect(p.done, 1);
    },
  );

  test('done is reported even when the platform fails', () async {
    final p = _FailingPlatform();
    await runBackgroundActions(p, (_) => _handler);
    expect(p.done, 1);
  });
}

class _FailingPlatform extends QueuePlatform {
  _FailingPlatform() : super([]);

  @override
  Future<int?> backgroundActionHandler() async => throw StateError('gone');
}

/// A platform written before presses were taken one at a time.
class _BatchPlatform extends NoopLiveUpdatesPlatform {
  _BatchPlatform(this.queue);

  final List<LiveUpdateActionEvent> queue;
  var done = 0;

  @override
  Future<int?> backgroundActionHandler() async => 1;

  @override
  Future<List<LiveUpdateActionEvent>> takeQueuedActions() async {
    final all = List.of(queue);
    queue.clear();
    return all;
  }

  @override
  Future<void> backgroundActionsDone() async => done++;
}
