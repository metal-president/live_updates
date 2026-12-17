import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/src/platform/wire.dart';

void main() {
  test('presses are read from JSON and malformed ones are dropped', () {
    expect(
      parsePress(
        '{"id":"p1","update":"order-1","action":"cancel","key":"o1",'
        '"at":1700000000000,"openApp":true}',
      ),
      LiveUpdateActionEvent(
        id: 'p1',
        updateId: 'order-1',
        actionId: 'cancel',
        key: 'o1',
        pressedAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
      ),
    );
    // Without a key: an update started without one.
    expect(
      parsePress('{"id":"p1","update":"u","action":"a","at":1}')?.key,
      isNull,
    );
    expect(parsePress('not json'), isNull);
    expect(parsePress('[]'), isNull);
    expect(parsePress('{"update":"u","action":"a","at":1}'), isNull);
    expect(parsePress('{"id":"p","update":"","action":"a","at":1}'), isNull);
    expect(parsePress('{"id":"p","update":"u","action":"a"}'), isNull);
  });

  test('failure reasons of both platforms', () {
    expect(failureFromCode(1), LiveUpdateFailure.disabled);
    expect(failureFromCode(4), LiveUpdateFailure.unsupported);
    expect(failureFromCode(5), LiveUpdateFailure.ended);
    expect(failureFromCode(99), LiveUpdateFailure.other);
    expect(failureFromName('disabled'), LiveUpdateFailure.disabled);
    expect(failureFromName('ended'), LiveUpdateFailure.ended);
    expect(failureFromName('new'), LiveUpdateFailure.other);
  });

  test('taps are read from JSON', () {
    expect(
      parseTap('{"update":"u1","key":"order-1","route":"/orders/1"}'),
      const LiveUpdateTap(updateId: 'u1', key: 'order-1', route: '/orders/1'),
    );
    expect(parseTap('{"update":"u1"}'), const LiveUpdateTap(updateId: 'u1'));
    expect(parseTap('{"route":"/x"}'), isNull);
    expect(parseTap('{"update":""}'), isNull);
    expect(parseTap('nope'), isNull);
  });

  test('tokens are read from JSON; no value means the token is gone', () {
    expect(parseToken('{"type":"pushToStart","value":"ab"}'), (
      LiveUpdateTokenType.pushToStart,
      null,
      const LiveUpdateToken(type: LiveUpdateTokenType.pushToStart, value: 'ab'),
    ));
    expect(
      parseToken('{"type":"activity","value":"cd","update":"u","key":"k"}'),
      (
        LiveUpdateTokenType.activity,
        'u',
        const LiveUpdateToken(
          type: LiveUpdateTokenType.activity,
          value: 'cd',
          updateId: 'u',
          key: 'k',
        ),
      ),
    );
    expect(parseToken('{"type":"activity","update":"u"}'), (
      LiveUpdateTokenType.activity,
      'u',
      null,
    ));
    // An update's token needs the update.
    expect(parseToken('{"type":"activity","value":"cd"}'), isNull);
    expect(parseToken('{"type":"other","value":"cd"}'), isNull);
    expect(parseToken('{"type":"pushToStart","value":7}'), isNull);
  });

  test('events keep ids that contain a colon', () {
    expect(parseEvent('ended:order:1'), ('order:1', 'ended'));
    expect(parseEvent('started:A-B'), ('A-B', 'started'));
    expect(parseEvent('broken'), isNull);
  });

  test('dismiss times', () {
    expect(dismissSeconds(null), -1);
    expect(dismissSeconds(Duration.zero), 0);
    expect(dismissSeconds(const Duration(milliseconds: 1500)), 1.5);
  });

  test('schedules', () {
    expect(
      parseSchedules('[{"key":"a","at":1700000000.5},{"key":"b","at":1}]'),
      [
        ('a', DateTime.fromMillisecondsSinceEpoch(1700000000500)),
        ('b', DateTime.fromMillisecondsSinceEpoch(1000)),
      ],
    );
    // Malformed entries are skipped; malformed JSON gives nothing.
    expect(
      parseSchedules('[{"key":1,"at":2},{"at":3},"x",{"key":"c","at":4}]'),
      [('c', DateTime.fromMillisecondsSinceEpoch(4000))],
    );
    expect(parseSchedules('{'), isEmpty);
    expect(parseSchedules('{"key":"a"}'), isEmpty);
  });
}
