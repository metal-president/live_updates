import 'dart:convert';

import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:meta/meta.dart';

import 'icon_checks.dart';
import 'models.dart';
import 'serialization.dart';

/// What a [LiveUpdateIssue] is about. The names are stable: compare them in
/// tests, and handle unknown values with a default branch, as new checks may
/// be added in minor releases.
enum LiveUpdateIssueCode {
  /// iOS: the chosen [IosLiveUpdateOptions.layout] has no data (such as
  /// [IosLiveUpdateLayout.metrics] without [LiveUpdateContent.metrics]), so
  /// the widget shows the standard layout.
  layoutDataMissing,

  /// More than three [LiveUpdateContent.metrics]: only three are shown (the
  /// first three; on Android 17 the first three it can show).
  tooManyMetrics,

  /// Android 17: [LiveUpdateContent.criticalMetric] is not the index of one
  /// of the metrics `MetricStyle` shows, so it is ignored.
  criticalMetricOutOfRange,

  /// [LiveUpdateSteps.current] is not the index of a label; the nearest
  /// stage is shown.
  stepsCurrentOutOfRange,

  /// A label of [LiveUpdateContent.steps] is empty, so that stage has no
  /// name.
  emptyStepLabel,

  /// Android 16+: more than 21 stages, for which this package draws a plain
  /// progress bar instead of progress segments.
  tooManySteps,

  /// Android: an empty title, so the notification is not promoted to a Live
  /// Update.
  untitledLiveUpdate,

  /// An icon name in a form the platform cannot use (not an Android resource
  /// name, or an iOS asset catalog name with a path); the default icon is
  /// shown.
  invalidIconName,

  /// Android: a symbol as the small icon, which Android cannot show; the
  /// default icon is shown.
  symbolIconOnAndroid,

  /// Android: a name in [AndroidCustomLayout] that is not a layout resource
  /// name, so the system template is shown.
  invalidCustomLayoutName,

  /// Android: a key of [LiveUpdateContent.extra] or
  /// [LiveUpdateContent.extraImages] that a custom layout cannot show.
  extraKeyNotShown,

  /// No longer reported: a custom layout shows as an ongoing notification
  /// in every [AndroidLiveUpdateMode], as [AndroidLiveUpdateOptions.customLayout]
  /// says.
  @Deprecated(
    'No longer reported: a custom layout is an ongoing notification in every '
    'mode. It will be removed in 0.9.0.',
  )
  customLayoutNotPromoted,

  /// [LiveUpdateContent.progress] outside 0 to 1 (clamped), or not a finite
  /// number (left out).
  progressOutOfRange,

  /// iOS: the content likely exceeds ActivityKit's 4 KB limit. Starting with
  /// it throws. An update, or an end with it, does not: the system drops the
  /// content without an error, and the Live Activity stays as it was.
  payloadTooLarge,

  /// A [LiveUpdateImage.maxDimension] that is not positive: the call throws.
  invalidImageSize,

  /// Android: more than three buttons; the system shows three.
  tooManyActions,

  /// Android: [AndroidLiveUpdateOptions.shortCriticalText] of 7 characters
  /// or more, which the status bar chip may cut.
  shortCriticalTextTooLong,

  /// iOS: a choice for a small area ([IosLiveUpdateOptions.compactLeading],
  /// `compactTrailing`, `minimal`, `expandedLeading`, `expandedTrailing` or
  /// `lockScreenTrailing`) whose data is missing, or that the area does not
  /// use (such as `lockScreenTrailing` with a built-in layout other than the
  /// standard one); the area shows its default. Also `expandedLeading` and
  /// `expandedTrailing` with the same choice, shown on both sides.
  islandContentMissing,

  /// iOS: an [IosLiveUpdateOptions.secondaryRow] that is not shown: its data
  /// is missing, or the layout shown is not the standard or timer one.
  secondaryRowNotShown,

  /// [LiveUpdateContent.endedContent] that is never shown: there is no
  /// [LiveUpdateContent.endAt] (nor, on iOS, a
  /// [IosLiveUpdateOptions.staleDate]), or Android removes the notification
  /// at or before that time ([AndroidLiveUpdateOptions.removeAtEnd], the end
  /// of a countdown with [AndroidLiveUpdateOptions.removeAtCountdownEnd], or
  /// [AndroidLiveUpdateOptions.maxDuration]).
  endedContentNeverShown,

  /// Remote content (`check(remote: true)`): pictures, which a push or remote
  /// payload cannot add.
  remoteImages,

  /// Remote content: an Android custom layout whose name does not start with
  /// `live_update_`, which remote payloads cannot use.
  remoteLayoutName,

  /// Remote content: an iOS asset icon, which the widget finds only if the
  /// app stored it before ([LiveUpdates.preloadIcons]).
  remoteAssetIcon,

  /// Buttons with the same [LiveUpdateAction.id]: their presses cannot be
  /// told apart.
  duplicateActionId,

  /// Android: an [AndroidLiveUpdateOptions.separator] that is empty or longer
  /// than 10 UTF-16 code units, so the default is shown.
  invalidSeparator,
}

/// How much a [LiveUpdateIssue] matters.
///
/// No values are added in minor releases.
enum LiveUpdateIssueSeverity {
  /// Documented platform behavior that may be surprising; nothing is wrong
  /// with the content itself.
  info,

  /// Part of the content is not shown as written.
  warning,

  /// The platform rejects the content, or the call throws.
  error,
}

/// A problem found by [LiveUpdateContent.check].
@immutable
final class LiveUpdateIssue {
  /// Creates an issue.
  const LiveUpdateIssue(this.code, this.severity, this.platforms, this.message);

  /// What the issue is about; stable across releases.
  final LiveUpdateIssueCode code;

  /// How much it matters.
  final LiveUpdateIssueSeverity severity;

  /// Where it applies: [TargetPlatform.iOS], [TargetPlatform.android] or
  /// both.
  final Set<TargetPlatform> platforms;

  /// What happens and how to fix it, in English. The wording may change;
  /// compare [code] in tests.
  final String message;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdateIssue &&
      other.code == code &&
      other.severity == severity &&
      other.platforms.length == platforms.length &&
      other.platforms.containsAll(platforms) &&
      other.message == message;

  @override
  int get hashCode =>
      Object.hash(code, severity, Object.hashAllUnordered(platforms), message);

  @override
  String toString() {
    final where = [
      if (platforms.contains(TargetPlatform.iOS)) 'iOS',
      if (platforms.contains(TargetPlatform.android)) 'Android',
    ].join(', ');
    return '${severity.name} [$where] ${code.name}: $message';
  }
}

const _both = {TargetPlatform.iOS, TargetPlatform.android};
const _ios = {TargetPlatform.iOS};
const _android = {TargetPlatform.android};

/// ActivityKit's limit for the attributes and content together, in bytes.
const iosPayloadLimit = 4096;

/// On Android 16+ this package draws one progress segment between each pair
/// of stages, up to this many stages.
const _maxStepSegments = 21;

/// See [LiveUpdateContent.check].
List<LiveUpdateIssue> checkContent(
  LiveUpdateContent content, {
  bool remote = false,
  DateTime? startedAt,
  String? key,
}) {
  final now = DateTime.now();
  final issues = <LiveUpdateIssue>[];
  void add(
    LiveUpdateIssueCode code,
    LiveUpdateIssueSeverity severity,
    Set<TargetPlatform> platforms,
    String message,
  ) => issues.add(LiveUpdateIssue(code, severity, platforms, message));
  const info = LiveUpdateIssueSeverity.info;
  const warning = LiveUpdateIssueSeverity.warning;
  const error = LiveUpdateIssueSeverity.error;

  final android = content.android;
  final mode = android?.mode ?? AndroidLiveUpdateMode.liveUpdate;
  final custom = android?.customLayout;
  final promotable = mode == AndroidLiveUpdateMode.liveUpdate && custom == null;
  // A countdown with a start fills a bar over its time when there is no progress.
  final hasProgress =
      (content.progress?.isFinite ?? false) ||
      switch (content.timer) {
        LiveUpdateTimer(:final start?, :final end?) => start.isBefore(end),
        _ => false,
      };
  final extra = content.extra;

  // Values.
  if (content.progress case final p? when !p.isFinite || p < 0 || p > 1) {
    add(
      LiveUpdateIssueCode.progressOutOfRange,
      warning,
      _both,
      p.isFinite
          ? 'progress is $p; it must be between 0 and 1 and is clamped.'
          : 'progress is $p, which is not a number between 0 and 1; no '
                'progress is shown.',
    );
  }

  // iOS layout.
  final layout = content.ios?.layout;
  final missing = switch (layout) {
    IosLiveUpdateLayout.timer when content.timer == null => 'timer',
    IosLiveUpdateLayout.metrics when content.metrics.isEmpty => 'metrics',
    IosLiveUpdateLayout.stepper
        when content.steps == null || content.steps!.labels.isEmpty =>
      'steps (with labels)',
    IosLiveUpdateLayout.journey when content.journey == null => 'journey',
    _ => null,
  };
  if (missing != null) {
    add(
      LiveUpdateIssueCode.layoutDataMissing,
      warning,
      _ios,
      'IosLiveUpdateOptions.layout is ${layout!.value}, but the content has '
      'no $missing; the widget shows the standard layout.',
    );
  }

  // The Lock Screen layout shown: the chosen one, else the standard one.
  final shown = missing != null
      ? 'standard'
      : switch (layout) {
          null || IosLiveUpdateLayout.standard => 'standard',
          final l => l.value,
        };

  // Secondary row: shown below the standard row or the timer header.
  if (content.ios?.secondaryRow case final row?) {
    final rowMissing = switch (row) {
      IosLiveUpdateRow.metrics when content.metrics.isEmpty => 'metrics',
      IosLiveUpdateRow.stepper
          when content.steps == null || content.steps!.labels.isEmpty =>
        'steps (with labels)',
      IosLiveUpdateRow.journey when content.journey == null => 'journey',
      _ => null,
    };
    if (shown != 'standard' && shown != 'timer') {
      add(
        LiveUpdateIssueCode.secondaryRowNotShown,
        info,
        _ios,
        'IosLiveUpdateOptions.secondaryRow is ${row.value}, but the layout '
        'shown is $shown; only the standard and timer layouts add the row.',
      );
    } else if (rowMissing != null) {
      add(
        LiveUpdateIssueCode.secondaryRowNotShown,
        warning,
        _ios,
        'IosLiveUpdateOptions.secondaryRow is ${row.value}, but the content '
        'has no $rowMissing; no row is shown.',
      );
    }
  }

  // Choices for small areas.
  final hasCaption = content.caption?.isNotEmpty ?? false;
  if (content.ios
      case IosLiveUpdateOptions(
        :final expandedLeading?,
        :final expandedTrailing,
      )
      when expandedLeading == expandedTrailing &&
          expandedLeading != IosIslandContent.title &&
          switch (expandedLeading.value) {
            'progress' => hasProgress,
            'timer' => content.timer != null,
            'body' => content.body != null,
            'caption' => hasCaption,
            final v when v.startsWith('extra:') => extra.containsKey(
              v.substring('extra:'.length),
            ),
            _ => true,
          }) {
    add(
      LiveUpdateIssueCode.islandContentMissing,
      info,
      _ios,
      'IosLiveUpdateOptions.expandedLeading and expandedTrailing are both '
      '${expandedLeading.value}, so the expanded Dynamic Island shows it on '
      'both sides.',
    );
  }
  for (final (name, choice) in [
    ('compactLeading', content.ios?.compactLeading),
    ('compactTrailing', content.ios?.compactTrailing),
    ('minimal', content.ios?.minimal),
    ('expandedLeading', content.ios?.expandedLeading),
    ('expandedTrailing', content.ios?.expandedTrailing),
    ('lockScreenTrailing', content.ios?.lockScreenTrailing),
  ]) {
    if (choice == null) continue;
    final value = choice.value;
    final lockScreen = name == 'lockScreenTrailing';
    // Of the built-in layouts, only the standard one has the row with a
    // trailing side (a layout of your own may read the choice). The
    // publicContent and endedContent views show the standard row with their
    // own data, which is not checked here.
    if (lockScreen &&
        missing == null &&
        [
          IosLiveUpdateLayout.timer,
          IosLiveUpdateLayout.metrics,
          IosLiveUpdateLayout.stepper,
          IosLiveUpdateLayout.journey,
        ].contains(layout)) {
      add(
        LiveUpdateIssueCode.islandContentMissing,
        info,
        _ios,
        'IosLiveUpdateOptions.lockScreenTrailing is $value, but the layout '
        'shown is $shown, which does not use it; only the standard row does '
        '(also shown for publicContent and endedContent).',
      );
      continue;
    }
    // Areas next to one that already shows the title (and the progress).
    final unused = lockScreen
        ? (value == 'title' || value == 'progress')
        : name.startsWith('expanded') && value == 'title';
    final lacks = switch (value) {
      _ when unused => null,
      'progress' when !hasProgress => 'no progress',
      'timer' when content.timer == null => 'no timer',
      'body' when content.body == null => 'no body',
      'caption' when !hasCaption => 'no caption',
      _
          when value.startsWith('extra:') &&
              !extra.containsKey(value.substring('extra:'.length)) =>
        'no extra value "${value.substring('extra:'.length)}"',
      _ => null,
    };
    final where = lockScreen
        ? 'the Lock Screen row shows its default there'
        : 'the Dynamic Island shows its fallback';
    if (unused) {
      add(
        LiveUpdateIssueCode.islandContentMissing,
        info,
        _ios,
        'IosLiveUpdateOptions.$name is $value, which '
        '${lockScreen ? 'the row' : 'the center of the expanded island'} '
        'already shows; $where.',
      );
    } else if (lacks != null) {
      add(
        LiveUpdateIssueCode.islandContentMissing,
        info,
        _ios,
        'IosLiveUpdateOptions.$name is $value, but the content has $lacks; '
        '$where.',
      );
    }
  }

  // Metrics.
  if (content.metrics.length > 3) {
    add(
      LiveUpdateIssueCode.tooManyMetrics,
      info,
      _both,
      '${content.metrics.length} metrics; only three are shown (the first '
      'three; on Android 17 the first three it can show).',
    );
  }
  // Android 17 MetricStyle shows the first three metrics it can show
  // (LiveUpdatesApi37.setMetricStyle skips a decimal it cannot show).
  final metricStyle = androidMetricStyleIndexes(content.metrics);
  if (content.criticalMetric case final i?
      when custom == null &&
          mode != AndroidLiveUpdateMode.classic &&
          metricStyle.isNotEmpty &&
          !metricStyle.contains(i)) {
    add(
      LiveUpdateIssueCode.criticalMetricOutOfRange,
      warning,
      _android,
      'criticalMetric is $i, which is not one of the metrics Android 17 shows '
      '(index ${metricStyle.join(', ')}); it is ignored.',
    );
  }

  // Steps.
  if (content.steps case final steps?) {
    final count = steps.labels.length;
    if (count > 0 && (steps.current < 0 || steps.current >= count)) {
      add(
        LiveUpdateIssueCode.stepsCurrentOutOfRange,
        warning,
        _both,
        'steps.current is ${steps.current}, but there are $count labels; the '
        '${steps.current < 0 ? 'first' : 'last'} stage is shown as current.',
      );
    }
    final empty = [
      for (var i = 0; i < count; i++)
        if (steps.labels[i].trim().isEmpty) i,
    ];
    if (empty.isNotEmpty) {
      add(
        LiveUpdateIssueCode.emptyStepLabel,
        warning,
        _both,
        'steps.labels ${empty.join(', ')} ${empty.length == 1 ? 'is' : 'are'} '
        'empty; the stage is shown without a name.',
      );
    }
    if (count > _maxStepSegments &&
        mode != AndroidLiveUpdateMode.classic &&
        custom == null &&
        (android?.progressSegments.isEmpty ?? true) &&
        (android?.progressPoints.isEmpty ?? true)) {
      add(
        LiveUpdateIssueCode.tooManySteps,
        info,
        _android,
        '$count stages; on Android 16+ live_updates draws progress segments '
        'for up to $_maxStepSegments stages and a plain progress bar for '
        'more${metricStyle.isEmpty ? '' : ' (on Android 17 the metrics replace the progress bar)'}.',
      );
    }
  }

  // Buttons.
  final seen = <String>{};
  final repeated = {
    for (final a in content.actions)
      if (!seen.add(a.id)) a.id,
  };
  if (repeated.isNotEmpty) {
    add(
      LiveUpdateIssueCode.duplicateActionId,
      warning,
      _both,
      'More than one button has the id ${repeated.map((id) => '"$id"').join(', ')}; '
      'their presses cannot be told apart.',
    );
  }

  // Android presentation.
  if (titleWarning(content) case final w?) {
    add(LiveUpdateIssueCode.untitledLiveUpdate, warning, _android, w);
  }
  if (android?.separator case final s? when s.isEmpty || s.length > 10) {
    add(
      LiveUpdateIssueCode.invalidSeparator,
      warning,
      _android,
      'separator is empty or longer than 10 UTF-16 code units (an emoji '
      'counts as two or more); Android shows the default '
      '"${AndroidLiveUpdateOptions.defaultSeparator}".',
    );
  }
  if (content.actions.length > 3) {
    add(
      LiveUpdateIssueCode.tooManyActions,
      info,
      _android,
      '${content.actions.length} buttons; Android shows up to three.',
    );
  }
  if (android?.shortCriticalText case final text?
      when promotable && text.runes.length >= 7) {
    add(
      LiveUpdateIssueCode.shortCriticalTextTooLong,
      info,
      _android,
      'shortCriticalText has ${text.runes.length} characters; the '
      'status bar chip shows it in full only when it is shorter than 7 '
      'characters.',
    );
  }
  issues
    ..addAll(iconIssues(content, android: true))
    ..addAll(iconIssues(content, android: false))
    ..addAll(customLayoutIssues(content));

  // Ended content.
  if (content.endedContent != null) {
    if (content.endAt == null && content.ios?.staleDate == null) {
      add(
        LiveUpdateIssueCode.endedContentNeverShown,
        warning,
        _ios,
        'endedContent is set without endAt (or IosLiveUpdateOptions.'
        'staleDate), so it is never shown.',
      );
    }
    if (content.endAt == null) {
      add(
        LiveUpdateIssueCode.endedContentNeverShown,
        warning,
        _android,
        'endedContent is set without endAt, so it is never shown.',
      );
    } else if (android?.removeAtEnd ?? false) {
      add(
        LiveUpdateIssueCode.endedContentNeverShown,
        warning,
        _android,
        'AndroidLiveUpdateOptions.removeAtEnd removes the notification at '
        'endAt instead of showing endedContent.',
      );
    } else if (content.timer?.end case final countdownEnd?
        when (android?.removeAtCountdownEnd ?? true) &&
            countdownEnd.isAfter(now) &&
            content.endAt!.isAfter(countdownEnd)) {
      add(
        LiveUpdateIssueCode.endedContentNeverShown,
        warning,
        _android,
        'endAt is after the end of the countdown, where Android removes the '
        'notification (AndroidLiveUpdateOptions.removeAtCountdownEnd), so '
        'endedContent is not shown. Set endAt no later than the countdown '
        'end.',
      );
    } else if ((android == null
            ? const Duration(hours: 8)
            : android.maxDuration)
        case final max?
        when content.endAt!.isAfter((startedAt ?? now).add(max))) {
      add(
        LiveUpdateIssueCode.endedContentNeverShown,
        warning,
        _android,
        'endAt is more than AndroidLiveUpdateOptions.maxDuration '
        '(${max.inMinutes} minutes) after '
        '${startedAt == null ? 'now; a live update started now' : 'startedAt; the live update'} '
        'is removed before endAt, so endedContent is not shown.',
      );
    }
  }

  // Pictures.
  final pictures = <(String, LiveUpdateImage, Set<TargetPlatform>)>[
    if (content.image case final i?) ('image', i, _both),
    for (final MapEntry(:key, :value) in content.extraImages.entries)
      // Android stores extra pictures only for a custom layout.
      ('extraImages["$key"]', value, custom == null ? _ios : _both),
    if (content.endedContent?.image case final i?)
      ('endedContent.image', i, _both),
  ];
  for (final (where, image, platforms) in pictures) {
    if (image.maxDimension <= 0) {
      add(
        LiveUpdateIssueCode.invalidImageSize,
        error,
        platforms,
        '$where: maxDimension must be positive, got ${image.maxDimension}; '
        'the call throws a LiveUpdateException.',
      );
    }
  }

  // Size.
  final size = estimatedIosPayloadBytes(content, key: key);
  if (size > iosPayloadLimit) {
    add(
      LiveUpdateIssueCode.payloadTooLarge,
      error,
      _ios,
      'The content takes about $size bytes on iOS; ActivityKit allows '
      '$iosPayloadLimit bytes for the attributes and the content together. '
      'Shorten texts, extra values or buttons. A start with it throws; an '
      'update, or an end with it, does not, and the Live Activity stays as it '
      'was.',
    );
  }

  // Remote content.
  if (remote) {
    if (pictures.isNotEmpty) {
      add(
        LiveUpdateIssueCode.remoteImages,
        info,
        pictures.any((p) => p.$3.length == 2) ? _both : _ios,
        'Pictures (${pictures.map((p) => p.$1).join(', ')}) are stored by '
        'the app; a push or remote payload replaces the whole content and '
        'cannot add them.',
      );
    }
    if (custom != null) {
      for (final name in [custom.collapsed, ?custom.expanded]) {
        if (!name.startsWith('live_update_')) {
          add(
            LiveUpdateIssueCode.remoteLayoutName,
            warning,
            _android,
            'Remote payloads can only use layouts whose name starts with '
            'live_update_, not "$name"; '
            '${name == custom.collapsed ? 'the system template is shown' : 'the collapsed layout is used when expanded'}.',
          );
        }
      }
    }
    final assets = {
      ?(content.ios?.icon ?? content.icon)?.assetName,
      ?content.ios?.islandIcon?.assetName,
      ?content.endedContent?.icon?.assetName,
      for (final a in content.actions) ?(a.iosIcon ?? a.icon)?.assetName,
    };
    if (assets.isNotEmpty) {
      add(
        LiveUpdateIssueCode.remoteAssetIcon,
        info,
        _ios,
        'Asset icons (${assets.join(', ')}) reach the iOS widget only if the '
        'app stored them before: call LiveUpdates.preloadIcons with them at '
        'app start.',
      );
    }
  }
  return issues;
}

/// Keys of `LiveUpdatesAttributes.ContentState`, which ActivityKit encodes.
const _contentStateKeys = {
  'title', 'body', 'progress', 'icon', 'iosIcon', 'islandIcon', 'route', //
  'image', 'actions', 'extra', 'extraImages', 'timerStart', 'timerEnd',
  'timerPaused', 'compactTrailing', 'compactLeading', 'minimal', 'tintArgb',
  'backgroundArgb', 'foregroundArgb', 'layout', 'metrics', 'steps',
  'journey', 'publicContent', 'endedContent', 'caption', 'secondaryRow',
  'expandedLeading', 'expandedTrailing', 'lockScreenTrailing', //
  'showThumbnail', 'bodyMaxLines', 'imageShape', 'buttonBackgroundArgb',
  'buttonForegroundArgb', 'buttonBorderArgb', 'buttonBorderWidth',
};

/// The name the image store gives a picture: `lu_`, 32 hex digits, `.png`.
final _storedName = 'lu_${'0' * 32}.png';

/// About how many bytes ActivityKit stores for [content]: the JSON of the
/// fields of `LiveUpdatesAttributes.ContentState`, with stored file names
/// for pictures, plus the attributes (`{"key": key}` for
/// [LiveUpdates.startOrUpdate], else `{}`). ActivityKit's own encoding may
/// differ slightly, so this is an estimate.
@visibleForTesting
int estimatedIosPayloadBytes(LiveUpdateContent content, {String? key}) {
  final json = content.toJson();
  final state = <String, Object?>{
    // Not a null value (an Android-only color's tintArgb): it is not
    // encoded.
    for (final k in _contentStateKeys)
      if (json[k] != null) k: json[k],
    // Encoded even when empty.
    'actions': [
      for (final a in (json['actions'] as List<Object?>?) ?? const [])
        {
          ...a! as Map<String, Object?>,
          // Encoded even when false.
          'opensApp': (a as Map<String, Object?>)['opensApp'] ?? false,
          'requiresUnlock': a['requiresUnlock'] ?? false,
        }..remove('androidIcon'),
    ],
    'extra': json['extra'] ?? const <String, String>{},
    'extraImages': {for (final k in content.extraImages.keys) k: _storedName},
    'metrics': json['metrics'] ?? const <Object?>[],
    if (content.image != null) 'image': _storedName,
    if (json['endedContent'] case final Map<String, Object?> e)
      'endedContent': {
        ...e,
        if (content.endedContent?.image != null) 'image': _storedName,
      },
  };
  final encoded = jsonEncode(state) + jsonEncode({'key': ?key});
  // JSONEncoder writes "/" as "\/".
  return utf8.encode(encoded).length + '/'.allMatches(encoded).length;
}

/// Indexes in [metrics] of the metrics Android 17 shows with `MetricStyle`:
/// the first three that it can show, as `LiveUpdatesApi37.setMetricStyle`
/// does: it skips a decimal that is not a finite number (sent as `null`) or
/// that is not finite as a 32-bit float, which Android uses.
@visibleForTesting
List<int> androidMetricStyleIndexes(List<LiveUpdateMetric> metrics) => [
  for (var i = 0; i < metrics.length; i++)
    if (metrics[i]
        case LiveUpdateMetric(
          kind: LiveUpdateMetricKind.decimal,
          value: final double v,
        )
        when !v.isFinite || v.abs() > _maxFloat)
      ...const <int>[]
    else
      i,
].take(3).toList();

/// The largest finite 32-bit float: larger decimals become infinite on
/// Android.
const _maxFloat = 3.4028234663852886e38;
