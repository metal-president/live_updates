import 'dart:convert';

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/src/serialization.dart';

void main() {
  test('minimal content omits nulls', () {
    expect(const LiveUpdateContent(title: 'T').toJson(), {'title': 'T'});
  });

  test('ios and android options are flattened', () {
    final json = LiveUpdateContent(
      title: 'T',
      body: 'B',
      progress: .5,
      route: '/r',
      extra: const {'k': 'v'},
      alert: const LiveUpdateAlert(title: 'a', body: 'b'),
      ios: IosLiveUpdateOptions(
        staleDate: DateTime.fromMillisecondsSinceEpoch(1500),
      ),
      android: AndroidLiveUpdateOptions(
        shortCriticalText: 'ETA',
        color: const Color(0xFF112233),
        when: DateTime.fromMillisecondsSinceEpoch(42),
      ),
    ).toJson();
    expect(json, {
      'title': 'T',
      'body': 'B',
      'progress': .5,
      'route': '/r',
      'extra': {'k': 'v'},
      'staleDate': 1.5,
      'alert': {'title': 'a', 'body': 'b'},
      'channelId': 'live_updates',
      'shortCriticalText': 'ETA',
      // A color for Android alone: not iOS's.
      'tintArgb': null,
      'colorArgb': 0xFF112233,
      'whenEpochMillis': 42,
      'showChronometer': false,
    });
  });

  test('the channel name is sent only when the app gives one', () {
    // Without one, Android keeps the channel's name ("Live updates" for a
    // new channel).
    expect(
      const LiveUpdateContent(
        title: 'T',
        android: AndroidLiveUpdateOptions(channelName: 'Orders'),
      ).toJson(),
      containsPair('channelName', 'Orders'),
    );
    expect(const AndroidLiveUpdateOptions().channelName, isNull);
  });

  test('extra is emitted without iOS options and only when not empty', () {
    expect(
      const LiveUpdateContent(title: 'T', extra: {'eta': '5 min'}).toJson(),
      {
        'title': 'T',
        'extra': {'eta': '5 min'},
      },
    );
    expect(
      const LiveUpdateContent(
        title: 'T',
        ios: IosLiveUpdateOptions(),
      ).toJson().containsKey('extra'),
      isFalse,
    );
  });

  test('a custom layout is encoded with the Android options', () {
    expect(
      const LiveUpdateContent(
        title: 'T',
        android: AndroidLiveUpdateOptions(
          mode: AndroidLiveUpdateMode.ongoing,
          customLayout: AndroidCustomLayout(
            'live_update_courier',
            expanded: 'live_update_courier_expanded',
          ),
        ),
      ).toJson(),
      containsPair('androidLayout', 'live_update_courier'),
    );
    final json = const LiveUpdateContent(
      title: 'T',
      android: AndroidLiveUpdateOptions(
        customLayout: AndroidCustomLayout('live_update_courier'),
      ),
    ).toJson();
    expect(json['androidLayout'], 'live_update_courier');
    expect(json.containsKey('androidExpandedLayout'), isFalse);
    expect(
      const LiveUpdateContent(
        title: 'T',
        android: AndroidLiveUpdateOptions(
          customLayout: AndroidCustomLayout('a', expanded: 'b'),
        ),
      ).toJson()['androidExpandedLayout'],
      'b',
    );
    expect(
      const LiveUpdateContent(
        title: 'T',
        android: AndroidLiveUpdateOptions(),
      ).toJson().containsKey('androidLayout'),
      isFalse,
    );
  });

  test('actions are encoded', () {
    expect(
      const LiveUpdateContent(
        title: 'T',
        actions: [
          LiveUpdateAction(id: 'a', title: 'A'),
          LiveUpdateAction(
            id: 'b',
            title: 'B',
            opensApp: true,
            requiresUnlock: true,
            icon: LiveUpdateIcon.symbol('xmark'),
            androidIcon: LiveUpdateIcon.native('ic_close'),
          ),
        ],
      ).toJson()['actions'],
      [
        {'id': 'a', 'title': 'A'},
        {
          'id': 'b',
          'title': 'B',
          'opensApp': true,
          'requiresUnlock': true,
          'icon': {'symbol': 'xmark'},
          'androidIcon': {'native': 'ic_close'},
        },
      ],
    );
  });

  test('android mode is encoded unless it is the default', () {
    Object? mode(AndroidLiveUpdateMode m) => LiveUpdateContent(
      title: 'T',
      android: AndroidLiveUpdateOptions(mode: m),
    ).toJson()['androidMode'];
    expect(mode(AndroidLiveUpdateMode.liveUpdate), isNull);
    expect(mode(AndroidLiveUpdateMode.ongoing), 'ongoing');
    expect(mode(AndroidLiveUpdateMode.classic), 'classic');
  });

  test('android metrics and semantic styles', () {
    final end = DateTime.fromMillisecondsSinceEpoch(1700000000000);
    final json = LiveUpdateContent(
      title: 't',
      metrics: [
        const LiveUpdateMetric.integer('Steps', 1979),
        const LiveUpdateMetric.decimal(
          'Distance',
          4.25,
          unit: 'km',
          fractionDigits: 2,
          semanticStyle: LiveUpdateSemanticStyle.caution,
        ),
        const LiveUpdateMetric.text('Gate', 'B12'),
        LiveUpdateMetric.timer('ETA', end),
        const LiveUpdateMetric.pausedStopwatch('Time', Duration(seconds: 90)),
      ],
      criticalMetric: 3,
      android: AndroidLiveUpdateOptions(
        bodySemanticStyle: LiveUpdateSemanticStyle.danger,
        progressSemanticStyle: LiveUpdateSemanticStyle.safe,
      ),
    ).toJson();
    expect(json['metrics'], [
      {'label': 'Steps', 'type': 'integer', 'value': 1979},
      {
        'label': 'Distance',
        'type': 'decimal',
        'value': 4.25,
        'unit': 'km',
        'fractionDigits': 2,
        'semanticStyle': 'caution',
      },
      {'label': 'Gate', 'type': 'text', 'value': 'B12'},
      {'label': 'ETA', 'type': 'timer', 'value': 1700000000000},
      {'label': 'Time', 'type': 'pausedStopwatch', 'value': 90000},
    ]);
    expect(json['criticalMetric'], 3);
    expect(json['bodySemanticStyle'], 'danger');
    expect(json['progressSemanticStyle'], 'safe');
  });

  test('no metric keys by default', () {
    final json = const LiveUpdateContent(
      title: 't',
      android: AndroidLiveUpdateOptions(),
    ).toJson();
    expect(json.containsKey('metrics'), isFalse);
    expect(json.containsKey('bodySemanticStyle'), isFalse);
  });

  test('non-finite decimals are left out; const options compile', () {
    const content = LiveUpdateContent(
      title: 't',
      metrics: [
        LiveUpdateMetric.decimal('Bad', double.nan),
        LiveUpdateMetric.integer('Steps', 1),
      ],
      criticalMetric: 1,
    );
    final json = content.toJson();
    expect(json['metrics'], [
      {'label': 'Bad', 'type': 'decimal', 'value': null, 'fractionDigits': 1},
      {'label': 'Steps', 'type': 'integer', 'value': 1},
    ]);
    expect(jsonEncode(json), isA<String>());
    for (final score in [
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      final scored = LiveUpdateContent(
        title: 't',
        ios: IosLiveUpdateOptions(relevanceScore: score),
      ).toJson();
      expect(scored.containsKey('relevanceScore'), isFalse);
      expect(jsonEncode(scored), isA<String>());
    }
  });

  test('timers are sent as seconds since 1970', () {
    final at = DateTime.fromMillisecondsSinceEpoch(1700000000500);
    expect(
      LiveUpdateContent(
        title: 't',
        timer: LiveUpdateTimer.countdown(at),
      ).toJson()['timerEnd'],
      1700000000.5,
    );
    final json = LiveUpdateContent(
      title: 't',
      timer: LiveUpdateTimer.stopwatch(at),
    ).toJson();
    expect(json['timerStart'], 1700000000.5);
    expect(json.containsKey('timerEnd'), isFalse);
    final both = LiveUpdateContent(
      title: 't',
      timer: LiveUpdateTimer.countdown(
        at.add(const Duration(hours: 1)),
        start: at,
      ),
    ).toJson();
    expect(both['timerStart'], 1700000000.5);
    expect(both['timerEnd'], 1700003600.5);
    expect(both.containsKey('timerPaused'), isFalse);
  });

  test('a paused timer is sent as the seconds it shows', () {
    expect(
      const LiveUpdateContent(
        title: 't',
        timer: LiveUpdateTimer.paused(Duration(minutes: 1, milliseconds: 500)),
      ).toJson(),
      {'title': 't', 'timerPaused': 60.5},
    );
    // Never negative.
    expect(
      const LiveUpdateContent(
        title: 't',
        timer: LiveUpdateTimer.paused(Duration(seconds: -5)),
      ).toJson()['timerPaused'],
      0,
    );
  });

  test('the shared color goes to both platforms; their own color wins', () {
    expect(
      const LiveUpdateContent(title: 't', color: Color(0xFF112233)).toJson(),
      {'title': 't', 'tintArgb': 0xFF112233, 'colorArgb': 0xFF112233},
    );
    final own = const LiveUpdateContent(
      title: 't',
      color: Color(0xFF112233),
      ios: IosLiveUpdateOptions(color: Color(0xFF445566)),
      android: AndroidLiveUpdateOptions(color: Color(0xFF778899)),
    ).toJson();
    expect(own['tintArgb'], 0xFF445566);
    expect(own['colorArgb'], 0xFF778899);
    final iosOnly = const LiveUpdateContent(
      title: 't',
      ios: IosLiveUpdateOptions(color: Color(0xFF445566)),
    ).toJson();
    expect(iosOnly['tintArgb'], 0xFF445566);
    expect(iosOnly.containsKey('colorArgb'), isFalse);
  });

  test('android progress parts and timeout', () {
    final json = const LiveUpdateContent(
      title: 't',
      android: AndroidLiveUpdateOptions(
        progressSegments: [
          AndroidProgressSegment(1, color: Color(0xFFFF0000)),
          AndroidProgressSegment(
            3,
            semanticStyle: LiveUpdateSemanticStyle.caution,
          ),
        ],
        progressPoints: [AndroidProgressPoint(.5)],
        progressTrackerIcon: LiveUpdateIcon.native('ic_car'),
        timeoutAfter: Duration(minutes: 90),
      ),
    ).toJson();
    expect(json['progressSegments'], [
      {'length': 1, 'colorArgb': 0xFFFF0000},
      {'length': 3, 'semanticStyle': 'caution'},
    ]);
    expect(json['progressPoints'], [
      {'position': .5},
    ]);
    expect(json['progressTrackerIcon'], {'native': 'ic_car'});
    expect(json['timeoutAfterMillis'], 5400000);
  });

  test('removeAtCountdownEnd is sent only when turned off', () {
    expect(
      const LiveUpdateContent(
        title: 't',
        android: AndroidLiveUpdateOptions(),
      ).toJson().containsKey('removeAtCountdownEnd'),
      isFalse,
    );
    expect(
      const LiveUpdateContent(
        title: 't',
        android: AndroidLiveUpdateOptions(removeAtCountdownEnd: false),
      ).toJson()['removeAtCountdownEnd'],
      isFalse,
    );
  });

  test('the Android separator is sent only when it is not the default', () {
    expect(const AndroidLiveUpdateOptions().separator, ' \u00b7 ');
    expect(
      const LiveUpdateContent(
        title: 't',
        android: AndroidLiveUpdateOptions(),
      ).toJson().containsKey('androidSeparator'),
      isFalse,
    );
    expect(
      const LiveUpdateContent(
        title: 't',
        android: AndroidLiveUpdateOptions(separator: ' | '),
      ).toJson()['androidSeparator'],
      ' | ',
    );
  });

  test('an Android-only color is not read as the iOS color', () {
    // iOS reads colorArgb when tintArgb is absent (a push may send only
    // the shared colorArgb), so a color for Android alone sends an explicit
    // null tintArgb.
    const red = Color(0xFFFF0000);
    const blue = Color(0xFF0000FF);
    Map<String, Object?> json({Color? shared, Color? ios, Color? android}) =>
        LiveUpdateContent(
          title: 't',
          color: shared,
          ios: ios == null ? null : IosLiveUpdateOptions(color: ios),
          android: android == null
              ? null
              : AndroidLiveUpdateOptions(color: android),
        ).toJson();
    final onlyAndroid = json(android: red);
    expect(onlyAndroid.containsKey('tintArgb'), isTrue);
    expect(onlyAndroid['tintArgb'], isNull);
    expect(onlyAndroid['colorArgb'], red.toARGB32());
    expect(json(shared: red)['tintArgb'], red.toARGB32());
    expect(json(shared: red)['colorArgb'], red.toARGB32());
    expect(json(ios: blue, android: red)['tintArgb'], blue.toARGB32());
    expect(json(shared: blue, android: red)['tintArgb'], blue.toARGB32());
    expect(json().containsKey('tintArgb'), isFalse);
    expect(json().containsKey('colorArgb'), isFalse);
    expect(json(ios: blue).containsKey('colorArgb'), isFalse);
  });

  test('a shared alert maps to both platforms', () {
    final json = const LiveUpdateContent(
      title: 'Order',
      body: 'Here',
      alert: LiveUpdateAlert(),
    ).toJson();
    // One key for both: Android alerts when it is there.
    expect(json['alert'], {'title': 'Order', 'body': 'Here'});
    expect(json.containsKey('androidAlert'), isFalse);
    final custom = const LiveUpdateContent(
      title: 'Order',
      alert: LiveUpdateAlert(title: 'Arrived', body: 'At the door'),
    ).toJson();
    expect(custom['alert'], {'title': 'Arrived', 'body': 'At the door'});
    final sound = const LiveUpdateContent(
      title: 'Order',
      alert: LiveUpdateAlert(iosSound: 's.caf'),
    ).toJson();
    expect(sound['alert'], {'title': 'Order', 'body': '', 'sound': 's.caf'});
    // Without its own text, the public text (it can show when locked).
    final private = const LiveUpdateContent(
      title: 'Prescription for J. Doe',
      body: 'Ready',
      publicContent: LiveUpdatePublicContent(title: 'Order ready'),
      alert: LiveUpdateAlert(),
    ).toJson();
    expect(private['alert'], {'title': 'Order ready', 'body': ''});
    final none = const LiveUpdateContent(title: 'Order').toJson();
    expect(none.containsKey('alert'), isFalse);
  });

  test('dynamic island choices', () {
    final json = const LiveUpdateContent(
      title: 't',
      extra: {'gate': 'B12'},
      ios: IosLiveUpdateOptions(
        compactLeading: IosIslandContent.timer,
        compactTrailing: IosIslandContent.extra('gate'),
        minimal: IosIslandContent.timer,
      ),
    ).toJson();
    expect(json['compactLeading'], 'timer');
    expect(json['compactTrailing'], 'extra:gate');
    expect(json['minimal'], 'timer');
    expect(
      const LiveUpdateContent(title: 't', ios: IosLiveUpdateOptions()).toJson(),
      isNot(contains('compactTrailing')),
    );
  });

  test('image shape', () {
    expect(
      const LiveUpdateContent(
        title: 't',
        imageShape: LiveUpdateImageShape.circle,
      ).toJson()['imageShape'],
      'circle',
    );
    // The standard shape sends nothing.
    expect(
      const LiveUpdateContent(title: 't').toJson(),
      isNot(contains('imageShape')),
    );
  });

  test('caption and layout options', () {
    final json = const LiveUpdateContent(
      title: 't',
      caption: 'Order #1234',
      ios: IosLiveUpdateOptions(
        secondaryRow: IosLiveUpdateRow.metrics,
        expandedLeading: IosIslandContent.extra('gate'),
        expandedTrailing: IosIslandContent.progress,
        lockScreenTrailing: IosIslandContent.caption,
        showThumbnail: false,
        bodyMaxLines: 3,
      ),
    ).toJson();
    expect(json['caption'], 'Order #1234');
    expect(json['secondaryRow'], 'metrics');
    expect(json['expandedLeading'], 'extra:gate');
    expect(json['expandedTrailing'], 'progress');
    expect(json['lockScreenTrailing'], 'caption');
    expect(json['showThumbnail'], false);
    expect(json['bodyMaxLines'], 3);
    expect(IosLiveUpdateRow.stepper.value, 'stepper');
    expect(IosLiveUpdateRow.journey.value, 'journey');
    // Defaults send nothing; an empty caption is no caption.
    final plain = const LiveUpdateContent(
      title: 't',
      caption: '',
      ios: IosLiveUpdateOptions(),
    ).toJson();
    for (final key in [
      'caption',
      'secondaryRow',
      'expandedLeading',
      'expandedTrailing',
      'lockScreenTrailing',
      'showThumbnail',
      'bodyMaxLines',
    ]) {
      expect(plain, isNot(contains(key)), reason: key);
    }
    // bodyMaxLines is clamped to 1-3.
    for (final (given, sent) in [(0, 1), (-4, 1), (2, 2), (9, 3)]) {
      expect(
        LiveUpdateContent(
          title: 't',
          ios: IosLiveUpdateOptions(bodyMaxLines: given),
        ).toJson()['bodyMaxLines'],
        sent,
      );
    }
  });

  test('ios colors', () {
    final json = const LiveUpdateContent(
      title: 't',
      ios: IosLiveUpdateOptions(
        color: Color(0xFF3949AB),
        backgroundColor: Color(0xCC000000),
        foregroundColor: Color(0xFF111111),
        buttonBackgroundColor: Color(0xFFD32F2F),
        buttonForegroundColor: Color(0x80FFFFFF),
      ),
    ).toJson();
    expect(json['tintArgb'], 0xFF3949AB);
    expect(json['backgroundArgb'], 0xCC000000);
    expect(json['foregroundArgb'], 0xFF111111);
    expect(json['buttonBackgroundArgb'], 0xFFD32F2F);
    expect(json['buttonForegroundArgb'], 0x80FFFFFF);
    expect(json.containsKey('colorArgb'), isFalse);
    // Absent without the options.
    final plain = const LiveUpdateContent(
      title: 't',
      ios: IosLiveUpdateOptions(),
    ).toJson();
    expect(plain.containsKey('buttonBackgroundArgb'), isFalse);
    expect(plain.containsKey('buttonForegroundArgb'), isFalse);
    expect(plain.containsKey('buttonBorderArgb'), isFalse);
    expect(plain.containsKey('buttonBorderWidth'), isFalse);
  });

  test('ios button border', () {
    Map<String, Object?> json(double? width) => LiveUpdateContent(
      title: 't',
      ios: IosLiveUpdateOptions(
        buttonBorderColor: const Color(0x80FFFFFF),
        buttonBorderWidth: width,
      ),
    ).toJson();
    expect(json(null)['buttonBorderArgb'], 0x80FFFFFF);
    expect(json(null).containsKey('buttonBorderWidth'), isFalse);
    expect(json(2)['buttonBorderWidth'], 2.0);
    // Clamped to 0.5–4; not a number: left out (the default width).
    expect(json(10)['buttonBorderWidth'], 4.0);
    expect(json(0)['buttonBorderWidth'], 0.5);
    expect(json(double.nan).containsKey('buttonBorderWidth'), isFalse);
    expect(json(double.infinity).containsKey('buttonBorderWidth'), isFalse);
    // Without a border color the width has no effect: left out.
    final widthOnly = const LiveUpdateContent(
      title: 't',
      ios: IosLiveUpdateOptions(buttonBorderWidth: 2),
    ).toJson();
    expect(widthOnly.containsKey('buttonBorderWidth'), isFalse);
  });

  test('steps, journey and layout', () {
    final json = const LiveUpdateContent(
      title: 't',
      steps: LiveUpdateSteps(['Placed', 'Preparing', 'Delivered'], current: 1),
      journey: LiveUpdateJourney(from: 'A', to: 'B', toDetail: '12:30'),
      ios: IosLiveUpdateOptions(layout: IosLiveUpdateLayout.stepper),
    ).toJson();
    expect(json['steps'], {
      'labels': ['Placed', 'Preparing', 'Delivered'],
      'current': 1,
    });
    expect(json['journey'], {'from': 'A', 'to': 'B', 'toDetail': '12:30'});
    expect(json['layout'], 'stepper');
    expect(
      const LiveUpdateContent(
        title: 't',
        ios: IosLiveUpdateOptions(layout: IosLiveUpdateLayout.custom('map')),
      ).toJson()['layout'],
      'map',
    );
  });

  test('icons: one kind each, platform options under their own keys', () {
    final json = const LiveUpdateContent(
      title: 'T',
      icon: LiveUpdateIcon.asset('assets/a.png'),
      ios: IosLiveUpdateOptions(
        icon: LiveUpdateIcon.symbol('shippingbox'),
        islandIcon: LiveUpdateIcon.native('island'),
      ),
      android: AndroidLiveUpdateOptions(
        smallIcon: LiveUpdateIcon.native('ic_stat'),
      ),
    ).toJson();
    expect(json['icon'], {'asset': 'assets/a.png'});
    expect(json['iosIcon'], {'symbol': 'shippingbox'});
    expect(json['islandIcon'], {'native': 'island'});
    expect(json['androidSmallIcon'], {'native': 'ic_stat'});
    expect(json.containsKey('iconName'), isFalse);
  });

  test('icon equality and toString', () {
    expect(const LiveUpdateIcon.native('a'), const LiveUpdateIcon.native('a'));
    expect(
      const LiveUpdateIcon.native('a'),
      isNot(const LiveUpdateIcon.asset('a')),
    );
    expect(
      const LiveUpdateIcon.symbol('a').toString(),
      'LiveUpdateIcon.symbol(a)',
    );
  });

  test('public content and lock screen visibility are encoded', () {
    expect(
      const LiveUpdateContent(
        title: 'Order #1234',
        publicContent: LiveUpdatePublicContent(title: 'Delivery'),
      ).toJson(),
      {
        'title': 'Order #1234',
        'publicContent': {
          'title': 'Delivery',
          'keepProgress': true,
          'keepTimer': true,
        },
      },
    );
    final json = const LiveUpdateContent(
      title: 'T',
      publicContent: LiveUpdatePublicContent(
        title: 'P',
        body: 'B',
        keepProgress: false,
        keepTimer: false,
      ),
      android: AndroidLiveUpdateOptions(
        lockScreenVisibility: AndroidLockScreenVisibility.secret,
      ),
    ).toJson();
    expect(json['publicContent'], {
      'title': 'P',
      'body': 'B',
      'keepProgress': false,
      'keepTimer': false,
    });
    expect(json['androidLockScreenVisibility'], 'secret');
    // The default (private) is not sent.
    expect(
      const LiveUpdateContent(
        title: 'T',
        android: AndroidLiveUpdateOptions(),
      ).toJson().containsKey('androidLockScreenVisibility'),
      isFalse,
    );
    // Valid JSON for the native side and remote payloads.
    expect(jsonDecode(jsonEncode(json)), json);
  });

  test('endAt, ended content and its stale date', () {
    final endAt = DateTime.fromMillisecondsSinceEpoch(90000);
    final json = LiveUpdateContent(
      title: 'Order',
      endAt: endAt,
      endedContent: const LiveUpdateEndedContent(title: 'Delivered'),
    ).toJson();
    expect(json, {
      'title': 'Order',
      'endAt': 90.0,
      'endedContent': {'title': 'Delivered'},
      // endAt is the iOS stale date.
      'staleDate': 90.0,
    });
    // An explicit iOS stale date wins.
    final explicit = LiveUpdateContent(
      title: 'Order',
      endAt: endAt,
      endedContent: const LiveUpdateEndedContent(title: 'Done', body: 'Enjoy'),
      ios: IosLiveUpdateOptions(
        staleDate: DateTime.fromMillisecondsSinceEpoch(60000),
      ),
    ).toJson();
    expect(explicit['staleDate'], 60.0);
    expect(
      const LiveUpdateContent(
        title: 'x',
        endedContent: LiveUpdateEndedContent(
          title: 'Done',
          icon: LiveUpdateIcon.symbol('checkmark'),
        ),
      ).toJson()['endedContent'],
      {
        'title': 'Done',
        'icon': {'symbol': 'checkmark'},
      },
    );
    expect(explicit['endedContent'], {'title': 'Done', 'body': 'Enjoy'});
    expect(jsonDecode(jsonEncode(explicit)), explicit);
  });

  test('android maxDuration and removeAtEnd', () {
    // The default (8 hours) is not sent: the platform applies it.
    expect(
      const LiveUpdateContent(
        title: 'T',
        android: AndroidLiveUpdateOptions(),
      ).toJson().containsKey('maxDurationMillis'),
      isFalse,
    );
    Map<String, Object?> android(AndroidLiveUpdateOptions a) =>
        LiveUpdateContent(title: 'T', android: a).toJson();
    expect(
      android(
        const AndroidLiveUpdateOptions(maxDuration: null),
      )['maxDurationMillis'],
      0,
    );
    expect(
      android(
        const AndroidLiveUpdateOptions(maxDuration: Duration(hours: 1)),
      )['maxDurationMillis'],
      3600000,
    );
    // Zero is not "no limit".
    expect(
      android(
        const AndroidLiveUpdateOptions(maxDuration: Duration.zero),
      )['maxDurationMillis'],
      1,
    );
    expect(android(const AndroidLiveUpdateOptions())['removeAtEnd'], isNull);
    expect(
      android(const AndroidLiveUpdateOptions(removeAtEnd: true))['removeAtEnd'],
      isTrue,
    );
  });
}
