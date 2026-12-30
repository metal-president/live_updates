import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/preview.dart';
import 'package:live_updates/src/preview/live_update_preview.dart'
    show metricText;
import 'package:live_updates/src/preview/preview_state.dart';

final _now = DateTime(2026, 12, 8, 12);
final _in15 = _now.add(const Duration(minutes: 15));

Future<void> _pump(
  WidgetTester tester,
  LiveUpdateContent content,
  LiveUpdatePreviewSurface surface, {
  bool? stale,
  bool hide = false,
  int android = 16,
  bool disclaimer = false,
  double width = 400,
}) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: LiveUpdatePreview(
            content: content,
            surface: surface,
            now: _now,
            stale: stale,
            hideSensitiveContent: hide,
            androidVersion: android,
            showDisclaimer: disclaimer,
          ),
        ),
      ),
    ),
  );
}

void main() {
  group('iOS state', () {
    test('the minimal island shows a timer as the ring or the icon', () {
      IosPreviewState minimal({double? progress}) => IosPreviewState.of(
        LiveUpdateContent(
          title: 't',
          progress: progress,
          timer: LiveUpdateTimer.countdown(DateTime(2030)),
          ios: const IosLiveUpdateOptions(minimal: IosIslandContent.timer),
        ),
      );
      expect(minimal().minimalShown, 'icon');
      expect(minimal(progress: 0.5).minimalShown, 'progress');
      // Other choices stay as they are.
      expect(
        IosPreviewState.of(
          const LiveUpdateContent(
            title: 't',
            ios: IosLiveUpdateOptions(minimal: IosIslandContent.title),
          ),
        ).minimalShown,
        'title',
      );
    });

    test('layouts fall back to standard without their data', () {
      for (final layout in [
        IosLiveUpdateLayout.timer,
        IosLiveUpdateLayout.metrics,
        IosLiveUpdateLayout.stepper,
        IosLiveUpdateLayout.journey,
      ]) {
        final s = IosPreviewState.of(
          LiveUpdateContent(
            title: 't',
            ios: IosLiveUpdateOptions(layout: layout),
          ),
        );
        expect(s.layout, 'standard', reason: layout.value);
      }
      expect(
        IosPreviewState.of(
          const LiveUpdateContent(
            title: 't',
            ios: IosLiveUpdateOptions(
              layout: IosLiveUpdateLayout.custom('mine'),
            ),
          ),
        ).layout,
        'mine',
      );
    });

    test('secondary row only with standard or timer and its data', () {
      const metrics = [LiveUpdateMetric.integer('Stops', 2)];
      expect(
        IosPreviewState.of(
          const LiveUpdateContent(
            title: 't',
            metrics: metrics,
            ios: IosLiveUpdateOptions(secondaryRow: IosLiveUpdateRow.metrics),
          ),
        ).secondaryRow,
        'metrics',
      );
      expect(
        IosPreviewState.of(
          const LiveUpdateContent(
            title: 't',
            ios: IosLiveUpdateOptions(secondaryRow: IosLiveUpdateRow.metrics),
          ),
        ).secondaryRow,
        isNull,
      );
      expect(
        IosPreviewState.of(
          const LiveUpdateContent(
            title: 't',
            metrics: metrics,
            ios: IosLiveUpdateOptions(
              layout: IosLiveUpdateLayout.metrics,
              secondaryRow: IosLiveUpdateRow.metrics,
            ),
          ),
        ).secondaryRow,
        isNull,
      );
    });

    test('body lines and small-area picks', () {
      final s = IosPreviewState.of(
        LiveUpdateContent(
          title: 't',
          body: 'b',
          caption: 'c',
          timer: LiveUpdateTimer.countdown(_in15),
          extra: const {'gate': 'B12'},
          ios: const IosLiveUpdateOptions(
            compactTrailing: IosIslandContent.progress,
            lockScreenTrailing: IosIslandContent.title,
            expandedTrailing: IosIslandContent.extra('gate'),
          ),
        ),
      );
      expect(s.bodyLines, 1); // A caption makes the row tall.
      expect(s.pick(s.compactTrailing, const ['progress', 'timer']), 'timer');
      expect(s.lockScreenTrailingShown, 'timer');
      expect(s.expandedTrailingShown, 'extra:gate');
      expect(s.text('extra:gate'), 'B12');
      expect(
        IosPreviewState.of(const LiveUpdateContent(title: 't')).bodyLines,
        2,
      );
    });

    test('public and ended states', () {
      final content = LiveUpdateContent(
        title: 'Order for Alex',
        body: 'Door code 1234',
        progress: .5,
        timer: LiveUpdateTimer.countdown(_in15),
        extra: const {'k': 'v'},
        publicContent: const LiveUpdatePublicContent(
          title: 'Order',
          keepTimer: false,
        ),
        endedContent: LiveUpdateEndedContent(
          title: 'Delivered',
          body: 'To Sam',
          image: LiveUpdateImage.memory(Uint8List.fromList([1])),
        ),
        ios: const IosLiveUpdateOptions(
          compactTrailing: IosIslandContent.extra('k'),
          minimal: IosIslandContent.title,
        ),
      );
      final public = IosPreviewState.public(content);
      expect(public.title, 'Order');
      expect(public.body, isNull);
      expect(public.progress, .5);
      expect(public.hasTimer, isFalse);
      expect(public.compactTrailing, isNull);
      final ended = IosPreviewState.ended(content);
      expect(ended.title, 'Delivered');
      expect(ended.image, isNotNull);
      expect(ended.progress, isNull);
      expect(ended.minimal, 'title');
      expect(ended.compactTrailing, isNull);
      final hidden = IosPreviewState.ended(content, hidden: true);
      expect(hidden.title, 'Order');
      expect(hidden.body, isNull);
      expect(hidden.image, isNull);
    });
  });

  group('timers', () {
    final start = _now.subtract(const Duration(minutes: 5));
    final countdown = LiveUpdateContent(
      title: 'Parking',
      timer: LiveUpdateTimer.countdown(_in15, start: start),
    );
    const paused = LiveUpdateContent(
      title: 'Workout',
      timer: LiveUpdateTimer.paused(Duration(minutes: 12, seconds: 34)),
    );

    test('iOS: a countdown with a start fills the bar over time', () {
      final s = IosPreviewState.of(countdown);
      expect(s.progress, isNull);
      expect(s.hasProgress, isTrue);
      expect(s.progressAt(_now), .25);
      expect(s.pick(null, const ['progress', 'timer']), 'progress');
      expect(s.timerText(_now), '15:00');
      // Its own progress wins.
      final own = IosPreviewState.of(countdown.copyWith(progress: .9));
      expect(own.progressAt(_now), .9);
      // Without the start, or with the start after the end, no bar.
      expect(
        IosPreviewState.of(
          LiveUpdateContent(
            title: 't',
            timer: LiveUpdateTimer.countdown(_in15),
          ),
        ).hasProgress,
        isFalse,
      );
      expect(
        IosPreviewState.of(
          LiveUpdateContent(
            title: 't',
            timer: LiveUpdateTimer.countdown(start, start: _in15),
          ),
        ).hasProgress,
        isFalse,
      );
    });

    test('iOS: a paused timer shows its time', () {
      final s = IosPreviewState.of(paused);
      expect(s.hasTimer, isTrue);
      expect(s.hasProgress, isFalse);
      expect(s.timerText(_now), '12:34');
      expect(s.timerText(_now.add(const Duration(hours: 1))), '12:34');
    });

    test('the public state needs both keep flags for the bar', () {
      LiveUpdateContent withPublic({
        required bool progress,
        required bool timer,
      }) => countdown.copyWith(
        publicContent: LiveUpdatePublicContent(
          title: 'P',
          keepProgress: progress,
          keepTimer: timer,
        ),
      );
      final both = IosPreviewState.public(
        withPublic(progress: true, timer: true),
      );
      expect(both.hasProgress, isTrue);
      final noProgress = IosPreviewState.public(
        withPublic(progress: false, timer: true),
      );
      expect(noProgress.hasProgress, isFalse);
      expect(noProgress.timerText(_now), '15:00');
      final android = AndroidPreviewState.of(
        withPublic(progress: false, timer: true),
        version: 16,
        hidden: true,
      );
      expect(android.progressAt(_now), isNull);
      expect(android.chronometer(_now), '15:00');
      expect(
        AndroidPreviewState.of(
          withPublic(progress: true, timer: true),
          version: 16,
          hidden: true,
        ).progressAt(_now),
        .25,
      );
      final pausedPublic = IosPreviewState.public(
        paused.copyWith(
          publicContent: const LiveUpdatePublicContent(title: 'P'),
        ),
      );
      expect(pausedPublic.timerText(_now), '12:34');
    });

    test('Android: the progress when posted, a paused timer as text', () {
      final s = AndroidPreviewState.of(countdown, version: 16);
      expect(s.progressAt(_now), .25);
      expect(s.chronometer(_now), '15:00');
      final p = AndroidPreviewState.of(paused, version: 16);
      expect(p.chronometer(_now), isNull);
      expect(p.pausedTimer, '12:34');
      expect(p.contentText, '12:34');
      final withBody = AndroidPreviewState.of(
        paused.copyWith(body: 'Paused'),
        version: 16,
      );
      expect(withBody.contentText, 'Paused · 12:34');
      expect(withBody.subText, isNull);
    });

    test('Android 15 and classic mode: one line collapsed', () {
      const content = LiveUpdateContent(
        title: 'Order',
        body: 'On the way',
        caption: 'Order #1234',
      );
      final old = AndroidPreviewState.of(content, version: 15);
      expect(old.contentText, 'On the way · Order #1234');
      expect(old.lines, ['On the way', 'Order #1234']);
    });

    test('Android: a paused metric of the same time is not repeated', () {
      const left = Duration(minutes: 12, seconds: 34);
      LiveUpdateContent paused(List<LiveUpdateMetric> metrics) =>
          LiveUpdateContent(
            title: 'Pasta',
            body: 'Paused',
            timer: LiveUpdateTimer.paused(left),
            metrics: metrics,
          );
      final same = paused([LiveUpdateMetric.pausedTimer('Left', left)]);
      expect(
        AndroidPreviewState.of(same, version: 16).contentText,
        'Paused · Left: 12:34',
      );
      // Android 17: MetricStyle shows it.
      expect(AndroidPreviewState.of(same, version: 17).subText, isNull);
      // A clock time that reads the same is another value.
      expect(
        AndroidPreviewState.of(
          paused([LiveUpdateMetric.text('Arrives', '12:34')]),
          version: 16,
        ).contentText,
        'Paused · 12:34 · Arrives: 12:34',
      );
      // With a running metric, MetricStyle goes when the update ends after
      // a restart, so the text keeps the time.
      expect(
        AndroidPreviewState.of(
          paused([
            LiveUpdateMetric.pausedTimer('Left', left),
            LiveUpdateMetric.stopwatch('Total', DateTime(2030)),
          ]),
          version: 17,
        ).subText,
        '12:34',
      );
      // MetricStyle shows the metrics it accepts: the paused one fourth,
      // after left-out entries, is shown, so the time is not repeated.
      expect(
        AndroidPreviewState.of(
          paused([
            const LiveUpdateMetric.decimal('A', double.nan),
            const LiveUpdateMetric.decimal('B', double.infinity),
            const LiveUpdateMetric.integer('Step', 2),
            LiveUpdateMetric.pausedTimer('Left', left),
          ]),
          version: 17,
        ).subText,
        isNull,
      );
    });
  });

  group('Android state', () {
    test('text lines become the content text and the sub text', () {
      const content = LiveUpdateContent(
        title: 't',
        body: 'b',
        caption: 'c',
        steps: LiveUpdateSteps(['A', 'B', 'C'], current: 1),
      );
      // Android 16+ shows the sub text above the content text: the caption
      // and the detail follow the body, as on iOS.
      final s = AndroidPreviewState.of(content, version: 16);
      expect(s.contentText, 'b · c · 2/3 B');
      expect(s.subText, isNull);
      expect(s.progressAt(DateTime(2030)), .5);
      // Without a body, the caption is the content text.
      final noBody = AndroidPreviewState.of(
        const LiveUpdateContent(
          title: 't',
          caption: 'c',
          steps: LiveUpdateSteps(['A', 'B', 'C'], current: 1),
        ),
        version: 16,
      );
      expect(noBody.contentText, 'c · 2/3 B');
      expect(noBody.subText, isNull);
      // The separator of the Android options, if it is 1 to 10 UTF-16 code
      // units.
      expect(
        AndroidPreviewState.of(
          const LiveUpdateContent(
            title: 't',
            body: 'b',
            caption: 'c',
            steps: LiveUpdateSteps(['A', 'B', 'C'], current: 1),
            journey: LiveUpdateJourney(from: 'X', to: 'Y'),
            android: AndroidLiveUpdateOptions(separator: ' | '),
          ),
          version: 16,
        ).contentText,
        'b | c | 2/3 B | X → Y',
      );
      for (final bad in ['', '-' * 11]) {
        expect(
          AndroidPreviewState.of(
            LiveUpdateContent(
              title: 't',
              body: 'b',
              caption: 'c',
              android: AndroidLiveUpdateOptions(separator: bad),
            ),
            version: 16,
          ).contentText,
          'b · c',
        );
      }
      // The public version keeps it for the paused time.
      expect(
        AndroidPreviewState.of(
          const LiveUpdateContent(
            title: 't',
            body: 'secret',
            timer: LiveUpdateTimer.paused(Duration(minutes: 1)),
            publicContent: LiveUpdatePublicContent(title: 't', body: 'p'),
            android: AndroidLiveUpdateOptions(separator: ' | '),
          ),
          version: 16,
          hidden: true,
        ).contentText,
        'p | 01:00',
      );
      final classic = AndroidPreviewState.of(
        const LiveUpdateContent(
          title: 't',
          body: 'b',
          caption: 'c',
          android: AndroidLiveUpdateOptions(
            mode: AndroidLiveUpdateMode.classic,
          ),
        ),
        version: 16,
      );
      expect(classic.subText, isNull);
      expect(classic.lines, ['b', 'c']);
      expect(AndroidPreviewState.of(content, version: 15).subText, isNull);
    });

    test('metrics as text, or MetricStyle on Android 17', () {
      const content = LiveUpdateContent(
        title: 't',
        progress: .3,
        metrics: [
          LiveUpdateMetric.decimal(
            'Distance',
            2.45,
            unit: 'km',
            fractionDigits: 1,
          ),
          LiveUpdateMetric.integer('Stops', 2),
        ],
      );
      final s16 = AndroidPreviewState.of(content, version: 16);
      expect(s16.contentText, 'Distance: 2.5 km · Stops: 2');
      expect(s16.progressAt(DateTime(2030)), .3);
      // A paused timer or stopwatch shows its time; a running one is left
      // out.
      expect(
        AndroidPreviewState.of(
          LiveUpdateContent(
            title: 't',
            metrics: [
              const LiveUpdateMetric.pausedTimer(
                'Left',
                Duration(minutes: 12, seconds: 34),
              ),
              const LiveUpdateMetric.pausedStopwatch(
                'Run',
                Duration(hours: 1, minutes: 1, seconds: 1),
              ),
              LiveUpdateMetric.timer('ETA', DateTime(2030)),
            ],
          ),
          version: 16,
        ).contentText,
        'Left: 12:34 · Run: 1:01:01',
      );
      final s17 = AndroidPreviewState.of(content, version: 17);
      expect(s17.metricStyle, isTrue);
      expect(s17.contentText, isNull);
      expect(s17.progressAt(DateTime(2030)), isNull);
      // MetricStyle shows no body either.
      final withBody = AndroidPreviewState.of(
        LiveUpdateContent(
          title: content.title,
          body: 'Body',
          metrics: content.metrics,
        ),
        version: 17,
      );
      expect(withBody.contentText, isNull);
      // With MetricStyle, the caption stays the sub text.
      final withCaption = AndroidPreviewState.of(
        LiveUpdateContent(
          title: content.title,
          body: 'Body',
          caption: 'Caption',
          metrics: content.metrics,
        ),
        version: 17,
      );
      expect(withCaption.contentText, isNull);
      expect(withCaption.subText, 'Caption');
      // Also without a body, where the caption would be the content text.
      final captionOnly = AndroidPreviewState.of(
        LiveUpdateContent(
          title: content.title,
          caption: 'Caption',
          steps: const LiveUpdateSteps(['A', 'B', 'C'], current: 1),
          metrics: content.metrics,
        ),
        version: 17,
      );
      expect(captionOnly.contentText, isNull);
      expect(captionOnly.subText, 'Caption · 2/3 B');
    });

    test('the main notification decides promotion', () {
      const public = LiveUpdatePublicContent(title: 'Order');
      for (final content in [
        const LiveUpdateContent(
          title: 't',
          publicContent: public,
          android: AndroidLiveUpdateOptions(
            customLayout: AndroidCustomLayout('mine'),
          ),
        ),
        const LiveUpdateContent(title: '', publicContent: public),
      ]) {
        expect(
          AndroidPreviewState.of(content, version: 16, hidden: true).promotable,
          isFalse,
        );
      }
    });

    test('when is shown in local time', () {
      final when = DateTime.utc(2026, 12, 8, 9, 5);
      final local = when.toLocal();
      String two(int v) => v.toString().padLeft(2, '0');
      expect(
        AndroidPreviewState.of(
          LiveUpdateContent(
            title: 't',
            android: AndroidLiveUpdateOptions(when: when),
          ),
          version: 16,
        ).headerTime(_now),
        '${two(local.hour)}:${two(local.minute)}',
      );
    });

    test('promotion needs Android 16, liveUpdate mode and a title', () {
      expect(
        AndroidPreviewState.of(
          const LiveUpdateContent(title: 't'),
          version: 16,
        ).promotable,
        isTrue,
      );
      expect(
        AndroidPreviewState.of(
          const LiveUpdateContent(title: 't'),
          version: 15,
        ).promotable,
        isFalse,
      );
      expect(
        AndroidPreviewState.of(
          const LiveUpdateContent(title: ''),
          version: 16,
        ).promotable,
        isFalse,
      );
      expect(
        AndroidPreviewState.of(
          const LiveUpdateContent(
            title: 't',
            android: AndroidLiveUpdateOptions(
              mode: AndroidLiveUpdateMode.ongoing,
            ),
          ),
          version: 16,
        ).promotable,
        isFalse,
      );
    });
  });

  test('iOS shows paused metrics in minutes and seconds', () {
    const m = LiveUpdateMetric.pausedTimer('Left', Duration(minutes: 75));
    expect(metricText(m, _now, minutesSeconds: true), '75:00');
    expect(metricText(m, _now), '1:15:00');
  });

  test('formats timers, durations and metrics', () {
    expect(formatTimer(end: _in15, now: _now), '15:00');
    expect(
      formatTimer(end: _now.subtract(const Duration(seconds: 5)), now: _now),
      '0:00',
    );
    expect(
      formatTimer(
        start: _now.subtract(const Duration(hours: 1, seconds: 3)),
        now: _now,
      ),
      '1:00:03',
    );
    expect(formatDecimal(2.0, 1), '2');
    expect(formatDecimal(2.456, 2), '2.46');
    expect(metricText(const LiveUpdateMetric.text('Gate', 'B12'), _now), 'B12');
    expect(
      metricText(
        const LiveUpdateMetric.pausedTimer('Left', Duration(minutes: 3)),
        _now,
      ),
      '3:00',
    );
  });

  group('widgets', () {
    final content = LiveUpdateContent(
      title: 'Order #1234',
      body: 'On the way',
      progress: .6,
      timer: LiveUpdateTimer.countdown(_in15),
      actions: const [LiveUpdateAction(id: 'cancel', title: 'Cancel')],
      publicContent: const LiveUpdatePublicContent(title: 'Your order'),
      endAt: _now.add(const Duration(hours: 1)),
      endedContent: const LiveUpdateEndedContent(title: 'Delivered'),
      android: const AndroidLiveUpdateOptions(shortCriticalText: '15 min'),
    );

    testWidgets('every surface renders at a narrow width', (tester) async {
      for (final surface in LiveUpdatePreviewSurface.values) {
        await _pump(tester, content, surface, width: 300);
        expect(tester.takeException(), isNull, reason: surface.name);
      }
    });

    testWidgets('the lock screen shows the content and buttons', (
      tester,
    ) async {
      await _pump(tester, content, LiveUpdatePreviewSurface.iosLockScreen);
      expect(find.text('Order #1234'), findsOneWidget);
      expect(find.text('On the way'), findsOneWidget);
      expect(find.text('15:00'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
    });

    testWidgets('hidden sensitive content shows the public content', (
      tester,
    ) async {
      await _pump(
        tester,
        content,
        LiveUpdatePreviewSurface.iosLockScreen,
        hide: true,
      );
      expect(find.text('Your order'), findsOneWidget);
      expect(find.text('On the way'), findsNothing);
      expect(find.text('Cancel'), findsNothing);
    });

    testWidgets('a stale update shows the ended content', (tester) async {
      await _pump(
        tester,
        content,
        LiveUpdatePreviewSurface.iosLockScreen,
        stale: true,
      );
      expect(find.text('Delivered'), findsOneWidget);
      await _pump(
        tester,
        content,
        LiveUpdatePreviewSurface.iosLockScreen,
        stale: true,
        hide: true,
      );
      expect(find.text('Your order'), findsOneWidget);
      expect(find.text('Delivered'), findsNothing);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: LiveUpdatePreview(
            content: content,
            surface: LiveUpdatePreviewSurface.androidNotificationExpanded,
            now: _now.add(const Duration(hours: 2)),
            showDisclaimer: false,
          ),
        ),
      );
      expect(find.text('Delivered'), findsOneWidget);
      expect(find.text('Cancel'), findsNothing);
    });

    testWidgets('Android buttons show only when expanded', (tester) async {
      await _pump(
        tester,
        content,
        LiveUpdatePreviewSurface.androidNotification,
      );
      expect(find.text('Cancel'), findsNothing);
      expect(find.text(' · 15:00'), findsOneWidget);
      await _pump(
        tester,
        content,
        LiveUpdatePreviewSurface.androidNotificationExpanded,
      );
      expect(find.text('Cancel'), findsOneWidget);
    });

    testWidgets('the chip shows the short text, or why there is none', (
      tester,
    ) async {
      await _pump(
        tester,
        content,
        LiveUpdatePreviewSurface.androidStatusBarChip,
      );
      expect(find.text('15 min'), findsOneWidget);
      await _pump(
        tester,
        content,
        LiveUpdatePreviewSurface.androidStatusBarChip,
        android: 15,
      );
      expect(find.textContaining('Not promoted'), findsOneWidget);
    });

    testWidgets('custom layouts are named, not drawn', (tester) async {
      await _pump(
        tester,
        const LiveUpdateContent(
          title: 't',
          ios: IosLiveUpdateOptions(layout: IosLiveUpdateLayout.custom('mine')),
          android: AndroidLiveUpdateOptions(
            customLayout: AndroidCustomLayout('my_layout'),
          ),
        ),
        LiveUpdatePreviewSurface.iosLockScreen,
      );
      expect(find.textContaining('Xcode previews'), findsOneWidget);
      await _pump(
        tester,
        LiveUpdateContent(
          title: 't',
          body: 'b',
          caption: 'c',
          timer: LiveUpdateTimer.countdown(_in15),
          android: const AndroidLiveUpdateOptions(
            customLayout: AndroidCustomLayout('my_layout'),
          ),
        ),
        LiveUpdatePreviewSurface.androidNotification,
      );
      expect(find.textContaining('Android Studio'), findsOneWidget);
      // The layout shows the timer itself, and no sub text.
      expect(find.text('App'), findsOneWidget);
    });

    testWidgets('the disclaimer shows by default and can be hidden', (
      tester,
    ) async {
      await _pump(
        tester,
        content,
        LiveUpdatePreviewSurface.iosIslandCompact,
        disclaimer: true,
      );
      expect(find.textContaining('Approximate preview'), findsOneWidget);
      await _pump(tester, content, LiveUpdatePreviewSurface.iosIslandCompact);
      expect(find.textContaining('Approximate preview'), findsNothing);
    });

    testWidgets('every surface fits 200 logical pixels', (tester) async {
      final long = LiveUpdateContent(
        title: 'A very long title that cannot fit on one line at all 😀',
        body: 'A long body ' * 8,
        metrics: [
          LiveUpdateMetric.text('Gate', 'A very long gate name ' * 4),
          const LiveUpdateMetric.integer('Steps', 123456789),
        ],
        timer: LiveUpdateTimer.countdown(_in15),
        actions: const [
          LiveUpdateAction(id: 'a', title: 'First action'),
          LiveUpdateAction(id: 'b', title: 'Second action'),
        ],
        ios: const IosLiveUpdateOptions(secondaryRow: IosLiveUpdateRow.metrics),
        android: const AndroidLiveUpdateOptions(
          shortCriticalText: 'A long short text',
        ),
      );
      final layouts = [
        long,
        LiveUpdateContent(
          title: long.title,
          timer: LiveUpdateTimer.countdown(_in15),
          ios: IosLiveUpdateOptions(
            layout: IosLiveUpdateLayout.timer,
            expandedLeading: IosIslandContent.timer,
            lockScreenTrailing: IosIslandContent.timer,
          ),
        ),
        LiveUpdateContent(
          title: long.title,
          metrics: long.metrics,
          ios: const IosLiveUpdateOptions(layout: IosLiveUpdateLayout.metrics),
        ),
        LiveUpdateContent(
          title: long.title,
          steps: LiveUpdateSteps([
            for (var i = 0; i < 6; i++) 'A long step name $i',
          ], current: 2),
          ios: const IosLiveUpdateOptions(layout: IosLiveUpdateLayout.stepper),
        ),
        const LiveUpdateContent(
          title: 'Trip',
          progress: .4,
          journey: LiveUpdateJourney(
            from: 'A very long departure station name',
            to: 'A very long arrival station name',
          ),
          ios: IosLiveUpdateOptions(layout: IosLiveUpdateLayout.journey),
          android: AndroidLiveUpdateOptions(
            progressSegments: [
              AndroidProgressSegment(3),
              AndroidProgressSegment(1),
            ],
            progressPoints: [AndroidProgressPoint(.75)],
          ),
        ),
      ];
      for (final (i, c) in layouts.indexed) {
        for (final android in [15, 16, 17]) {
          for (final surface in LiveUpdatePreviewSurface.values) {
            await _pump(tester, c, surface, width: 200, android: android);
            expect(
              tester.takeException(),
              isNull,
              reason: '$i ${surface.name} $android',
            );
          }
        }
      }
    });

    testWidgets('works where intrinsic sizes are asked for', (tester) async {
      for (final surface in LiveUpdatePreviewSurface.values) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Center(
              child: IntrinsicWidth(
                child: IntrinsicHeight(
                  child: LiveUpdatePreview(
                    content: content,
                    surface: surface,
                    now: _now,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: surface.name);
      }
    });

    testWidgets('intrinsic heights are measured at the shown width', (
      tester,
    ) async {
      final long = LiveUpdateContent(
        title: 'Order',
        body: 'A long body that wraps over several lines. ' * 6,
      );
      for (final surface in [
        LiveUpdatePreviewSurface.androidNotificationExpanded,
        LiveUpdatePreviewSurface.iosIslandExpanded,
      ]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 800,
                child: IntrinsicHeight(
                  child: LiveUpdatePreview(
                    content: long,
                    surface: surface,
                    now: _now,
                    showDisclaimer: false,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull, reason: surface.name);
      }
    });

    testWidgets('the expanded island body has no line limit', (tester) async {
      final body = 'A long body that wraps over several lines. ' * 6;
      await _pump(
        tester,
        LiveUpdateContent(title: 'Order', body: body),
        LiveUpdatePreviewSurface.iosIslandExpanded,
      );
      expect(tester.getSize(find.text(body)).height, greaterThan(40));
    });

    testWidgets('bodyMaxLines limits the expanded island body', (tester) async {
      final body = 'A long body that wraps over several lines. ' * 6;
      Future<double> height(int? lines) async {
        await _pump(
          tester,
          LiveUpdateContent(
            title: 'Order',
            body: body,
            ios: IosLiveUpdateOptions(bodyMaxLines: lines),
          ),
          LiveUpdatePreviewSurface.iosIslandExpanded,
        );
        return tester.getSize(find.text(body)).height;
      }

      final one = await height(1);
      final three = await height(3);
      final all = await height(null);
      expect(three, greaterThan(one * 2.5));
      expect(all, greaterThan(three));
    });

    testWidgets('buttons keep the island body with a caption or progress bar '
        'to one line', (tester) async {
      final body = 'A long body that wraps over several lines. ' * 6;
      Future<double> height({
        String? caption,
        double? progress,
        int? lines,
        IosIslandContent? trailing,
        bool button = true,
      }) async {
        await _pump(
          tester,
          LiveUpdateContent(
            title: 'Order',
            body: body,
            caption: caption,
            progress: progress,
            actions: [
              if (button) const LiveUpdateAction(id: 'call', title: 'Call'),
            ],
            ios: IosLiveUpdateOptions(
              bodyMaxLines: lines,
              expandedTrailing: trailing,
            ),
          ),
          LiveUpdatePreviewSurface.iosIslandExpanded,
        );
        return tester.getSize(find.text(body)).height;
      }

      final one = await height(lines: 1);
      expect(await height(caption: 'Caption'), one);
      expect(await height(progress: .5), one);
      expect(await height(), greaterThan(one));
      expect(await height(caption: 'Caption', button: false), greaterThan(one));
      expect(await height(caption: 'Caption', lines: 2), greaterThan(one));
      // The progress ring at the side takes no room below the body.
      expect(
        await height(progress: .5, trailing: IosIslandContent.progress),
        greaterThan(one),
      );
    });

    testWidgets('a caption on the side leaves the island body unlimited', (
      tester,
    ) async {
      final body = 'A long body that wraps over several lines. ' * 6;
      Future<double> height(IosLiveUpdateOptions? ios) async {
        await _pump(
          tester,
          LiveUpdateContent(
            title: 'Order',
            body: body,
            caption: 'Caption',
            ios: ios,
          ),
          LiveUpdatePreviewSurface.iosIslandExpanded,
        );
        return tester.getSize(find.text(body)).height;
      }

      final below = await height(null);
      final side = await height(
        const IosLiveUpdateOptions(expandedTrailing: IosIslandContent.caption),
      );
      expect(side, greaterThan(below * 1.4));
    });

    testWidgets('a progress ring on either side drops the island bar', (
      tester,
    ) async {
      final bar = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_LinearProgress',
      );
      Future<void> pump(IosLiveUpdateOptions? ios) => _pump(
        tester,
        LiveUpdateContent(title: 'Order', progress: .5, ios: ios),
        LiveUpdatePreviewSurface.iosIslandExpanded,
      );
      await pump(null);
      expect(find.text('50%'), findsOneWidget);
      expect(bar, findsOneWidget);
      await pump(
        const IosLiveUpdateOptions(expandedLeading: IosIslandContent.progress),
      );
      expect(bar, findsNothing);
      await pump(
        const IosLiveUpdateOptions(expandedTrailing: IosIslandContent.progress),
      );
      expect(bar, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('notes stay narrow in a row', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                LiveUpdatePreview(
                  content: const LiveUpdateContent(title: 't'),
                  surface: LiveUpdatePreviewSurface.androidStatusBarChip,
                  androidVersion: 15,
                  now: _now,
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.textContaining('Not promoted')).width,
        lessThanOrEqualTo(400),
      );
    });

    testWidgets('the caption and the detail follow the body', (tester) async {
      await _pump(
        tester,
        const LiveUpdateContent(
          title: 'Order',
          body: 'Body',
          caption: 'Caption',
          progress: .5,
          journey: LiveUpdateJourney(from: 'A', to: 'B'),
        ),
        LiveUpdatePreviewSurface.androidNotification,
      );
      // Below the title, as on iOS; the header keeps only the app name.
      expect(find.text('App'), findsOneWidget);
      expect(find.text('Body · Caption · A → B'), findsOneWidget);
      expect(
        tester.getRect(find.text('Body · Caption · A → B')).top,
        greaterThanOrEqualTo(tester.getRect(find.text('Order')).bottom),
      );
    });

    testWidgets('with MetricStyle the sub text is in the header', (
      tester,
    ) async {
      await _pump(
        tester,
        const LiveUpdateContent(
          title: 'Order',
          body: 'Body',
          caption: 'Caption',
          metrics: [LiveUpdateMetric.integer('Stops', 2)],
        ),
        LiveUpdatePreviewSurface.androidNotification,
        android: 17,
      );
      // Android 17 shows it in the title line, above the metrics.
      expect(find.text('App · Caption'), findsOneWidget);
    });

    testWidgets('a long sub text is cut, not the header time', (tester) async {
      await _pump(
        tester,
        LiveUpdateContent(
          title: 'Order',
          body: 'Body',
          caption: 'C' * 80,
          metrics: const [LiveUpdateMetric.integer('Stops', 2)],
          journey: LiveUpdateJourney(from: 'A' * 60, to: 'B' * 60),
          timer: LiveUpdateTimer.countdown(
            DateTime.now().add(const Duration(minutes: 15)),
          ),
        ),
        LiveUpdatePreviewSurface.androidNotification,
        android: 17,
      );
      final time = find.textContaining(RegExp(r'^ · \d'));
      expect(time, findsOneWidget);
      expect(
        tester.getRect(time).right,
        lessThanOrEqualTo(tester.getRect(find.byType(LiveUpdatePreview)).right),
      );
    });

    testWidgets('short items leave the rest to the title and the bar', (
      tester,
    ) async {
      // The destination sits at the trailing edge.
      await _pump(
        tester,
        const LiveUpdateContent(
          title: 'Trip',
          journey: LiveUpdateJourney(from: 'AB', to: 'CD'),
          ios: IosLiveUpdateOptions(layout: IosLiveUpdateLayout.journey),
        ),
        LiveUpdatePreviewSurface.iosLockScreen,
        width: 370,
      );
      final row = tester.getRect(find.byType(LiveUpdatePreview));
      expect(
        tester.getRect(find.text('CD')).right,
        greaterThan(row.right - 40),
      );
      // A trailing timer sits at the trailing edge.
      for (final rtl in [false, true]) {
        await tester.pumpWidget(
          Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 370,
                child: LiveUpdatePreview(
                  content: LiveUpdateContent(
                    title: 'Bus',
                    timer: LiveUpdateTimer.countdown(_in15),
                  ),
                  surface: LiveUpdatePreviewSurface.iosLockScreen,
                  now: _now,
                  showDisclaimer: false,
                ),
              ),
            ),
          ),
        );
        final card = tester.getRect(find.byType(LiveUpdatePreview));
        final timer = tester.getRect(find.text('15:00'));
        rtl
            ? expect(timer.left, lessThan(card.left + 40))
            : expect(timer.right, greaterThan(card.right - 40));
      }
      // A short title leaves the trailing caption whole.
      const caption = 'Platform 4';
      await _pump(
        tester,
        const LiveUpdateContent(
          title: 'Bus',
          caption: caption,
          ios: IosLiveUpdateOptions(
            lockScreenTrailing: IosIslandContent.caption,
          ),
        ),
        LiveUpdatePreviewSurface.iosLockScreen,
        width: 370,
      );
      final text = tester.widget<Text>(find.text(caption));
      final painter = TextPainter(
        text: TextSpan(text: caption, style: text.style),
        textDirection: TextDirection.ltr,
      )..layout();
      expect(
        tester.getSize(find.text(caption)).width,
        greaterThanOrEqualTo(painter.width - .5),
      );
      painter.dispose();
    });

    testWidgets('a long timer fits at a large text scale', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(3)),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 320,
                child: LiveUpdatePreview(
                  content: LiveUpdateContent(
                    title: 'Run',
                    timer: LiveUpdateTimer.stopwatch(
                      _now.subtract(const Duration(hours: 3)),
                    ),
                  ),
                  surface: LiveUpdatePreviewSurface.iosLockScreen,
                  now: _now,
                ),
              ),
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the disclaimer wraps in a row', (tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                LiveUpdatePreview(
                  content: const LiveUpdateContent(title: 't'),
                  surface: LiveUpdatePreviewSurface.iosIslandMinimal,
                  now: _now,
                ),
              ],
            ),
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Android 17 chip shows the critical metric', (
      tester,
    ) async {
      await _pump(
        tester,
        const LiveUpdateContent(
          title: 'Run',
          metrics: [
            LiveUpdateMetric.integer('Steps', 1200),
            LiveUpdateMetric.decimal('Distance', 2.4, unit: 'km'),
          ],
          criticalMetric: 1,
        ),
        LiveUpdatePreviewSurface.androidStatusBarChip,
        android: 17,
      );
      expect(find.text('2.4 km'), findsOneWidget);
    });

    testWidgets('steps and file images fit 100 logical pixels', (tester) async {
      final c = LiveUpdateContent(
        title: 'Order',
        image: const LiveUpdateImage.file('/tmp/none.png'),
        steps: LiveUpdateSteps([
          for (var i = 0; i < 9; i++) 'Step $i',
        ], current: 4),
        ios: const IosLiveUpdateOptions(layout: IosLiveUpdateLayout.stepper),
      );
      for (final surface in LiveUpdatePreviewSurface.values) {
        await _pump(tester, c, surface, width: 100);
        expect(tester.takeException(), isNull, reason: surface.name);
      }
      await _pump(
        tester,
        LiveUpdateContent(
          title: 'Order',
          steps: c.steps,
          ios: const IosLiveUpdateOptions(
            secondaryRow: IosLiveUpdateRow.stepper,
          ),
        ),
        LiveUpdatePreviewSurface.iosLockScreen,
        width: 100,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the Android header shows when without a timer', (
      tester,
    ) async {
      await _pump(
        tester,
        LiveUpdateContent(
          title: 'Meeting',
          android: AndroidLiveUpdateOptions(when: DateTime(2026, 12, 8, 9, 5)),
        ),
        LiveUpdatePreviewSurface.androidNotification,
      );
      expect(find.text(' · 09:05'), findsOneWidget);
      await _pump(
        tester,
        LiveUpdateContent(
          title: 'Call',
          android: AndroidLiveUpdateOptions(
            when: _now.subtract(const Duration(minutes: 2)),
            showChronometer: true,
          ),
        ),
        LiveUpdatePreviewSurface.androidStatusBarChip,
      );
      expect(find.text('2:00'), findsOneWidget);
      await _pump(
        tester,
        const LiveUpdateContent(
          title: 'Call',
          android: AndroidLiveUpdateOptions(showChronometer: true),
        ),
        LiveUpdatePreviewSurface.androidNotification,
      );
      expect(find.text(' · 0:00'), findsOneWidget);
    });

    testWidgets('Android stale content without ended content keeps buttons', (
      tester,
    ) async {
      final c = LiveUpdateContent(
        title: 'Order',
        actions: const [LiveUpdateAction(id: 'a', title: 'Track')],
        endAt: _in15,
      );
      await _pump(
        tester,
        c,
        LiveUpdatePreviewSurface.androidNotificationExpanded,
        stale: true,
      );
      expect(find.text('Track'), findsOneWidget);
    });

    testWidgets('removeAtEnd removes the stale Android notification', (
      tester,
    ) async {
      final c = LiveUpdateContent(
        title: 'Order',
        endAt: _in15,
        android: const AndroidLiveUpdateOptions(removeAtEnd: true),
      );
      await _pump(
        tester,
        c,
        LiveUpdatePreviewSurface.androidNotification,
        stale: true,
      );
      expect(find.textContaining('removeAtEnd'), findsOneWidget);
      expect(find.text('Order'), findsNothing);
      await _pump(
        tester,
        c,
        LiveUpdatePreviewSurface.androidStatusBarChip,
        stale: true,
      );
      expect(find.textContaining('No status bar chip'), findsOneWidget);
    });

    testWidgets('secret and hidden Android notifications', (tester) async {
      await _pump(
        tester,
        const LiveUpdateContent(
          title: 'Order',
          android: AndroidLiveUpdateOptions(
            lockScreenVisibility: AndroidLockScreenVisibility.secret,
          ),
        ),
        LiveUpdatePreviewSurface.androidNotification,
        hide: true,
      );
      expect(find.textContaining('Not shown on the lock screen'), findsOne);
      await _pump(
        tester,
        const LiveUpdateContent(
          title: 'Order',
          body: 'Private',
          actions: [LiveUpdateAction(id: 'a', title: 'Track')],
        ),
        LiveUpdatePreviewSurface.androidNotificationExpanded,
        hide: true,
      );
      expect(find.text('Contents hidden'), findsOneWidget);
      expect(find.text('Order'), findsNothing);
      expect(find.text('Track'), findsNothing);
      await _pump(
        tester,
        const LiveUpdateContent(
          title: 'Order',
          android: AndroidLiveUpdateOptions(shortCriticalText: '5 min'),
        ),
        LiveUpdatePreviewSurface.androidStatusBarChip,
        hide: true,
      );
      expect(find.text('5 min'), findsNothing);
    });

    testWidgets('the ended Android notification has no chip', (tester) async {
      await _pump(
        tester,
        content,
        LiveUpdatePreviewSurface.androidStatusBarChip,
        stale: true,
      );
      expect(find.text('15 min'), findsNothing);
      expect(find.textContaining('No status bar chip'), findsOneWidget);
    });

    testWidgets('staleDate makes only iOS stale', (tester) async {
      final c = LiveUpdateContent(
        title: 'Live',
        endedContent: const LiveUpdateEndedContent(title: 'Over'),
        ios: IosLiveUpdateOptions(
          staleDate: _now.subtract(const Duration(minutes: 1)),
        ),
      );
      await _pump(tester, c, LiveUpdatePreviewSurface.iosLockScreen);
      expect(find.text('Over'), findsOneWidget);
      await _pump(tester, c, LiveUpdatePreviewSurface.androidNotification);
      expect(find.text('Live'), findsOneWidget);
      expect(find.text('Over'), findsNothing);
    });

    testWidgets('iOS buttons take the button colors', (tester) async {
      Color? text() => tester.widget<Text>(find.text('Track')).style?.color;
      Color? fill() =>
          (tester
                      .widget<Container>(
                        find
                            .ancestor(
                              of: find.text('Track'),
                              matching: find.byType(Container),
                            )
                            .first,
                      )
                      .decoration!
                  as BoxDecoration)
              .color;
      const surfaces = [
        LiveUpdatePreviewSurface.iosLockScreen,
        LiveUpdatePreviewSurface.iosIslandExpanded,
      ];
      const accent = Color(0xFF3949AB);
      const red = Color(0xFFD32F2F);
      const yellow = Color(0xFFFFEB3B);
      const actions = [LiveUpdateAction(id: 'a', title: 'Track')];
      for (final surface in surfaces) {
        // Without them, the light fill of the accent.
        await _pump(
          tester,
          const LiveUpdateContent(
            title: 'Order',
            actions: actions,
            ios: IosLiveUpdateOptions(color: accent),
          ),
          surface,
        );
        expect(text(), accent, reason: surface.name);
        expect(fill(), accent.withValues(alpha: .18), reason: surface.name);
        // A background alone: filled, with white text.
        await _pump(
          tester,
          const LiveUpdateContent(
            title: 'Order',
            actions: actions,
            ios: IosLiveUpdateOptions(
              color: accent,
              buttonBackgroundColor: red,
            ),
          ),
          surface,
        );
        expect(text(), const Color(0xFFFFFFFF), reason: surface.name);
        expect(fill(), red, reason: surface.name);
        // A foreground alone keeps the light fill of the accent.
        await _pump(
          tester,
          const LiveUpdateContent(
            title: 'Order',
            actions: actions,
            ios: IosLiveUpdateOptions(
              color: accent,
              buttonForegroundColor: yellow,
            ),
          ),
          surface,
        );
        expect(text(), yellow, reason: surface.name);
        expect(fill(), accent.withValues(alpha: .18), reason: surface.name);
        // Both.
        await _pump(
          tester,
          const LiveUpdateContent(
            title: 'Order',
            actions: actions,
            ios: IosLiveUpdateOptions(
              buttonBackgroundColor: red,
              buttonForegroundColor: yellow,
            ),
          ),
          surface,
        );
        expect(text(), yellow, reason: surface.name);
        expect(fill(), red, reason: surface.name);
      }
    });

    testWidgets('iOS buttons take the button border', (tester) async {
      Border? border() =>
          (tester
                          .widget<Container>(
                            find
                                .ancestor(
                                  of: find.text('Track'),
                                  matching: find.byType(Container),
                                )
                                .first,
                          )
                          .decoration!
                      as BoxDecoration)
                  .border
              as Border?;
      const surfaces = [
        LiveUpdatePreviewSurface.iosLockScreen,
        LiveUpdatePreviewSurface.iosIslandExpanded,
      ];
      const red = Color(0xFFD32F2F);
      const actions = [LiveUpdateAction(id: 'a', title: 'Track')];
      for (final surface in surfaces) {
        // Without a border color, none (the width alone does nothing).
        await _pump(
          tester,
          const LiveUpdateContent(
            title: 'Order',
            actions: actions,
            ios: IosLiveUpdateOptions(buttonBorderWidth: 3),
          ),
          surface,
        );
        expect(border(), isNull, reason: surface.name);
        // A color: 1 point by default.
        await _pump(
          tester,
          const LiveUpdateContent(
            title: 'Order',
            actions: actions,
            ios: IosLiveUpdateOptions(buttonBorderColor: red),
          ),
          surface,
        );
        expect(
          border(),
          Border.all(color: red, width: 1),
          reason: surface.name,
        );
        // A width, clamped to 0.5–4.
        await _pump(
          tester,
          const LiveUpdateContent(
            title: 'Order',
            actions: actions,
            ios: IosLiveUpdateOptions(
              buttonBorderColor: red,
              buttonBorderWidth: 10,
            ),
          ),
          surface,
        );
        expect(
          border(),
          Border.all(color: red, width: 4),
          reason: surface.name,
        );
        // A fully transparent fill: the text takes the border color.
        await _pump(
          tester,
          const LiveUpdateContent(
            title: 'Order',
            actions: actions,
            ios: IosLiveUpdateOptions(
              buttonBackgroundColor: Color(0x00000000),
              buttonBorderColor: red,
            ),
          ),
          surface,
        );
        expect(
          tester.widget<Text>(find.text('Track')).style?.color,
          red,
          reason: surface.name,
        );
      }
    });

    testWidgets('imageShape cuts the image and picture icons to a circle', (
      tester,
    ) async {
      const image = LiveUpdateImage.file('/tmp/none.png');
      final round = LiveUpdateContent(
        title: 'Alex',
        image: image,
        imageShape: LiveUpdateImageShape.circle,
      );
      const surfaces = [
        LiveUpdatePreviewSurface.iosLockScreen,
        LiveUpdatePreviewSurface.iosIslandCompact,
        LiveUpdatePreviewSurface.androidNotification,
      ];
      for (final surface in surfaces) {
        await _pump(tester, round, surface);
        expect(find.byType(ClipOval), findsOneWidget, reason: surface.name);
        await _pump(tester, round.copyWith(imageShape: .standard), surface);
        expect(find.byType(ClipOval), findsNothing, reason: surface.name);
      }
      // A Flutter asset icon is a picture on iOS; Android cuts only the
      // large icon (the image), never the small icon.
      final icon = LiveUpdateContent(
        title: 'Alex',
        icon: const LiveUpdateIcon.asset('assets/none.png'),
        imageShape: LiveUpdateImageShape.circle,
      );
      await _pump(tester, icon, LiveUpdatePreviewSurface.iosLockScreen);
      expect(find.byType(ClipOval), findsOneWidget);
      await _pump(tester, icon, LiveUpdatePreviewSurface.iosIslandMinimal);
      expect(find.byType(ClipOval), findsOneWidget);
      await _pump(tester, icon, LiveUpdatePreviewSurface.androidNotification);
      expect(find.byType(ClipOval), findsNothing);
      // The ended content keeps the shape.
      final ended = LiveUpdateContent(
        title: 'Alex',
        endAt: _now.subtract(const Duration(minutes: 1)),
        endedContent: const LiveUpdateEndedContent(title: 'Over', image: image),
        imageShape: LiveUpdateImageShape.circle,
      );
      for (final surface in [
        LiveUpdatePreviewSurface.iosLockScreen,
        LiveUpdatePreviewSurface.androidNotificationExpanded,
      ]) {
        await _pump(tester, ended, surface, stale: true);
        expect(find.text('Over'), findsOneWidget, reason: surface.name);
        expect(find.byType(ClipOval), findsOneWidget, reason: surface.name);
      }
    });

    testWidgets('pictures are scaled to maxDimension and loaded over https', (
      tester,
    ) async {
      Iterable<ImageProvider> providers() =>
          tester.widgetList<Image>(find.byType(Image)).map((i) => i.image);
      final bytes = Uint8List.fromList(List.filled(8, 0));
      await _pump(
        tester,
        LiveUpdateContent(
          title: 'Alex',
          image: LiveUpdateImage.memory(bytes, maxDimension: 64),
        ),
        LiveUpdatePreviewSurface.iosLockScreen,
      );
      final resize = providers().single as ResizeImage;
      expect(resize.width, 64);
      expect(resize.height, 64);
      expect(resize.policy, ResizeImagePolicy.fit);
      expect(resize.imageProvider, isA<MemoryImage>());

      // Only https, as the plugin downloads: other URLs are a placeholder.
      await _pump(
        tester,
        LiveUpdateContent(
          title: 'Alex',
          image: LiveUpdateImage.network(Uri.parse('http://example.com/a.png')),
        ),
        LiveUpdatePreviewSurface.iosLockScreen,
      );
      expect(providers(), isEmpty);
      await _pump(
        tester,
        LiveUpdateContent(
          title: 'Alex',
          image: LiveUpdateImage.network(
            Uri.parse('https://example.com/a.png'),
          ),
        ),
        LiveUpdatePreviewSurface.iosLockScreen,
      );
      final network = providers().single as ResizeImage;
      expect(network.imageProvider, isA<NetworkImage>());
      expect(network.width, 256);
    });

    testWidgets('the gallery shows every surface once with one disclaimer', (
      tester,
    ) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: SingleChildScrollView(
            child: LiveUpdatePreviewGallery(content: content, now: _now),
          ),
        ),
      );
      expect(find.byType(LiveUpdatePreview), findsNWidgets(7));
      expect(find.textContaining('Approximate preview'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
