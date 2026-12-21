import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/src/content_check.dart'
    show androidMetricStyleIndexes, estimatedIosPayloadBytes, iosPayloadLimit;

List<LiveUpdateIssueCode> _codes(LiveUpdateContent c, {bool remote = false}) =>
    [for (final i in c.check(remote: remote)) i.code];

LiveUpdateIssue _only(LiveUpdateContent c, LiveUpdateIssueCode code) =>
    c.check().singleWhere((i) => i.code == code);

final _soon = DateTime.now().add(const Duration(hours: 1));

void main() {
  const ios = {TargetPlatform.iOS};
  const android = {TargetPlatform.android};
  const both = {TargetPlatform.iOS, TargetPlatform.android};

  test('plain content has no issues', () {
    expect(const LiveUpdateContent(title: 'Order').check(), isEmpty);
    expect(
      LiveUpdateContent(
        title: 'Order #1234',
        body: 'On the way',
        progress: .5,
        timer: LiveUpdateTimer.countdown(_soon),
        metrics: const [LiveUpdateMetric.integer('Stops', 2)],
        criticalMetric: 0,
        steps: const LiveUpdateSteps(['A', 'B', 'C'], current: 2),
        journey: const LiveUpdateJourney(from: 'Shop', to: 'Home'),
        endAt: _soon,
        endedContent: const LiveUpdateEndedContent(title: 'Delivered'),
        ios: const IosLiveUpdateOptions(
          layout: IosLiveUpdateLayout.stepper,
          compactTrailing: IosIslandContent.timer,
        ),
      ).check(remote: true),
      isEmpty,
    );
  });

  group('iOS layout data', () {
    for (final (layout, needs) in [
      (IosLiveUpdateLayout.timer, 'timer'),
      (IosLiveUpdateLayout.metrics, 'metrics'),
      (IosLiveUpdateLayout.stepper, 'steps'),
      (IosLiveUpdateLayout.journey, 'journey'),
    ]) {
      test('${layout.value} without $needs falls back to standard', () {
        final issue = _only(
          LiveUpdateContent(
            title: 'T',
            ios: IosLiveUpdateOptions(layout: layout),
          ),
          LiveUpdateIssueCode.layoutDataMissing,
        );
        expect(issue.platforms, ios);
        expect(issue.severity, LiveUpdateIssueSeverity.warning);
        expect(issue.message, contains(needs));
        expect(issue.message, contains('standard layout'));
      });
    }

    test('stepper with no labels falls back too', () {
      expect(
        _codes(
          const LiveUpdateContent(
            title: 'T',
            steps: LiveUpdateSteps([], current: 0),
            ios: IosLiveUpdateOptions(layout: IosLiveUpdateLayout.stepper),
          ),
        ),
        [LiveUpdateIssueCode.layoutDataMissing],
      );
    });

    test('standard and custom layouts need no data', () {
      for (final layout in [
        IosLiveUpdateLayout.standard,
        const IosLiveUpdateLayout.custom('delivery'),
      ]) {
        expect(
          LiveUpdateContent(
            title: 'T',
            ios: IosLiveUpdateOptions(layout: layout),
          ).check(),
          isEmpty,
        );
      }
    });
  });

  test('Dynamic Island choices without data show their fallback', () {
    final issues = const LiveUpdateContent(
      title: 'T',
      extra: {'gate': 'B12'},
      ios: IosLiveUpdateOptions(
        compactLeading: IosIslandContent.extra('seat'),
        compactTrailing: IosIslandContent.progress,
        minimal: IosIslandContent.timer,
      ),
    ).check();
    expect(issues.map((i) => i.code).toSet(), {
      LiveUpdateIssueCode.islandContentMissing,
    });
    expect(issues, hasLength(3));
    expect(issues.every((i) => i.platforms.length == 1), isTrue);
    expect(issues[0].message, contains('"seat"'));
    // Present data is fine.
    expect(
      const LiveUpdateContent(
        title: 'T',
        body: 'B',
        extra: {'seat': '12A'},
        ios: IosLiveUpdateOptions(
          compactLeading: IosIslandContent.extra('seat'),
          compactTrailing: IosIslandContent.body,
          minimal: IosIslandContent.icon,
        ),
      ).check(),
      isEmpty,
    );
    // A countdown with a start fills the progress over its time.
    final end = DateTime(2030, 1, 1, 10);
    LiveUpdateContent timed(DateTime start) => LiveUpdateContent(
      title: 'T',
      timer: LiveUpdateTimer.countdown(end, start: start),
      ios: const IosLiveUpdateOptions(
        compactTrailing: IosIslandContent.progress,
      ),
    );
    expect(timed(DateTime(2030, 1, 1, 9)).check(), isEmpty);
    expect(timed(end).check().map((i) => i.code), [
      LiveUpdateIssueCode.islandContentMissing,
    ]);
  });

  test('new small areas: missing data, caption and unused choices', () {
    final issues = const LiveUpdateContent(
      title: 'T',
      ios: IosLiveUpdateOptions(
        expandedLeading: IosIslandContent.extra('gate'),
        expandedTrailing: IosIslandContent.caption,
        lockScreenTrailing: IosIslandContent.timer,
      ),
    ).check();
    expect(issues, hasLength(3));
    expect(
      issues.every((i) => i.code == LiveUpdateIssueCode.islandContentMissing),
      isTrue,
    );
    expect(issues[0].message, contains('expandedLeading'));
    expect(issues[0].message, contains('no extra value "gate"'));
    expect(issues[1].message, contains('no caption'));
    expect(issues[2].message, contains('Lock Screen'));
    // The same choice on both sides of the expanded island.
    expect(
      const LiveUpdateContent(
        title: 'T',
        caption: 'C',
        ios: IosLiveUpdateOptions(
          expandedLeading: IosIslandContent.caption,
          expandedTrailing: IosIslandContent.caption,
        ),
      ).check().single.message,
      contains('both sides'),
    );
    // Not when neither side shows it.
    for (final choice in [IosIslandContent.title, IosIslandContent.caption]) {
      expect(
        LiveUpdateContent(
          title: 'T',
          ios: IosLiveUpdateOptions(
            expandedLeading: choice,
            expandedTrailing: choice,
          ),
        ).check().map((i) => i.message),
        everyElement(isNot(contains('both sides'))),
      );
    }
    // The title is not used next to the expanded island's center.
    for (final ios in const [
      IosLiveUpdateOptions(expandedLeading: IosIslandContent.title),
      IosLiveUpdateOptions(expandedTrailing: IosIslandContent.title),
    ]) {
      expect(
        LiveUpdateContent(title: 'T', ios: ios).check().single.message,
        contains('already shows'),
      );
    }
    // Title and progress are not used next to the title.
    for (final choice in [IosIslandContent.title, IosIslandContent.progress]) {
      expect(
        LiveUpdateContent(
          title: 'T',
          progress: .5,
          ios: IosLiveUpdateOptions(lockScreenTrailing: choice),
        ).check().single.message,
        contains('already shows'),
      );
    }
    // Present data is fine; an empty caption is no caption.
    expect(
      const LiveUpdateContent(
        title: 'T',
        caption: 'C',
        progress: .5,
        ios: IosLiveUpdateOptions(
          compactTrailing: IosIslandContent.caption,
          expandedLeading: IosIslandContent.icon,
          expandedTrailing: IosIslandContent.progress,
          lockScreenTrailing: IosIslandContent.caption,
        ),
      ).check(),
      isEmpty,
    );
    expect(
      _codes(
        const LiveUpdateContent(
          title: 'T',
          caption: '',
          ios: IosLiveUpdateOptions(minimal: IosIslandContent.caption),
        ),
      ),
      [LiveUpdateIssueCode.islandContentMissing],
    );
  });

  test('lockScreenTrailing is used only by the standard layout', () {
    final timer = _only(
      LiveUpdateContent(
        title: 'T',
        caption: 'C',
        timer: LiveUpdateTimer.countdown(_soon),
        ios: const IosLiveUpdateOptions(
          layout: IosLiveUpdateLayout.timer,
          lockScreenTrailing: IosIslandContent.caption,
        ),
      ),
      LiveUpdateIssueCode.islandContentMissing,
    );
    expect(timer.severity, LiveUpdateIssueSeverity.info);
    expect(timer.platforms, ios);
    expect(timer.message, contains('layout shown is timer'));
    // A layout that falls back to the standard one uses it.
    expect(
      _codes(
        const LiveUpdateContent(
          title: 'T',
          caption: 'C',
          ios: IosLiveUpdateOptions(
            layout: IosLiveUpdateLayout.metrics,
            lockScreenTrailing: IosIslandContent.caption,
          ),
        ),
      ),
      [LiveUpdateIssueCode.layoutDataMissing],
    );
    // Reported also with publicContent: the full view is the timer layout.
    expect(
      _only(
        LiveUpdateContent(
          title: 'T',
          caption: 'C',
          timer: LiveUpdateTimer.countdown(_soon),
          publicContent: const LiveUpdatePublicContent(title: 'P'),
          ios: const IosLiveUpdateOptions(
            layout: IosLiveUpdateLayout.timer,
            lockScreenTrailing: IosIslandContent.caption,
          ),
        ),
        LiveUpdateIssueCode.islandContentMissing,
      ).message,
      contains('publicContent'),
    );
    // A layout of your own may read the choice.
    expect(
      const LiveUpdateContent(
        title: 'T',
        caption: 'C',
        ios: IosLiveUpdateOptions(
          layout: IosLiveUpdateLayout.custom('mine'),
          lockScreenTrailing: IosIslandContent.caption,
        ),
      ).check(),
      isEmpty,
    );
  });

  test('every layout fallback that leaves a choice out is reported', () {
    // The fallbacks listed in doc/layouts.md ("Fallbacks"): each choice that is
    // not shown as chosen gets an issue.
    final cases = <String, (LiveUpdateContent, LiveUpdateIssueCode)>{
      'a layout without its data shows the standard one': (
        const LiveUpdateContent(
          title: 'T',
          ios: IosLiveUpdateOptions(layout: IosLiveUpdateLayout.journey),
        ),
        LiveUpdateIssueCode.layoutDataMissing,
      ),
      'a secondary row without its data': (
        const LiveUpdateContent(
          title: 'T',
          ios: IosLiveUpdateOptions(secondaryRow: IosLiveUpdateRow.stepper),
        ),
        LiveUpdateIssueCode.secondaryRowNotShown,
      ),
      'a secondary row with a layout other than standard or timer': (
        const LiveUpdateContent(
          title: 'T',
          metrics: [LiveUpdateMetric.integer('Stops', 2)],
          ios: IosLiveUpdateOptions(
            layout: IosLiveUpdateLayout.metrics,
            secondaryRow: IosLiveUpdateRow.metrics,
          ),
        ),
        LiveUpdateIssueCode.secondaryRowNotShown,
      ),
      for (final (name, ios) in const [
        ('compactLeading', IosLiveUpdateOptions(compactLeading: _timer)),
        ('compactTrailing', IosLiveUpdateOptions(compactTrailing: _timer)),
        ('minimal', IosLiveUpdateOptions(minimal: _timer)),
        ('expandedLeading', IosLiveUpdateOptions(expandedLeading: _timer)),
        ('expandedTrailing', IosLiveUpdateOptions(expandedTrailing: _timer)),
        (
          'lockScreenTrailing',
          IosLiveUpdateOptions(lockScreenTrailing: _timer),
        ),
      ])
        '$name without its data shows the default': (
          LiveUpdateContent(title: 'T', ios: ios),
          LiveUpdateIssueCode.islandContentMissing,
        ),
      'expandedLeading ignores the title': (
        const LiveUpdateContent(
          title: 'T',
          ios: IosLiveUpdateOptions(expandedLeading: IosIslandContent.title),
        ),
        LiveUpdateIssueCode.islandContentMissing,
      ),
      'expandedTrailing ignores the title': (
        const LiveUpdateContent(
          title: 'T',
          ios: IosLiveUpdateOptions(expandedTrailing: IosIslandContent.title),
        ),
        LiveUpdateIssueCode.islandContentMissing,
      ),
      'the same choice on both sides of the expanded island': (
        const LiveUpdateContent(
          title: 'T',
          body: 'B',
          ios: IosLiveUpdateOptions(
            expandedLeading: IosIslandContent.body,
            expandedTrailing: IosIslandContent.body,
          ),
        ),
        LiveUpdateIssueCode.islandContentMissing,
      ),
      'lockScreenTrailing ignores the title': (
        const LiveUpdateContent(
          title: 'T',
          ios: IosLiveUpdateOptions(lockScreenTrailing: IosIslandContent.title),
        ),
        LiveUpdateIssueCode.islandContentMissing,
      ),
      'lockScreenTrailing ignores the progress': (
        const LiveUpdateContent(
          title: 'T',
          progress: .5,
          ios: IosLiveUpdateOptions(
            lockScreenTrailing: IosIslandContent.progress,
          ),
        ),
        LiveUpdateIssueCode.islandContentMissing,
      ),
      'lockScreenTrailing with a layout other than the standard one': (
        const LiveUpdateContent(
          title: 'T',
          body: 'B',
          steps: LiveUpdateSteps(['A', 'B'], current: 0),
          ios: IosLiveUpdateOptions(
            layout: IosLiveUpdateLayout.stepper,
            lockScreenTrailing: IosIslandContent.body,
          ),
        ),
        LiveUpdateIssueCode.islandContentMissing,
      ),
    };
    for (final MapEntry(key: name, value: (content, code)) in cases.entries) {
      final issues = content.check();
      expect(issues.map((i) => i.code), contains(code), reason: name);
      expect(
        issues.where((i) => i.code == code).every((i) => i.platforms == ios),
        isTrue,
        reason: name,
      );
    }
    // Android: a separator it cannot use (empty, or longer than 10 UTF-16
    // code units: an emoji counts as two or more) shows the default.
    for (final bad in ['', '-' * 11, '\u{1F69A}' * 6]) {
      final issues = LiveUpdateContent(
        title: 'T',
        android: AndroidLiveUpdateOptions(separator: bad),
      ).check();
      expect(
        issues.where((i) => i.code == LiveUpdateIssueCode.invalidSeparator),
        [
          isA<LiveUpdateIssue>()
              .having((i) => i.platforms, 'platforms', android)
              .having(
                (i) => i.severity,
                'severity',
                LiveUpdateIssueSeverity.warning,
              ),
        ],
        reason: bad,
      );
    }
    for (final good in [' | ', '-' * 10, '\u{1F69A}' * 5]) {
      expect(
        LiveUpdateContent(
          title: 'T',
          android: AndroidLiveUpdateOptions(separator: good),
        ).check().map((i) => i.code),
        isNot(contains(LiveUpdateIssueCode.invalidSeparator)),
        reason: good,
      );
    }
  });

  test('a secondary row needs its data and the standard or timer layout', () {
    final noData = _only(
      const LiveUpdateContent(
        title: 'T',
        ios: IosLiveUpdateOptions(secondaryRow: IosLiveUpdateRow.metrics),
      ),
      LiveUpdateIssueCode.secondaryRowNotShown,
    );
    expect(noData.severity, LiveUpdateIssueSeverity.warning);
    expect(noData.platforms, ios);
    expect(noData.message, contains('no metrics'));
    final otherLayout = _only(
      const LiveUpdateContent(
        title: 'T',
        steps: LiveUpdateSteps(['A', 'B'], current: 0),
        journey: LiveUpdateJourney(from: 'A', to: 'B'),
        ios: IosLiveUpdateOptions(
          layout: IosLiveUpdateLayout.stepper,
          secondaryRow: IosLiveUpdateRow.journey,
        ),
      ),
      LiveUpdateIssueCode.secondaryRowNotShown,
    );
    expect(otherLayout.severity, LiveUpdateIssueSeverity.info);
    expect(otherLayout.message, contains('stepper'));
    // A layout that falls back to the standard one adds the row.
    expect(
      _codes(
        const LiveUpdateContent(
          title: 'T',
          journey: LiveUpdateJourney(from: 'A', to: 'B'),
          ios: IosLiveUpdateOptions(
            layout: IosLiveUpdateLayout.metrics,
            secondaryRow: IosLiveUpdateRow.journey,
          ),
        ),
      ),
      [LiveUpdateIssueCode.layoutDataMissing],
    );
    for (final layout in [
      null,
      IosLiveUpdateLayout.standard,
      IosLiveUpdateLayout.timer,
    ]) {
      expect(
        LiveUpdateContent(
          title: 'T',
          timer: LiveUpdateTimer.countdown(_soon),
          steps: const LiveUpdateSteps(['A', 'B'], current: 0),
          ios: IosLiveUpdateOptions(
            layout: layout,
            secondaryRow: IosLiveUpdateRow.stepper,
          ),
        ).check(),
        isEmpty,
        reason: '$layout',
      );
    }
  });

  test('metrics beyond three and an unused critical metric', () {
    final metrics = [
      for (var i = 0; i < 5; i++) LiveUpdateMetric.integer('M$i', i),
    ];
    final content = LiveUpdateContent(
      title: 'T',
      metrics: metrics,
      criticalMetric: 3,
    );
    expect(_codes(content), [
      LiveUpdateIssueCode.tooManyMetrics,
      LiveUpdateIssueCode.criticalMetricOutOfRange,
    ]);
    expect(_only(content, LiveUpdateIssueCode.tooManyMetrics).platforms, both);
    expect(
      _only(content, LiveUpdateIssueCode.criticalMetricOutOfRange).platforms,
      android,
    );
    expect(
      LiveUpdateContent(
        title: 'T',
        metrics: metrics.take(2).toList(),
        criticalMetric: 2,
      ).check().single.code,
      LiveUpdateIssueCode.criticalMetricOutOfRange,
    );
    // Without metrics there is nothing to point at (and nothing shown).
    expect(
      const LiveUpdateContent(title: 'T', criticalMetric: 4).check(),
      isEmpty,
    );
  });

  test('steps: current out of range, empty labels, too many stages', () {
    final issue = _only(
      const LiveUpdateContent(
        title: 'T',
        steps: LiveUpdateSteps(['A', 'B'], current: 2),
      ),
      LiveUpdateIssueCode.stepsCurrentOutOfRange,
    );
    expect(issue.platforms, both);
    expect(issue.message, contains('last stage'));
    expect(
      _only(
        const LiveUpdateContent(
          title: 'T',
          steps: LiveUpdateSteps(['A', ' ', ''], current: 0),
        ),
        LiveUpdateIssueCode.emptyStepLabel,
      ).message,
      contains('1, 2 are empty'),
    );
    final many = LiveUpdateSteps([
      for (var i = 0; i < 22; i++) 'S$i',
    ], current: 0);
    expect(_codes(LiveUpdateContent(title: 'T', steps: many)), [
      LiveUpdateIssueCode.tooManySteps,
    ]);
    // classic and own segments do not draw segments from steps.
    for (final options in [
      const AndroidLiveUpdateOptions(mode: AndroidLiveUpdateMode.classic),
      const AndroidLiveUpdateOptions(
        progressSegments: [AndroidProgressSegment(1)],
      ),
    ]) {
      expect(
        LiveUpdateContent(title: 'T', steps: many, android: options).check(),
        isEmpty,
      );
    }
    expect(
      LiveUpdateContent(
        title: 'T',
        steps: LiveUpdateSteps([
          for (var i = 0; i < 21; i++) 'S$i',
        ], current: 20),
      ).check(),
      isEmpty,
    );
  });

  test('an empty title is reported for Android promotion only', () {
    final issue = _only(
      const LiveUpdateContent(title: ''),
      LiveUpdateIssueCode.untitledLiveUpdate,
    );
    expect(issue.platforms, android);
    expect(
      const LiveUpdateContent(
        title: '',
        android: AndroidLiveUpdateOptions(mode: AndroidLiveUpdateMode.ongoing),
      ).check(),
      isEmpty,
    );
  });

  test('custom layouts: names and keys', () {
    final content = const LiveUpdateContent(
      title: 'T',
      extra: {'Bad Key': 'x', 'image_x': 'y', 'ok': 'z'},
      android: AndroidLiveUpdateOptions(
        customLayout: AndroidCustomLayout('Courier.xml'),
      ),
    );
    expect(_codes(content), [
      LiveUpdateIssueCode.invalidCustomLayoutName,
      LiveUpdateIssueCode.extraKeyNotShown,
      LiveUpdateIssueCode.extraKeyNotShown,
    ]);
    expect(
      content.check().every((i) => i.platforms.length == 1),
      isTrue,
      reason: 'Android only',
    );
    expect(
      const LiveUpdateContent(
        title: 'T',
        extra: {'Bad Key': 'x'},
        android: AndroidLiveUpdateOptions(
          mode: AndroidLiveUpdateMode.ongoing,
          customLayout: AndroidCustomLayout('live_update_courier'),
        ),
      ).check().map((i) => i.code),
      [LiveUpdateIssueCode.extraKeyNotShown],
    );
    // A custom layout is shown as an ongoing notification in every mode,
    // without a report.
    expect(
      const LiveUpdateContent(
        title: 'T',
        android: AndroidLiveUpdateOptions(
          customLayout: AndroidCustomLayout('live_update_courier'),
        ),
      ).check(),
      isEmpty,
    );
    // Without a custom layout, extra keys go to iOS only.
    expect(
      const LiveUpdateContent(title: 'T', extra: {'Bad Key': 'x'}).check(),
      isEmpty,
    );
  });

  test('icons the platform cannot find', () {
    final issues = const LiveUpdateContent(
      title: 'T',
      icon: LiveUpdateIcon.symbol('shippingbox'),
      ios: IosLiveUpdateOptions(islandIcon: LiveUpdateIcon.native('a/b')),
    ).check();
    expect(issues.map((i) => (i.code, i.platforms)), [
      (LiveUpdateIssueCode.symbolIconOnAndroid, android),
      (LiveUpdateIssueCode.invalidIconName, ios),
    ]);
  });

  test('buttons with the same id', () {
    const content = LiveUpdateContent(
      title: 'T',
      actions: [
        LiveUpdateAction(id: 'call', title: 'Call'),
        LiveUpdateAction(id: 'call', title: 'Call again'),
      ],
    );
    expect(content.check().map((i) => (i.code, i.severity)), [
      (LiveUpdateIssueCode.duplicateActionId, LiveUpdateIssueSeverity.warning),
    ]);
  });

  test('a button with an empty id is a mistake in the code', () {
    expect(
      () => LiveUpdateAction(id: ''.trim(), title: 'Call'),
      throwsA(isA<AssertionError>()),
    );
  });

  test('buttons and chip text that Android cuts', () {
    final content = LiveUpdateContent(
      title: 'T',
      actions: [
        for (var i = 0; i < 4; i++) LiveUpdateAction(id: '$i', title: '$i'),
      ],
      android: const AndroidLiveUpdateOptions(shortCriticalText: '12 min.'),
    );
    expect(_codes(content), [
      LiveUpdateIssueCode.tooManyActions,
      LiveUpdateIssueCode.shortCriticalTextTooLong,
    ]);
    // Six characters fit; text of content that is not promoted is not shown.
    expect(
      const LiveUpdateContent(
        title: 'T',
        android: AndroidLiveUpdateOptions(shortCriticalText: '12 min'),
      ).check(),
      isEmpty,
    );
    expect(
      const LiveUpdateContent(
        title: 'T',
        android: AndroidLiveUpdateOptions(
          shortCriticalText: '12 minutes',
          mode: AndroidLiveUpdateMode.ongoing,
        ),
      ).check(),
      isEmpty,
    );
  });

  test('ended content that is never shown', () {
    const ended = LiveUpdateEndedContent(title: 'Delivered');
    expect(
      const LiveUpdateContent(
        title: 'T',
        endedContent: ended,
      ).check().map((i) => (i.code, i.platforms)),
      [
        (LiveUpdateIssueCode.endedContentNeverShown, ios),
        (LiveUpdateIssueCode.endedContentNeverShown, android),
      ],
    );
    // The iOS stale date shows it on iOS only.
    expect(
      LiveUpdateContent(
        title: 'T',
        endedContent: ended,
        ios: IosLiveUpdateOptions(staleDate: DateTime(2030)),
      ).check().map((i) => i.platforms),
      [android],
    );
    expect(
      LiveUpdateContent(
        title: 'T',
        endAt: DateTime(2030),
        endedContent: ended,
        android: const AndroidLiveUpdateOptions(removeAtEnd: true),
      ).check().single.message,
      contains('removeAtEnd'),
    );
  });

  test('Android removes the update before endAt', () {
    const ended = LiveUpdateEndedContent(title: 'Delivered');
    final eta = DateTime.now().add(const Duration(minutes: 30));
    // The countdown ends first, and Android removes the notification there.
    final countdown = LiveUpdateContent(
      title: 'T',
      timer: LiveUpdateTimer.countdown(eta),
      endAt: eta.add(const Duration(minutes: 5)),
      endedContent: ended,
    );
    expect(countdown.check().map((i) => (i.code, i.platforms)), [
      (LiveUpdateIssueCode.endedContentNeverShown, android),
    ]);
    expect(countdown.check().single.message, contains('countdown'));
    // endAt at the countdown end, or a countdown that is kept, is fine.
    expect(
      LiveUpdateContent(
        title: 'T',
        timer: LiveUpdateTimer.countdown(eta),
        endAt: eta,
        endedContent: ended,
      ).check(),
      isEmpty,
    );
    expect(
      countdown
          .copyWith(
            android: const AndroidLiveUpdateOptions(
              removeAtCountdownEnd: false,
            ),
          )
          .check(),
      isEmpty,
    );
    // Beyond maxDuration (eight hours by default; null is no limit).
    final late = LiveUpdateContent(
      title: 'T',
      endAt: DateTime.now().add(const Duration(hours: 9)),
      endedContent: ended,
    );
    expect(late.check().single.message, contains('maxDuration'));
    expect(
      late
          .copyWith(android: const AndroidLiveUpdateOptions(maxDuration: null))
          .check(),
      isEmpty,
    );
    // An update of a live update that started earlier counts from then.
    final update = LiveUpdateContent(
      title: 'T',
      endAt: DateTime.now().add(const Duration(hours: 3)),
      endedContent: ended,
    );
    expect(update.check(), isEmpty);
    expect(
      update
          .check(startedAt: DateTime.now().subtract(const Duration(hours: 6)))
          .single
          .message,
      contains('after startedAt'),
    );
  });

  test('Android 17 shows the first three metrics it can show', () {
    const bad = LiveUpdateMetric.decimal('Bad', double.nan);
    const a = LiveUpdateMetric.integer('A', 1);
    expect(androidMetricStyleIndexes([a, bad, a, a, a]), [0, 2, 3]);
    expect(androidMetricStyleIndexes([bad]), isEmpty);
    // Android converts decimals to 32-bit floats.
    expect(
      androidMetricStyleIndexes(const [
        LiveUpdateMetric.decimal('Huge', 1e300),
        a,
      ]),
      [1],
    );
    expect(
      androidMetricStyleIndexes(const [
        LiveUpdateMetric.decimal('D', 1.5),
        LiveUpdateMetric.text('T', 'x'),
      ]),
      [0, 1],
    );
    // Index 3 is shown when one of the first three cannot be.
    expect(
      const LiveUpdateContent(
        title: 'T',
        metrics: [a, bad, a, a],
        criticalMetric: 3,
      ).check().map((i) => i.code),
      [LiveUpdateIssueCode.tooManyMetrics],
    );
    expect(
      const LiveUpdateContent(
        title: 'T',
        metrics: [a, bad, a, a],
        criticalMetric: 1,
      ).check().map((i) => i.code),
      [
        LiveUpdateIssueCode.tooManyMetrics,
        LiveUpdateIssueCode.criticalMetricOutOfRange,
      ],
    );
  });

  test('criticalMetric is only checked where MetricStyle is used', () {
    for (final options in const [
      AndroidLiveUpdateOptions(mode: AndroidLiveUpdateMode.classic),
      AndroidLiveUpdateOptions(
        mode: AndroidLiveUpdateMode.ongoing,
        customLayout: AndroidCustomLayout('live_update_x'),
      ),
    ]) {
      expect(
        const LiveUpdateContent(
          title: 'T',
          metrics: [LiveUpdateMetric.integer('A', 1)],
          criticalMetric: 2,
        ).copyWith(android: options).check(),
        isEmpty,
      );
    }
  });

  test('with metrics, Android 17 shows them instead of the progress bar', () {
    final message = LiveUpdateContent(
      title: 'T',
      steps: LiveUpdateSteps([for (var i = 0; i < 22; i++) 'S$i'], current: 0),
      metrics: const [LiveUpdateMetric.integer('A', 1)],
    ).check().single.message;
    expect(message, contains('metrics replace the progress bar'));
  });

  test('a countdown already over does not remove the update', () {
    expect(
      LiveUpdateContent(
        title: 'T',
        timer: LiveUpdateTimer.countdown(
          DateTime.now().subtract(const Duration(minutes: 1)),
        ),
        endAt: DateTime.now().add(const Duration(minutes: 5)),
        endedContent: const LiveUpdateEndedContent(title: 'Delivered'),
      ).check(),
      isEmpty,
    );
  });

  test('the ended icon is checked like the shared one', () {
    final issues = LiveUpdateContent(
      title: 'T',
      endAt: DateTime.now().add(const Duration(minutes: 5)),
      endedContent: const LiveUpdateEndedContent(
        title: 'Delivered',
        icon: LiveUpdateIcon.symbol('checkmark.circle.fill'),
      ),
    ).check();
    expect(issues.map((i) => (i.code, i.platforms)), [
      (LiveUpdateIssueCode.symbolIconOnAndroid, android),
    ]);
    expect(
      LiveUpdateContent(
        title: 'T',
        endAt: DateTime.now().add(const Duration(minutes: 5)),
        endedContent: const LiveUpdateEndedContent(
          title: 'Delivered',
          icon: LiveUpdateIcon.native('a/b'),
        ),
        android: const AndroidLiveUpdateOptions(
          smallIcon: LiveUpdateIcon.native('ic_stat'),
        ),
      ).check().map((i) => (i.code, i.platforms)),
      [(LiveUpdateIssueCode.invalidIconName, ios)],
    );
  });

  group('iOS size', () {
    test('content over the ActivityKit limit is an error', () {
      final content = LiveUpdateContent(
        title: 'T',
        extra: {for (var i = 0; i < 50; i++) 'key$i': 'x' * 80},
      );
      expect(estimatedIosPayloadBytes(content), greaterThan(iosPayloadLimit));
      final issue = _only(content, LiveUpdateIssueCode.payloadTooLarge);
      expect(issue.severity, LiveUpdateIssueSeverity.error);
      expect(issue.platforms, ios);
    });

    test('the estimate counts what ActivityKit stores', () {
      const plain = LiveUpdateContent(title: 'T');
      final base = estimatedIosPayloadBytes(plain);
      // Empty collections are encoded too.
      expect(
        base,
        '{"title":"T","actions":[],"extra":{},"extraImages":{},'
                    '"metrics":[]}'
                .length +
            // The attributes, without a key.
            '{}'.length,
      );
      // The key of startOrUpdate is part of the attributes.
      expect(
        estimatedIosPayloadBytes(plain, key: 'order-1234'),
        base + '"key":"order-1234"'.length,
      );
      // Android options are not part of the content state.
      expect(
        estimatedIosPayloadBytes(
          const LiveUpdateContent(
            title: 'T',
            android: AndroidLiveUpdateOptions(
              shortCriticalText: 'a long text that iOS never sees',
            ),
          ),
        ),
        base,
      );
      // The iOS button colors are part of the content state.
      expect(
        estimatedIosPayloadBytes(
          const LiveUpdateContent(
            title: 'T',
            ios: IosLiveUpdateOptions(
              buttonBackgroundColor: Color(0xFFD32F2F),
              buttonForegroundColor: Color(0xFFFFFFFF),
            ),
          ),
        ),
        base +
            '"buttonBackgroundArgb":${0xFFD32F2F},'
                    '"buttonForegroundArgb":${0xFFFFFFFF},'
                .length,
      );
      // So is the button border.
      expect(
        estimatedIosPayloadBytes(
          const LiveUpdateContent(
            title: 'T',
            ios: IosLiveUpdateOptions(
              buttonBorderColor: Color(0xFFFFFFFF),
              buttonBorderWidth: 2,
            ),
          ),
        ),
        base +
            '"buttonBorderArgb":${0xFFFFFFFF},"buttonBorderWidth":2.0,'.length,
      );
      // A picture becomes a stored file name, not its bytes.
      expect(
        estimatedIosPayloadBytes(
          const LiveUpdateContent(
            title: 'T',
            image: LiveUpdateImage.asset('assets/a/very/long/name.png'),
          ),
        ),
        base + '"image":"lu_${'0' * 32}.png",'.length,
      );
      // Buttons encode both flags, and "/" is written as "\\/".
      expect(
        estimatedIosPayloadBytes(
          const LiveUpdateContent(
            title: 'T',
            route: '/a',
            actions: [LiveUpdateAction(id: 'x', title: 'X')],
          ),
        ),
        base +
            '"route":"\\/a",'.length +
            '{"id":"x","title":"X","opensApp":false,"requiresUnlock":false}'
                .length,
      );
      // The caption and the layout options are part of the content state.
      expect(
        estimatedIosPayloadBytes(
          const LiveUpdateContent(
            title: 'T',
            caption: 'C',
            ios: IosLiveUpdateOptions(
              secondaryRow: IosLiveUpdateRow.metrics,
              expandedTrailing: IosIslandContent.timer,
              lockScreenTrailing: IosIslandContent.body,
              showThumbnail: false,
              bodyMaxLines: 1,
            ),
          ),
        ),
        base +
            '"caption":"C","secondaryRow":"metrics","expandedTrailing":"timer",'
                    '"lockScreenTrailing":"body","showThumbnail":false,'
                    '"bodyMaxLines":1,'
                .length,
      );
      // Multi-byte text counts in UTF-8 bytes.
      expect(
        estimatedIosPayloadBytes(const LiveUpdateContent(title: 'ü')),
        base + 1,
      );
    });
  });

  test('remote content: pictures, layout names and asset icons', () {
    const content = LiveUpdateContent(
      title: 'T',
      image: LiveUpdateImage.asset('a.png'),
      icon: LiveUpdateIcon.asset('assets/icon.png'),
      android: AndroidLiveUpdateOptions(
        mode: AndroidLiveUpdateMode.ongoing,
        customLayout: AndroidCustomLayout(
          'courier',
          expanded: 'live_update_courier_expanded',
        ),
      ),
    );
    expect(content.check(), isEmpty);
    final issues = content.check(remote: true);
    expect(issues.map((i) => (i.code, i.platforms)), [
      (LiveUpdateIssueCode.remoteImages, both),
      (LiveUpdateIssueCode.remoteLayoutName, android),
      (LiveUpdateIssueCode.remoteAssetIcon, ios),
    ]);
    expect(issues[1].message, contains('"courier"'));
    expect(issues[1].message, contains('system template'));
    expect(
      const LiveUpdateContent(
        title: 'T',
        android: AndroidLiveUpdateOptions(
          mode: AndroidLiveUpdateMode.ongoing,
          customLayout: AndroidCustomLayout(
            'live_update_courier',
            expanded: 'courier_expanded',
          ),
        ),
      ).check(remote: true).single.message,
      contains('collapsed layout is used'),
    );
    expect(issues[2].message, contains('preloadIcons'));
  });

  test('issues print their severity, platforms and code', () {
    expect(
      _only(
        const LiveUpdateContent(title: ''),
        LiveUpdateIssueCode.untitledLiveUpdate,
      ).toString(),
      startsWith('warning [Android] untitledLiveUpdate: title is empty'),
    );
    expect(
      const LiveUpdateIssue(
        LiveUpdateIssueCode.tooManyMetrics,
        LiveUpdateIssueSeverity.info,
        both,
        'm',
      ),
      const LiveUpdateIssue(
        LiveUpdateIssueCode.tooManyMetrics,
        LiveUpdateIssueSeverity.info,
        {TargetPlatform.android, TargetPlatform.iOS},
        'm',
      ),
    );
  });
}

const _timer = IosIslandContent.timer;
