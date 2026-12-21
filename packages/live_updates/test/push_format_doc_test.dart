import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/src/serialization.dart';

/// Every key in [json], also of nested objects and of objects in lists,
/// except the app's own keys of `extra`.
Set<String> keysOf(Object? json) => switch (json) {
  final Map<String, Object?> m => {
    ...m.keys,
    for (final MapEntry(:key, :value) in m.entries)
      if (key != 'extra') ...keysOf(value),
  },
  final List<Object?> l => {for (final v in l) ...keysOf(v)},
  _ => const {},
};

/// The keys in the first column of the tables of `doc/push-format.md`.
Set<String> documentedKeys() => RegExp(r'^\| `([\w-]+)` \|', multiLine: true)
    .allMatches(File('doc/push-format.md').readAsStringSync())
    .map((m) => m.group(1)!)
    .toSet();

final _at = DateTime.utc(2030, 1, 1);

/// Content that sets every option, so that [LiveUpdateContentJson.toJson]
/// writes every key it can write.
final _everything = [
  LiveUpdateContent(
    title: 'Order',
    body: 'On the way',
    caption: '2 items',
    progress: .5,
    icon: const LiveUpdateIcon.native('ic_parcel'),
    color: const Color(0xFF112233),
    route: '/orders/1',
    imageShape: LiveUpdateImageShape.circle,
    actions: const [
      LiveUpdateAction(
        id: 'call',
        title: 'Call',
        opensApp: true,
        requiresUnlock: true,
        icon: LiveUpdateIcon.asset('assets/call.png'),
        iosIcon: LiveUpdateIcon.symbol('phone'),
        androidIcon: LiveUpdateIcon.native('ic_call'),
      ),
    ],
    timer: LiveUpdateTimer.countdown(_at, start: _at),
    metrics: const [
      LiveUpdateMetric.decimal(
        'Distance',
        1.5,
        unit: 'km',
        fractionDigits: 1,
        // ignore: experimental_member_use
        semanticStyle: LiveUpdateSemanticStyle.info,
      ),
    ],
    criticalMetric: 0,
    steps: const LiveUpdateSteps(['Placed', 'Packed'], current: 1),
    journey: const LiveUpdateJourney(
      from: 'A',
      to: 'B',
      fromDetail: '10:00',
      toDetail: '11:00',
    ),
    extra: const {'k': 'v'},
    publicContent: const LiveUpdatePublicContent(title: 'Order', body: 'B'),
    endAt: _at,
    endedContent: const LiveUpdateEndedContent(
      title: 'Delivered',
      body: 'At the door',
      icon: LiveUpdateIcon.symbol('checkmark'),
    ),
    alert: const LiveUpdateAlert(title: 'a', body: 'b', iosSound: 'ding'),
    ios: IosLiveUpdateOptions(
      staleDate: _at,
      relevanceScore: 1,
      compactLeading: IosIslandContent.icon,
      compactTrailing: IosIslandContent.timer,
      minimal: IosIslandContent.progress,
      layout: IosLiveUpdateLayout.metrics,
      backgroundColor: const Color(0xFF000000),
      foregroundColor: const Color(0xFFFFFFFF),
      buttonBackgroundColor: const Color(0xFF111111),
      buttonForegroundColor: const Color(0xFF222222),
      buttonBorderColor: const Color(0xFF333333),
      buttonBorderWidth: 1,
      icon: const LiveUpdateIcon.symbol('shippingbox'),
      islandIcon: const LiveUpdateIcon.symbol('box.truck'),
      secondaryRow: IosLiveUpdateRow.metrics,
      expandedLeading: IosIslandContent.icon,
      expandedTrailing: IosIslandContent.timer,
      lockScreenTrailing: IosIslandContent.timer,
      showThumbnail: false,
      bodyMaxLines: 2,
    ),
    android: AndroidLiveUpdateOptions(
      channelId: 'orders',
      channelName: 'Orders',
      smallIcon: const LiveUpdateIcon.native('ic_stat'),
      shortCriticalText: '5 min',
      when: _at,
      showChronometer: true,
      mode: AndroidLiveUpdateMode.ongoing,
      // ignore: experimental_member_use
      bodySemanticStyle: LiveUpdateSemanticStyle.safe,
      // ignore: experimental_member_use
      progressSemanticStyle: LiveUpdateSemanticStyle.caution,
      progressSegments: const [
        AndroidProgressSegment(
          1,
          color: Color(0xFF444444),
          // ignore: experimental_member_use
          semanticStyle: LiveUpdateSemanticStyle.danger,
        ),
      ],
      progressPoints: const [
        AndroidProgressPoint(
          .5,
          color: Color(0xFF555555),
          // ignore: experimental_member_use
          semanticStyle: LiveUpdateSemanticStyle.info,
        ),
      ],
      progressTrackerIcon: const LiveUpdateIcon.native('ic_tracker'),
      timeoutAfter: const Duration(minutes: 5),
      lockScreenVisibility: AndroidLockScreenVisibility.secret,
      maxDuration: const Duration(hours: 2),
      removeAtEnd: true,
      removeAtCountdownEnd: false,
      // ignore: experimental_member_use
      customLayout: const AndroidCustomLayout('a', expanded: 'b'),
      separator: ' / ',
    ),
  ),
  // A paused timer and metrics of the other kinds.
  LiveUpdateContent(
    title: 'Paused',
    timer: const LiveUpdateTimer.paused(Duration(minutes: 3)),
    metrics: [
      const LiveUpdateMetric.integer('Steps', 10),
      const LiveUpdateMetric.text('Gate', 'B12'),
      LiveUpdateMetric.timer('Left', _at),
      LiveUpdateMetric.stopwatch('Time', _at),
      const LiveUpdateMetric.pausedTimer('Left', Duration(minutes: 1)),
      const LiveUpdateMetric.pausedStopwatch('Time', Duration(minutes: 1)),
    ],
  ),
];

void main() {
  test('doc/push-format.md lists every key the content can carry', () {
    final written = {for (final c in _everything) ...keysOf(c.toJson())};
    // Set by the plugin from the pictures the app passes; a push cannot add
    // pictures (documented in a note, not in the tables).
    final missing = written.difference(documentedKeys())
      ..removeAll(['image', 'extraImages']);
    expect(missing, isEmpty);
  });

  test('doc/push-format.md lists the metric types', () {
    final text = File('doc/push-format.md').readAsStringSync();
    for (final kind in LiveUpdateMetricKind.values) {
      expect(text, contains('`"${kind.name}"`'));
    }
  });

  test('doc/push-format.md lists the Android data message keys', () {
    expect(
      documentedKeys(),
      containsAll([
        'live_updates_event',
        'live_updates_id',
        'live_updates_content',
        'live_updates_dismiss_after',
        'live_updates_timestamp',
      ]),
    );
  });
}
