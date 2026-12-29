import 'dart:ui' show Color;

import '../models.dart';

/// What the generated iOS widget reads from a [LiveUpdateContent], with the
/// same fallbacks as its Swift helpers (`LiveUpdatesAttributes.swift`):
/// layouts whose data is missing, small-area choices, the public state and
/// the ended state.
final class IosPreviewState {
  IosPreviewState._({
    required this.title,
    this.body,
    String? caption,
    this.progress,
    this.timerStart,
    this.timerEnd,
    this.timerPaused,
    this.metrics = const [],
    this.steps,
    this.journey,
    this.actions = const [],
    this.extra = const {},
    this.icon,
    this.iosIcon,
    this.islandIcon,
    this.image,
    this.circleImage = false,
    this.layoutName,
    this.secondaryRowName,
    this.compactLeading,
    this.compactTrailing,
    this.minimal,
    this.expandedLeading,
    this.expandedTrailing,
    this.lockScreenTrailing,
    this.tint,
    this.background,
    this.foreground,
    this.buttonBackground,
    this.buttonForeground,
    this.buttonBorder,
    this.buttonBorderWidth = 1,
    this.showThumbnail = true,
    this.bodyMaxLines,
  }) : caption = (caption == null || caption.isEmpty) ? null : caption;

  /// The state of [content].
  factory IosPreviewState.of(LiveUpdateContent content) {
    final ios = content.ios;
    return IosPreviewState._(
      title: content.title,
      body: content.body,
      caption: content.caption,
      progress: _progress(content.progress),
      timerStart: content.timer?.start,
      timerEnd: content.timer?.end,
      timerPaused: content.timer?.pausedTime,
      metrics: content.metrics,
      steps: content.steps,
      journey: content.journey,
      actions: content.actions,
      extra: content.extra,
      icon: content.icon,
      iosIcon: ios?.icon,
      islandIcon: ios?.islandIcon,
      image: content.image,
      circleImage: content.imageShape == LiveUpdateImageShape.circle,
      layoutName: ios?.layout?.value,
      secondaryRowName: ios?.secondaryRow?.value,
      compactLeading: ios?.compactLeading?.value,
      compactTrailing: ios?.compactTrailing?.value,
      minimal: ios?.minimal?.value,
      expandedLeading: ios?.expandedLeading?.value,
      expandedTrailing: ios?.expandedTrailing?.value,
      lockScreenTrailing: ios?.lockScreenTrailing?.value,
      tint: ios?.color ?? content.color,
      background: ios?.backgroundColor,
      foreground: ios?.foregroundColor,
      buttonBackground: ios?.buttonBackgroundColor,
      buttonForeground: ios?.buttonForegroundColor,
      buttonBorder: ios?.buttonBorderColor,
      buttonBorderWidth: switch (ios?.buttonBorderWidth) {
        final w? when w.isFinite => w.clamp(0.5, 4).toDouble(),
        _ => 1,
      },
      showThumbnail: ios?.showThumbnail ?? true,
      bodyMaxLines: ios?.bodyMaxLines?.clamp(1, 3),
    );
  }

  /// The state while private data is hidden: [content]'s public content
  /// (`liveUpdatesPublicState`), or [IosPreviewState.of] when it has none.
  factory IosPreviewState.public(LiveUpdateContent content) {
    final full = IosPreviewState.of(content);
    final p = content.publicContent;
    if (p == null) return full;
    String? island(String? choice) =>
        choice == null || choice.startsWith('extra:') ? null : choice;
    return IosPreviewState._(
      title: p.title,
      body: p.body,
      progress: p.keepProgress ? full.progress : null,
      // A countdown's start only fills the progress bar.
      timerStart: p.keepTimer && (p.keepProgress || full.timerEnd == null)
          ? full.timerStart
          : null,
      timerEnd: p.keepTimer ? full.timerEnd : null,
      timerPaused: p.keepTimer ? full.timerPaused : null,
      icon: full.icon,
      iosIcon: full.iosIcon,
      islandIcon: full.islandIcon,
      circleImage: full.circleImage,
      compactLeading: island(full.compactLeading),
      compactTrailing: island(full.compactTrailing),
      minimal: island(full.minimal),
      expandedLeading: island(full.expandedLeading),
      expandedTrailing: island(full.expandedTrailing),
      lockScreenTrailing: island(full.lockScreenTrailing),
      tint: full.tint,
      background: full.background,
      foreground: full.foreground,
      showThumbnail: full.showThumbnail,
      bodyMaxLines: full.bodyMaxLines,
    );
  }

  /// The state once the content is stale and has an `endedContent`
  /// (`liveUpdatesEndedState`), else [IosPreviewState.of]. While private data
  /// is [hidden], the title of the public content, if any, is its only text.
  factory IosPreviewState.ended(
    LiveUpdateContent content, {
    bool hidden = false,
  }) {
    final full = IosPreviewState.of(content);
    final e = content.endedContent;
    if (e == null) return full;
    final public = hidden ? content.publicContent : null;
    String? island(String? choice) =>
        choice == 'title' || choice == 'body' ? choice : null;
    return IosPreviewState._(
      title: public?.title ?? e.title,
      body: public == null ? e.body : null,
      icon: e.icon ?? full.icon,
      iosIcon: full.iosIcon,
      islandIcon: full.islandIcon,
      circleImage: full.circleImage,
      image: public == null ? e.image : null,
      compactLeading: island(full.compactLeading),
      compactTrailing: island(full.compactTrailing),
      minimal: island(full.minimal),
      expandedLeading: island(full.expandedLeading),
      expandedTrailing: island(full.expandedTrailing),
      lockScreenTrailing: island(full.lockScreenTrailing),
      tint: full.tint,
      background: full.background,
      foreground: full.foreground,
      showThumbnail: full.showThumbnail,
      bodyMaxLines: full.bodyMaxLines,
    );
  }

  final String title;
  final String? body;
  final String? caption;
  final double? progress;
  final DateTime? timerStart;
  final DateTime? timerEnd;

  /// The time of a paused timer, which wins over [timerStart] and
  /// [timerEnd].
  final Duration? timerPaused;
  final List<LiveUpdateMetric> metrics;
  final LiveUpdateSteps? steps;
  final LiveUpdateJourney? journey;
  final List<LiveUpdateAction> actions;
  final Map<String, String> extra;
  final LiveUpdateIcon? icon;
  final LiveUpdateIcon? iosIcon;
  final LiveUpdateIcon? islandIcon;
  final LiveUpdateImage? image;

  /// Whether the image and picture icons are cut to a circle
  /// ([LiveUpdateContent.imageShape]).
  final bool circleImage;
  final String? layoutName;
  final String? secondaryRowName;
  final String? compactLeading;
  final String? compactTrailing;
  final String? minimal;
  final String? expandedLeading;
  final String? expandedTrailing;
  final String? lockScreenTrailing;
  final Color? tint;
  final Color? background;
  final Color? foreground;

  /// [IosLiveUpdateOptions.buttonBackgroundColor].
  final Color? buttonBackground;

  /// [IosLiveUpdateOptions.buttonForegroundColor].
  final Color? buttonForeground;

  /// [IosLiveUpdateOptions.buttonBorderColor].
  final Color? buttonBorder;

  /// [IosLiveUpdateOptions.buttonBorderWidth], clamped; 1 by default.
  final double buttonBorderWidth;
  final bool showThumbnail;
  final int? bodyMaxLines;

  bool get hasTimer =>
      timerPaused != null || timerEnd != null || timerStart != null;

  /// The timer at [now] (`LiveUpdatesTimerText`).
  String timerText(DateTime now) => switch (timerPaused) {
    final d? => formatDuration(d.isNegative ? Duration.zero : d),
    null => formatTimer(start: timerStart, end: timerEnd, now: now),
  };

  /// Whether there is a progress bar (`liveUpdatesHasProgress`): [progress],
  /// or one that fills over the time of a countdown with a start.
  bool get hasProgress => progress != null || _fillsOverTime;

  bool get _fillsOverTime =>
      timerPaused == null &&
      timerStart != null &&
      timerEnd != null &&
      timerStart!.isBefore(timerEnd!);

  /// The progress bar's fraction at [now]: [progress], else how far the time
  /// of a countdown with a start is; `null` without a bar.
  double? progressAt(DateTime now) =>
      progress ??
      (_fillsOverTime ? timerFraction(timerStart!, timerEnd!, now) : null);

  bool get _hasSteps => steps != null && steps!.labels.isNotEmpty;

  /// `liveUpdatesLayout`: the layout when its data is present, else
  /// `standard`. A custom name is returned as it is.
  String get layout => switch (layoutName) {
    'timer' => hasTimer ? 'timer' : 'standard',
    'metrics' => metrics.isEmpty ? 'standard' : 'metrics',
    'stepper' => _hasSteps ? 'stepper' : 'standard',
    'journey' => journey == null ? 'standard' : 'journey',
    final other? => other,
    null => 'standard',
  };

  /// `liveUpdatesSecondaryRow`.
  String? get secondaryRow {
    if (layout != 'standard' && layout != 'timer') return null;
    return switch (secondaryRowName) {
      'metrics' => metrics.isEmpty ? null : 'metrics',
      'stepper' => _hasSteps ? 'stepper' : null,
      'journey' => journey == null ? null : 'journey',
      _ => null,
    };
  }

  /// `liveUpdatesIsTall`.
  bool get isTall => caption != null || secondaryRow != null;

  /// `liveUpdatesBodyLines`.
  int get bodyLines => bodyMaxLines ?? (isTall ? 1 : 2);

  /// `liveUpdatesLockScreenTrailing`.
  String? get lockScreenTrailingShown => pick(
    lockScreenTrailing == 'title' || lockScreenTrailing == 'progress'
        ? null
        : lockScreenTrailing,
    const ['timer'],
  );

  /// `LiveUpdatesMinimal`: the minimal island has no room for the timer's
  /// digits, so a timer shows the ring, else the icon
  /// (`liveUpdatesNarrowTimer(minimal: true)`).
  String? get minimalShown {
    final shown = pick(minimal, const ['progress', 'icon']);
    if (shown != 'timer') return shown;
    return hasProgress ? 'progress' : 'icon';
  }

  /// `liveUpdatesExpandedLeading`.
  String? get expandedLeadingShown =>
      expandedLeading == 'title' ? null : pick(expandedLeading, const []);

  /// `liveUpdatesExpandedTrailing`.
  String? get expandedTrailingShown =>
      expandedTrailing == 'title' ? null : pick(expandedTrailing, const []);

  /// `liveUpdatesText`.
  String? text(String content) => switch (content) {
    'title' => title,
    'body' => body,
    'caption' => caption,
    _ when content.startsWith('extra:') => extra[content.substring(6)],
    _ => null,
  };

  /// `liveUpdatesPick`.
  String? pick(String? preferred, List<String> fallback) {
    for (final choice in [?preferred, ...fallback]) {
      if (_has(choice)) return choice;
    }
    return null;
  }

  bool _has(String content) => switch (content) {
    'progress' => hasProgress,
    'timer' => hasTimer,
    'icon' => true,
    _ => text(content) != null,
  };
}

/// What the Android notification shows for a [LiveUpdateContent], with the
/// rules of the plugin's notification builder.
final class AndroidPreviewState {
  AndroidPreviewState._(
    this.content, {
    required this.source,
    required this.version,
    this.ended = false,
    this.contentsHidden = false,
    this.secret = false,
  });

  /// The state of [content] on Android [version]: its ended content when
  /// [ended] and it has one (`staleContent`), and its public version while
  /// sensitive content is [hidden] (`publicContent`).
  factory AndroidPreviewState.of(
    LiveUpdateContent content, {
    required int version,
    bool hidden = false,
    bool ended = false,
  }) {
    final a = content.android;
    final e = ended ? content.endedContent : null;
    final isEnded = e != null;
    if (hidden &&
        a?.lockScreenVisibility == AndroidLockScreenVisibility.secret) {
      return AndroidPreviewState._(
        content,
        source: content,
        version: version,
        secret: true,
      );
    }
    var shown = content;
    if (e != null) {
      // The options the ended notification keeps.
      shown = LiveUpdateContent(
        title: e.title,
        body: e.body,
        icon: e.icon ?? content.icon,
        color: content.color,
        image: e.image,
        imageShape: content.imageShape,
        route: content.route,
        android: a == null
            ? null
            : AndroidLiveUpdateOptions(
                channelId: a.channelId,
                channelName: a.channelName,
                smallIcon: a.smallIcon,
                color: a.color,
                lockScreenVisibility: a.lockScreenVisibility,
                customLayout: a.customLayout,
              ),
      );
    }
    if (hidden) {
      // The ended content has no public version.
      final p = isEnded ? null : content.publicContent;
      if (p == null) {
        return AndroidPreviewState._(
          shown,
          source: content,
          version: version,
          ended: isEnded,
          contentsHidden: true,
        );
      }
      shown = LiveUpdateContent(
        title: p.title,
        body: p.body,
        icon: content.icon,
        color: content.color,
        route: content.route,
        progress: p.keepProgress ? content.progress : null,
        timer: switch (content.timer) {
          _ when !p.keepTimer => null,
          // A countdown's start only gives its progress.
          LiveUpdateTimer(:final end?) when !p.keepProgress =>
            LiveUpdateTimer.countdown(end),
          final t => t,
        },
        android: a == null
            ? null
            : AndroidLiveUpdateOptions(
                channelId: a.channelId,
                channelName: a.channelName,
                smallIcon: a.smallIcon,
                color: a.color,
                mode: a.mode,
                when: p.keepTimer ? a.when : null,
                showChronometer: p.keepTimer && a.showChronometer,
                progressSegments: p.keepProgress
                    ? a.progressSegments
                    : const [],
                progressPoints: p.keepProgress ? a.progressPoints : const [],
                progressSemanticStyle: p.keepProgress
                    ? a.progressSemanticStyle
                    : null,
                separator: a.separator,
              ),
      );
    }
    return AndroidPreviewState._(
      shown,
      source: content,
      version: version,
      ended: isEnded,
    );
  }

  /// What the notification shows: the content, its ended content or its
  /// public version.
  final LiveUpdateContent content;

  /// The content as given, which decides about promotion.
  final LiveUpdateContent source;
  final int version;

  /// Whether the ended content is shown: not ongoing, not promoted, no
  /// buttons.
  final bool ended;

  /// Whether the system hides the content and shows only basic information
  /// (sensitive content hidden, without a public version).
  final bool contentsHidden;

  /// Whether the notification is hidden on the lock screen
  /// ([AndroidLockScreenVisibility.secret]).
  final bool secret;

  /// Most characters of the caption and of the text made from steps,
  /// journey and metrics.
  static const maxDetail = 80;

  AndroidLiveUpdateMode get mode =>
      content.android?.mode ?? AndroidLiveUpdateMode.liveUpdate;

  /// Android 16+ template with `ProgressStyle` or `MetricStyle`, and the sub
  /// text in the header (not [AndroidLiveUpdateMode.classic]).
  bool get styled => version >= 16 && mode != AndroidLiveUpdateMode.classic;

  /// Whether Android may promote it to a Live Update (status bar chip, top
  /// of the shade). Android also needs the user's permission and decides
  /// on its own.
  /// The main notification decides it, also while its public version is
  /// shown.
  bool get promotable =>
      !ended &&
      !secret &&
      version >= 16 &&
      (source.android?.mode ?? AndroidLiveUpdateMode.liveUpdate) ==
          AndroidLiveUpdateMode.liveUpdate &&
      source.title.isNotEmpty &&
      source.android?.customLayout == null;

  /// Whether Android 17's `MetricStyle` shows the metrics.
  bool get metricStyle => styled && version >= 17 && styledMetrics.isNotEmpty;

  /// The metrics `MetricStyle` accepts (at most three) with their index in
  /// [LiveUpdateContent.metrics].
  List<(int, LiveUpdateMetric)> get styledMetrics => [
    for (final (i, m) in content.metrics.indexed)
      if (_validMetric(m)) (i, m),
  ].take(3).toList();

  static bool _validMetric(LiveUpdateMetric m) => switch ((m.kind, m.value)) {
    (LiveUpdateMetricKind.decimal, final num n) => n.isFinite,
    (LiveUpdateMetricKind.integer, num _) => true,
    (LiveUpdateMetricKind.text, String _) => true,
    (
      LiveUpdateMetricKind.timer || LiveUpdateMetricKind.stopwatch,
      DateTime _,
    ) =>
      true,
    (
      LiveUpdateMetricKind.pausedTimer || LiveUpdateMetricKind.pausedStopwatch,
      Duration _,
    ) =>
      true,
    _ => false,
  };

  int get stepCount => content.steps?.labels.length ?? 0;

  int get currentStep =>
      stepCount == 0 ? 0 : content.steps!.current.clamp(0, stepCount - 1);

  /// The progress bar's fraction when posted at [now]: the progress, else
  /// how far the time of a countdown with a start is, else the steps;
  /// `null` without a bar.
  double? progressAt(DateTime now) {
    if (metricStyle) return null;
    if (content.progress case final p? when p.isFinite) return p.clamp(0, 1);
    if (content.timer case LiveUpdateTimer(:final start?, :final end?)
        when start.isBefore(end)) {
      return timerFraction(start, end, now);
    }
    if (stepCount >= 2) return currentStep / (stepCount - 1);
    return null;
  }

  /// Text lines: the body, the caption and the text made from steps,
  /// journey and metrics. They are joined in the content text, below the
  /// title as on iOS (see [contentText]); with `MetricStyle` the first is
  /// the content text and the others are the sub text. Before Android 16
  /// and in classic mode, the expanded notification shows each on a line of
  /// its own.
  List<String> get lines => [
    if (content.body case final b? when b.isNotEmpty) b,
    if (content.caption case final c? when c.isNotEmpty) _clip(c),
    ?detail,
  ];

  /// What goes between the parts of the text
  /// ([AndroidLiveUpdateOptions.separator], at most 10 UTF-16 code units).
  String get separator => switch (content.android?.separator) {
    final s? when s.isNotEmpty && s.length <= 10 => s,
    _ => AndroidLiveUpdateOptions.defaultSeparator,
  };

  /// [lines] joined by [separator] (the first of them with a custom
  /// layout); `MetricStyle` shows none.
  String? get contentText => metricStyle
      ? null
      : _custom
      ? lines.firstOrNull
      : (lines.isEmpty ? null : lines.join(separator));

  /// The sub text: with `MetricStyle`, which shows no content text, all of
  /// [lines] but the body; never with a custom layout.
  String? get subText {
    if (!styled || !metricStyle || _custom) return null;
    final hasBody = content.body?.isNotEmpty ?? false;
    final rest = lines.skip(hasBody ? 1 : 0);
    return rest.isNotEmpty ? rest.join(separator) : null;
  }

  bool get _custom => content.android?.customLayout != null;

  /// The running chronometer: the timer (not with a custom layout, which
  /// shows it in its own view, nor once a countdown is over), else
  /// [AndroidLiveUpdateOptions.when] with
  /// [AndroidLiveUpdateOptions.showChronometer].
  String? chronometer(DateTime now) {
    final timer = content.timer;
    // A paused timer is text instead ([pausedTimer]).
    if (timer != null && !timer.isPaused && !_custom) {
      final over = timer.end != null && !timer.end!.isAfter(now);
      if (!over) {
        return formatTimer(start: timer.start, end: timer.end, now: now);
      }
    }
    final android = content.android;
    if (android != null && android.showChronometer) {
      // Without `when` the chronometer counts from the time it is posted.
      return formatTimer(start: android.when ?? now, now: now);
    }
    return null;
  }

  /// The time in the header: [chronometer], else the time of
  /// [AndroidLiveUpdateOptions.when].
  String? headerTime(DateTime now) {
    if (chronometer(now) case final text?) return text;
    // The device shows the local time.
    final when = content.android?.when?.toLocal();
    if (when == null) return null;
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(when.hour)}:${two(when.minute)}';
  }

  /// The time of a paused timer, which has no chronometer; `null` for any
  /// other timer.
  String? get pausedTimer => switch (content.timer?.pausedTime) {
    final d? => formatElapsed(d),
    null => null,
  };

  /// The paused timer, "2/4 Preparing", "From → To" and metrics as text
  /// (paused timers with their time; running ones are left out).
  ///
  /// The paused timer is left out when a shown metric (one of the first
  /// three, or one that `MetricStyle` shows) is a paused timer of the same
  /// time, unless `MetricStyle` shows the metrics next to a running one
  /// (which the ended look may drop).
  String? get detail {
    if (_custom) return null;
    final running = content.metrics.any(
      (m) =>
          m.kind == LiveUpdateMetricKind.timer ||
          m.kind == LiveUpdateMetricKind.stopwatch,
    );
    final shown = metricStyle
        ? [for (final (_, m) in styledMetrics) m]
        : content.metrics.take(3);
    final inMetric =
        (!metricStyle || !running) &&
        shown.any(
          (m) =>
              (m.kind == LiveUpdateMetricKind.pausedTimer ||
                  m.kind == LiveUpdateMetricKind.pausedStopwatch) &&
              m.value is Duration &&
              formatElapsed(m.value as Duration) == pausedTimer,
        );
    final parts = <String>[if (!inMetric) ?pausedTimer];
    if (stepCount >= 2) {
      parts.add(
        '${currentStep + 1}/$stepCount ${_clip(content.steps!.labels[currentStep])}',
      );
    }
    if (content.journey case final j?
        when j.from.isNotEmpty && j.to.isNotEmpty) {
      parts.add('${_clip(j.from)} → ${_clip(j.to)}');
    }
    if (!metricStyle) {
      for (final m in content.metrics.take(3)) {
        final text = switch ((m.kind, m.value)) {
          (LiveUpdateMetricKind.integer, final num n) => '${n.round()}',
          (LiveUpdateMetricKind.decimal, final num n) when n.isFinite =>
            formatDecimal(n, m.fractionDigits ?? 1),
          (LiveUpdateMetricKind.text, final String s) => _clip(s),
          (
            LiveUpdateMetricKind.pausedTimer ||
                LiveUpdateMetricKind.pausedStopwatch,
            final Duration d,
          ) =>
            formatElapsed(d),
          _ => null,
        };
        if (text == null) continue;
        final unit = m.unit == null ? '' : ' ${_clip(m.unit!)}';
        parts.add('${_clip(m.label)}: $text$unit');
      }
    }
    return parts.isEmpty ? null : parts.join(separator);
  }

  static String _clip(String s) => clipText(s, maxDetail);
}

/// The first [max] UTF-16 units of [s], without splitting a surrogate pair.
String clipText(String s, int max) {
  if (s.length <= max) return s;
  var end = max;
  final unit = s.codeUnitAt(end - 1);
  if (unit >= 0xD800 && unit <= 0xDBFF) end--;
  return s.substring(0, end);
}

/// [n] rounded to a whole number, with thousands separators.
String formatInteger(num n) => _group(n.round().toString());

/// [n] with at most [digits] fraction digits, without trailing zeros, with
/// thousands separators (`1,234.5`; the devices use the user's locale).
String formatDecimal(num n, int digits) {
  final d = digits.clamp(0, 6);
  var s = n.toStringAsFixed(d);
  if (s.contains('.')) {
    s = s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }
  final dot = s.indexOf('.');
  return dot < 0 ? _group(s) : _group(s.substring(0, dot)) + s.substring(dot);
}

String _group(String digits) {
  final negative = digits.startsWith('-');
  final abs = negative ? digits.substring(1) : digits;
  final out = StringBuffer();
  for (var i = 0; i < abs.length; i++) {
    if (i > 0 && (abs.length - i) % 3 == 0) out.write(',');
    out.write(abs[i]);
  }
  return '${negative ? '-' : ''}$out';
}

/// A countdown to [end] or a stopwatch from [start], as the system counts
/// it at [now]: `m:ss`, or `h:mm:ss` from an hour on. A countdown stops at
/// zero.
String formatTimer({DateTime? start, DateTime? end, required DateTime now}) {
  final Duration d;
  if (end != null) {
    final left = end.difference(now);
    d = left.isNegative ? Duration.zero : left;
  } else if (start != null) {
    final passed = now.difference(start);
    d = passed.isNegative ? Duration.zero : passed;
  } else {
    return '';
  }
  return formatDuration(d);
}

/// [d] as `m:ss`, or `h:mm:ss` from an hour on.
String formatDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  final s = d.inSeconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${d.inMinutes}:${two(s)}';
}

/// [d] as Android writes an elapsed time (`DateUtils.formatElapsedTime`):
/// "01:05" or "1:01:05".
String formatElapsed(Duration d) {
  if (d.isNegative) d = Duration.zero;
  final h = d.inHours;
  String two(int v) => v.toString().padLeft(2, '0');
  final ms = '${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  return h > 0 ? '$h:$ms' : ms;
}

/// How far [now] is from [start] to [end], from 0 to 1.
double timerFraction(DateTime start, DateTime end, DateTime now) =>
    (now.difference(start).inMicroseconds /
            end.difference(start).inMicroseconds)
        .clamp(0, 1)
        .toDouble();

double? _progress(double? p) =>
    p == null || !p.isFinite ? null : p.clamp(0, 1).toDouble();
