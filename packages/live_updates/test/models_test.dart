import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';

void main() {
  test('push tokens compare by value', () {
    expect(const LiveUpdatePushToken('ab'), const LiveUpdatePushToken('ab'));
  });

  test('content has value equality and copyWith', () {
    const a = LiveUpdateContent(
      title: 'T',
      progress: .2,
      extra: {'k': 'v'},
      ios: IosLiveUpdateOptions(relevanceScore: 1),
    );
    expect(
      a,
      const LiveUpdateContent(
        title: 'T',
        progress: .2,
        extra: {'k': 'v'},
        ios: IosLiveUpdateOptions(relevanceScore: 1),
      ),
    );
    final b = a.copyWith(progress: .8);
    expect(b.progress, .8);
    expect(b.title, 'T');
    expect(b.ios, a.ios);
    expect(b, isNot(a));
  });

  test('the image shape takes part in equality and copyWith', () {
    const a = LiveUpdateContent(title: 'T');
    final b = a.copyWith(imageShape: LiveUpdateImageShape.circle);
    expect(b.imageShape, LiveUpdateImageShape.circle);
    expect(b, isNot(a));
    expect(b.hashCode, isNot(a.hashCode));
    expect(b.copyWith(title: 'U').imageShape, LiveUpdateImageShape.circle);
    expect(
      b,
      const LiveUpdateContent(
        title: 'T',
        imageShape: LiveUpdateImageShape.circle,
      ),
    );
  });

  test('caption and layout options take part in equality', () {
    const a = LiveUpdateContent(
      title: 'T',
      caption: 'C',
      ios: IosLiveUpdateOptions(
        secondaryRow: IosLiveUpdateRow.journey,
        expandedLeading: IosIslandContent.icon,
        expandedTrailing: IosIslandContent.timer,
        lockScreenTrailing: IosIslandContent.extra('gate'),
        showThumbnail: false,
        bodyMaxLines: 1,
      ),
    );
    const same = LiveUpdateContent(
      title: 'T',
      caption: 'C',
      ios: IosLiveUpdateOptions(
        secondaryRow: IosLiveUpdateRow.journey,
        expandedLeading: IosIslandContent.icon,
        expandedTrailing: IosIslandContent.timer,
        lockScreenTrailing: IosIslandContent.extra('gate'),
        showThumbnail: false,
        bodyMaxLines: 1,
      ),
    );
    expect(a, same);
    expect(a.hashCode, same.hashCode);
    expect(a.copyWith(caption: 'D').caption, 'D');
    expect(a.copyWith(body: 'B').caption, 'C');
    expect(a, isNot(a.copyWith(caption: 'D')));
    for (final ios in const [
      IosLiveUpdateOptions(),
      IosLiveUpdateOptions(secondaryRow: IosLiveUpdateRow.metrics),
      IosLiveUpdateOptions(expandedLeading: IosIslandContent.icon),
      IosLiveUpdateOptions(expandedTrailing: IosIslandContent.progress),
      IosLiveUpdateOptions(lockScreenTrailing: IosIslandContent.timer),
      IosLiveUpdateOptions(showThumbnail: false),
      IosLiveUpdateOptions(bodyMaxLines: 2),
    ]) {
      expect(ios, isNot(a.ios), reason: '$ios');
    }
    expect(const IosLiveUpdateOptions().showThumbnail, isTrue);
    expect(IosLiveUpdateRow.metrics, isNot(IosLiveUpdateRow.stepper));
    expect(IosLiveUpdateRow.metrics.toString(), 'IosLiveUpdateRow(metrics)');
    expect(IosIslandContent.caption.value, 'caption');
  });

  test('button colors take part in equality', () {
    const a = IosLiveUpdateOptions(
      buttonBackgroundColor: Color(0xFFD32F2F),
      buttonForegroundColor: Color(0xFFFFFFFF),
    );
    const same = IosLiveUpdateOptions(
      buttonBackgroundColor: Color(0xFFD32F2F),
      buttonForegroundColor: Color(0xFFFFFFFF),
    );
    expect(a, same);
    expect(a.hashCode, same.hashCode);
    for (final other in const [
      IosLiveUpdateOptions(),
      IosLiveUpdateOptions(buttonBackgroundColor: Color(0xFFD32F2F)),
      IosLiveUpdateOptions(buttonForegroundColor: Color(0xFFFFFFFF)),
      IosLiveUpdateOptions(
        buttonBackgroundColor: Color(0xFFFFFFFF),
        buttonForegroundColor: Color(0xFFD32F2F),
      ),
    ]) {
      expect(other, isNot(a), reason: '$other');
    }
  });

  test('the button border takes part in equality', () {
    const a = IosLiveUpdateOptions(
      buttonBorderColor: Color(0xFFD32F2F),
      buttonBorderWidth: 2,
    );
    const same = IosLiveUpdateOptions(
      buttonBorderColor: Color(0xFFD32F2F),
      buttonBorderWidth: 2,
    );
    expect(a, same);
    expect(a.hashCode, same.hashCode);
    for (final other in const [
      IosLiveUpdateOptions(),
      IosLiveUpdateOptions(buttonBorderColor: Color(0xFFD32F2F)),
      IosLiveUpdateOptions(buttonBorderWidth: 2),
      IosLiveUpdateOptions(
        buttonBorderColor: Color(0xFFFFFFFF),
        buttonBorderWidth: 2,
      ),
    ]) {
      expect(other, isNot(a), reason: '$other');
    }
    // A width that is not a finite number draws the default width, and
    // equals itself.
    const nan = IosLiveUpdateOptions(buttonBorderWidth: double.nan);
    expect(nan, const IosLiveUpdateOptions(buttonBorderWidth: double.nan));
    expect(nan, const IosLiveUpdateOptions());
    expect(nan.hashCode, const IosLiveUpdateOptions().hashCode);
  });

  test('shared extra values and pictures take part in equality', () {
    const a = LiveUpdateContent(
      title: 'T',
      extra: {'k': 'v'},
      extraImages: {'map': LiveUpdateImage.asset('assets/map.png')},
    );
    expect(
      a,
      const LiveUpdateContent(
        title: 'T',
        extra: {'k': 'v'},
        extraImages: {'map': LiveUpdateImage.asset('assets/map.png')},
      ),
    );
    expect(
      a.hashCode,
      const LiveUpdateContent(
        title: 'T',
        extra: {'k': 'v'},
        extraImages: {'map': LiveUpdateImage.asset('assets/map.png')},
      ).hashCode,
    );
    expect(a, isNot(const LiveUpdateContent(title: 'T', extra: {'k': 'v'})));
    expect(a.copyWith(title: 'U').extra, {'k': 'v'});
    expect(a.copyWith(title: 'U').extraImages, a.extraImages);
    expect(a.copyWith(extra: {'k': 'w'}).extra, {'k': 'w'});
  });

  test('custom layouts have value equality', () {
    const a = AndroidCustomLayout('live_update_a', expanded: 'live_update_b');
    expect(
      a,
      const AndroidCustomLayout('live_update_a', expanded: 'live_update_b'),
    );
    expect(
      a.hashCode,
      const AndroidCustomLayout(
        'live_update_a',
        expanded: 'live_update_b',
      ).hashCode,
    );
    expect(a, isNot(const AndroidCustomLayout('live_update_a')));
    expect(
      a.toString(),
      'AndroidCustomLayout(live_update_a, expanded: live_update_b)',
    );
    expect(
      const AndroidLiveUpdateOptions(customLayout: a),
      const AndroidLiveUpdateOptions(customLayout: a),
    );
    expect(
      const AndroidLiveUpdateOptions(customLayout: a),
      isNot(const AndroidLiveUpdateOptions()),
    );
    expect(() => AndroidCustomLayout(''), throwsAssertionError);
  });

  test('extra images take part in equality', () {
    const a = LiveUpdateContent(
      title: 'T',
      extraImages: {'map': LiveUpdateImage.asset('assets/map.png')},
    );
    expect(
      a,
      const LiveUpdateContent(
        title: 'T',
        extraImages: {'map': LiveUpdateImage.asset('assets/map.png')},
      ),
    );
    expect(a, isNot(const LiveUpdateContent(title: 'T')));
  });

  test('the shared color takes part in equality and copyWith', () {
    const a = LiveUpdateContent(title: 'T', color: Color(0xFF3D5AFE));
    expect(a, const LiveUpdateContent(title: 'T', color: Color(0xFF3D5AFE)));
    expect(
      a.hashCode,
      const LiveUpdateContent(title: 'T', color: Color(0xFF3D5AFE)).hashCode,
    );
    expect(a, isNot(const LiveUpdateContent(title: 'T')));
    expect(a.copyWith(body: 'b').color, const Color(0xFF3D5AFE));
    expect(
      a.copyWith(color: const Color(0xFF000000)).color,
      const Color(0xFF000000),
    );
  });

  test('copyWithout removes the fields given and keeps the others', () {
    final end = DateTime.utc(2030);
    final content = LiveUpdateContent(
      title: 'Order',
      body: 'On the way',
      caption: '#1234',
      progress: .5,
      icon: const LiveUpdateIcon.symbol('box'),
      color: const Color(0xFF3D5AFE),
      route: '/orders/1234',
      image: const LiveUpdateImage.asset('a.png'),
      imageShape: LiveUpdateImageShape.circle,
      actions: const [LiveUpdateAction(id: 'a', title: 'A')],
      timer: LiveUpdateTimer.countdown(end),
      metrics: const [LiveUpdateMetric.integer('Stops', 2)],
      criticalMetric: 0,
      steps: const LiveUpdateSteps(['A', 'B'], current: 1),
      journey: const LiveUpdateJourney(from: 'A', to: 'B'),
      extra: const {'k': 'v'},
      extraImages: const {'map': LiveUpdateImage.asset('m.png')},
      publicContent: const LiveUpdatePublicContent(title: 'P'),
      endAt: end,
      endedContent: const LiveUpdateEndedContent(title: 'Done'),
      alert: const LiveUpdateAlert(),
      ios: const IosLiveUpdateOptions(relevanceScore: 1),
      android: const AndroidLiveUpdateOptions(channelId: 'c'),
    );
    // Nothing removed: the same content, less the alert of one post.
    expect(content.copyWithout(), content.copyWith());
    expect(content.copyWithout().alert, isNull);
    final arrived = content.copyWithout(timer: true, progress: true);
    expect(arrived.timer, isNull);
    expect(arrived.progress, isNull);
    expect(arrived.body, 'On the way');
    expect(arrived.endAt, end);
    expect(arrived.imageShape, LiveUpdateImageShape.circle);
    final bare = content.copyWithout(
      body: true,
      caption: true,
      progress: true,
      icon: true,
      color: true,
      route: true,
      image: true,
      actions: true,
      timer: true,
      metrics: true,
      criticalMetric: true,
      steps: true,
      journey: true,
      extra: true,
      extraImages: true,
      publicContent: true,
      endAt: true,
      endedContent: true,
      ios: true,
      android: true,
    );
    // Only the title and the image shape (which has no "none") are left.
    expect(
      bare,
      const LiveUpdateContent(
        title: 'Order',
        imageShape: LiveUpdateImageShape.circle,
      ),
    );
  });

  test('timers: countdowns with a start and paused timers', () {
    final start = DateTime.utc(2030);
    final end = start.add(const Duration(hours: 1));
    final countdown = LiveUpdateTimer.countdown(end, start: start);
    expect(countdown.start, start);
    expect(countdown.end, end);
    expect(countdown.countsDown, isTrue);
    expect(countdown.isPaused, isFalse);
    expect(countdown, isNot(LiveUpdateTimer.countdown(end)));
    const paused = LiveUpdateTimer.paused(Duration(minutes: 5));
    expect(paused.pausedTime, const Duration(minutes: 5));
    expect(paused.isPaused, isTrue);
    expect(paused.countsDown, isFalse);
    expect(paused.start, isNull);
    expect(paused.end, isNull);
    expect(paused, const LiveUpdateTimer.paused(Duration(minutes: 5)));
    expect(
      paused.hashCode,
      const LiveUpdateTimer.paused(Duration(minutes: 5)).hashCode,
    );
    expect(paused, isNot(const LiveUpdateTimer.paused(Duration(minutes: 4))));
    expect(LiveUpdateTimer.stopwatch(start).isPaused, isFalse);
  });

  test('metric values with their type', () {
    final at = DateTime.utc(2030);
    const integer = LiveUpdateMetric.integer('Steps', 1979);
    expect(integer.intValue, 1979);
    expect(integer.doubleValue, isNull);
    const decimal = LiveUpdateMetric.decimal('km', 4.2);
    expect(decimal.doubleValue, 4.2);
    expect(decimal.intValue, isNull);
    const text = LiveUpdateMetric.text('Gate', 'B12');
    expect(text.stringValue, 'B12');
    expect(text.dateTimeValue, isNull);
    expect(LiveUpdateMetric.timer('ETA', at).dateTimeValue, at);
    expect(LiveUpdateMetric.stopwatch('Run', at).dateTimeValue, at);
    expect(LiveUpdateMetric.timer('ETA', at).durationValue, isNull);
    const left = Duration(minutes: 3);
    expect(
      const LiveUpdateMetric.pausedTimer('Left', left).durationValue,
      left,
    );
    expect(
      const LiveUpdateMetric.pausedStopwatch('Run', left).durationValue,
      left,
    );
    expect(
      const LiveUpdateMetric.pausedStopwatch('Run', left).stringValue,
      isNull,
    );
  });

  test('the default channel id', () {
    expect(AndroidLiveUpdateOptions.defaultChannelId, 'live_updates');
    expect(
      const AndroidLiveUpdateOptions().channelId,
      AndroidLiveUpdateOptions.defaultChannelId,
    );
  });

  test('the shared alert has value equality and is part of the content', () {
    const a = LiveUpdateAlert(title: 'Arrived');
    expect(a, const LiveUpdateAlert(title: 'Arrived'));
    expect(a.hashCode, const LiveUpdateAlert(title: 'Arrived').hashCode);
    expect(a, isNot(const LiveUpdateAlert()));
    expect(
      a,
      isNot(const LiveUpdateAlert(title: 'Arrived', iosSound: 'a.caf')),
    );
    expect(
      const LiveUpdateAlert(iosSound: 'a.caf'),
      const LiveUpdateAlert(iosSound: 'a.caf'),
    );
    const c = LiveUpdateContent(title: 'T');
    expect(c.copyWith(alert: a).alert, a);
    expect(c.copyWith(alert: a), isNot(c));
    // An alert belongs to one post: copies do not keep it.
    expect(c.copyWith(alert: a).copyWith(body: 'b').alert, isNull);
  });

  test('public content has value equality and is part of the content', () {
    const p = LiveUpdatePublicContent(title: 'Delivery', body: 'On the way');
    expect(
      p,
      const LiveUpdatePublicContent(title: 'Delivery', body: 'On the way'),
    );
    expect(
      p.hashCode,
      const LiveUpdatePublicContent(
        title: 'Delivery',
        body: 'On the way',
      ).hashCode,
    );
    expect(p.keepProgress, isTrue);
    expect(p.keepTimer, isTrue);
    expect(
      p,
      isNot(
        const LiveUpdatePublicContent(
          title: 'Delivery',
          body: 'On the way',
          keepTimer: false,
        ),
      ),
    );
    expect(
      p.toString(),
      'LiveUpdatePublicContent(title: Delivery, body: On the way)',
    );

    const a = LiveUpdateContent(title: 'Order #1234', publicContent: p);
    expect(a, const LiveUpdateContent(title: 'Order #1234', publicContent: p));
    expect(a, isNot(const LiveUpdateContent(title: 'Order #1234')));
    expect(a.copyWith(progress: .5).publicContent, p);
    expect(
      const LiveUpdateContent(title: 'T')
          .copyWith(publicContent: p)
          .publicContent,
      p,
    );
  });

  test('android lock screen visibility defaults to private', () {
    const options = AndroidLiveUpdateOptions();
    expect(options.lockScreenVisibility, AndroidLockScreenVisibility.private);
    expect(
      options,
      isNot(
        const AndroidLiveUpdateOptions(
          lockScreenVisibility: AndroidLockScreenVisibility.secret,
        ),
      ),
    );
  });

  test('endAt and ended content are part of the content', () {
    const e = LiveUpdateEndedContent(title: 'Delivered', body: 'Enjoy');
    expect(e, const LiveUpdateEndedContent(title: 'Delivered', body: 'Enjoy'));
    expect(
      e.hashCode,
      const LiveUpdateEndedContent(title: 'Delivered', body: 'Enjoy').hashCode,
    );
    expect(e, isNot(const LiveUpdateEndedContent(title: 'Delivered')));
    const withIcon = LiveUpdateEndedContent(
      title: 'Delivered',
      icon: LiveUpdateIcon.symbol('checkmark'),
      image: LiveUpdateImage.asset('assets/done.png'),
    );
    expect(
      withIcon,
      const LiveUpdateEndedContent(
        title: 'Delivered',
        icon: LiveUpdateIcon.symbol('checkmark'),
        image: LiveUpdateImage.asset('assets/done.png'),
      ),
    );
    expect(
      withIcon,
      isNot(
        const LiveUpdateEndedContent(
          title: 'Delivered',
          icon: LiveUpdateIcon.symbol('checkmark'),
        ),
      ),
    );
    final at = DateTime(2030);
    final a = LiveUpdateContent(title: 'Order', endAt: at, endedContent: e);
    expect(a, LiveUpdateContent(title: 'Order', endAt: at, endedContent: e));
    expect(a, isNot(LiveUpdateContent(title: 'Order', endAt: at)));
    expect(a, isNot(const LiveUpdateContent(title: 'Order', endedContent: e)));
    expect(a.copyWith(progress: .5).endAt, at);
    expect(a.copyWith(progress: .5).endedContent, e);
    expect(
      const LiveUpdateContent(title: 'x').copyWith(endAt: at, endedContent: e),
      LiveUpdateContent(title: 'x', endAt: at, endedContent: e),
    );
  });

  test('android maxDuration defaults to eight hours', () {
    const options = AndroidLiveUpdateOptions();
    expect(options.maxDuration, const Duration(hours: 8));
    expect(options.removeAtEnd, isFalse);
    expect(options, isNot(const AndroidLiveUpdateOptions(maxDuration: null)));
    expect(options, isNot(const AndroidLiveUpdateOptions(removeAtEnd: true)));
    expect(options, isNot(const AndroidLiveUpdateOptions(separator: ' | ')));
    expect(
      const AndroidLiveUpdateOptions(separator: ' | ').hashCode,
      const AndroidLiveUpdateOptions(separator: ' | ').hashCode,
    );
  });

  test('events name the update by a short stand-in, not its id', () {
    // On Android the id of an update started with a key is the key.
    const id = 'order-42';
    final press = LiveUpdateActionEvent(
      id: 'p1',
      updateId: id,
      actionId: 'cancel',
      key: id,
      pressedAt: DateTime(2026),
    );
    const tap = LiveUpdateTap(updateId: id, key: id, route: '/orders/42');
    const token = LiveUpdateToken(
      type: LiveUpdateTokenType.activity,
      value: 'secret',
      updateId: id,
      key: id,
    );
    final hash = RegExp('#[0-9a-f]{8}');
    for (final text in ['$press', '$tap', '$token']) {
      expect(text, isNot(contains(id)));
      expect(text, contains(hash));
    }
    final stand = hash.firstMatch('$press')![0];
    expect('$press', 'LiveUpdateActionEvent($stand, cancel)');
    expect('$tap', 'LiveUpdateTap($stand)');
    expect('$token', 'LiveUpdateToken(activity, $stand)');
    // Another id gives another stand-in.
    expect(
      '${const LiveUpdateTap(updateId: 'order-43')}',
      isNot('LiveUpdateTap($stand)'),
    );
    expect(
      '${const LiveUpdateToken(type: LiveUpdateTokenType.pushToStart, value: 'x')}',
      'LiveUpdateToken(pushToStart)',
    );
  });
}
