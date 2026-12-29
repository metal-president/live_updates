/// @docImport '../live_updates.dart';
library;

import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../models.dart';
import 'preview_state.dart';

/// Where [LiveUpdatePreview] shows a live update. New values may be added
/// in minor releases.
enum LiveUpdatePreviewSurface {
  /// The iOS Lock Screen (and the banner that shows the same view).
  iosLockScreen,

  /// The compact Dynamic Island: a leading and a trailing item around the
  /// camera.
  iosIslandCompact,

  /// The minimal Dynamic Island, shown while several Live Activities share
  /// it.
  iosIslandMinimal,

  /// The expanded Dynamic Island, shown when the user touches and holds it.
  iosIslandExpanded,

  /// The Android notification in the shade, collapsed.
  androidNotification,

  /// The Android notification in the shade, expanded, with its buttons.
  androidNotificationExpanded,

  /// The Android status bar chip of a promoted Live Update (Android 16 and
  /// later).
  androidStatusBarChip,
}

/// An approximate, Flutter-drawn picture of how a [LiveUpdateContent] looks
/// on one [surface], to check content while you build it, for example in a
/// debug screen, a golden test or a widget catalog.
///
/// It follows the plugin's rules for what each surface shows: the iOS
/// layouts and their fallbacks, the Dynamic Island choices
/// ([IosIslandContent]), the public content while sensitive content is
/// hidden, the ended content once the update is stale, and the Android
/// notification text, progress styles and Live Update promotion.
///
/// It is not what the device draws: fonts, sizes, colors, how text is cut,
/// system symbols, icons that are app resources, and custom layouts differ,
/// and Android makers change how notifications look. Unless
/// [showDisclaimer] is `false`, a line below the picture says so. Check the
/// result on a device (and with Xcode previews and the Android Studio
/// layout preview for custom layouts).
///
/// Timers show their value at [now] and do not count. Pictures are
/// decoded to at most [LiveUpdateImage.maxDimension] pixels on each side,
/// as the plugin stores them. A [LiveUpdateImage.network] picture is
/// requested with [NetworkImage] only for an https URL (else a placeholder
/// is drawn), without the plugin's checks of redirects and download size,
/// so preview only images you trust.
class LiveUpdatePreview extends StatelessWidget {
  /// Creates a preview of [content] on [surface].
  const LiveUpdatePreview({
    super.key,
    required this.content,
    required this.surface,
    this.now,
    this.stale,
    this.hideSensitiveContent = false,
    this.androidVersion = 16,
    this.appName = 'App',
    this.brightness = Brightness.dark,
    this.showDisclaimer = true,
  }) : assert(
         androidVersion < 30,
         'androidVersion is the Android release number, such as 16, not '
         'the API level.',
       );

  /// The content to show.
  final LiveUpdateContent content;

  /// Where to show it.
  final LiveUpdatePreviewSurface surface;

  /// The time timers and [stale] are computed for; defaults to
  /// [DateTime.now] when the preview is built. Pass a fixed time for
  /// golden tests.
  ///
  /// The content is drawn as if posted or updated at this time. On Android
  /// a notification posted before its countdown ends is removed when it
  /// ends, unless [AndroidLiveUpdateOptions.removeAtCountdownEnd] is
  /// `false` or [LiveUpdateContent.endedContent] replaces it first; the
  /// preview shows it without the timer instead.
  final DateTime? now;

  /// Whether the update is stale, so that its
  /// [LiveUpdateContent.endedContent] is shown when it has one (on Android
  /// without buttons, and removed instead with
  /// [AndroidLiveUpdateOptions.removeAtEnd]). Defaults to whether the time
  /// it goes stale is not after [now]: on iOS
  /// [IosLiveUpdateOptions.staleDate], else [LiveUpdateContent.endAt]; on
  /// Android [LiveUpdateContent.endAt].
  final bool? stale;

  /// Whether to show the device locked, with the user hiding sensitive
  /// content on the lock screen. [LiveUpdateContent.publicContent] is then
  /// shown when the content has one. Without it, Android shows only
  /// "Contents hidden" and iOS the full content. In place of the
  /// [LiveUpdateContent.endedContent] of an update that is [stale], Android
  /// always shows "Contents hidden", and iOS shows the title of the public
  /// content when there is one. With
  /// [AndroidLockScreenVisibility.secret] Android shows nothing on a secure
  /// lock screen, whatever the user's setting.
  final bool hideSensitiveContent;

  /// The Android release number, not the API level (16 and later: Live
  /// Update templates and promotion; 17 and later: metrics with
  /// `MetricStyle`).
  final int androidVersion;

  /// The app name in the header of the Android notification.
  final String appName;

  /// The appearance of the iOS Lock Screen and of the Android shade. The
  /// Dynamic Island is always dark.
  final Brightness brightness;

  /// Whether to show a line below the picture saying that it is
  /// approximate.
  final bool showDisclaimer;

  @override
  Widget build(BuildContext context) {
    final at = now ?? DateTime.now();
    // iOS goes stale at the stale date, Android at endAt.
    final isStale =
        stale ?? _staleAt(content.ios?.staleDate ?? content.endAt, at);
    final androidStale = stale ?? _staleAt(content.endAt, at);
    final picture = switch (surface) {
      LiveUpdatePreviewSurface.iosLockScreen => _IosLockScreen(
        state: _iosState(isStale),
        now: at,
        dark: brightness == Brightness.dark,
      ),
      LiveUpdatePreviewSurface.iosIslandCompact => _IosCompact(
        state: _iosState(isStale),
        now: at,
      ),
      LiveUpdatePreviewSurface.iosIslandMinimal => _IosMinimal(
        state: _iosState(isStale),
        now: at,
      ),
      LiveUpdatePreviewSurface.iosIslandExpanded => _IosExpanded(
        state: _iosState(isStale),
        now: at,
      ),
      LiveUpdatePreviewSurface.androidNotification ||
      LiveUpdatePreviewSurface.androidNotificationExpanded =>
        _AndroidNotification(
          state: _androidState(androidStale),
          removed: androidStale && (content.android?.removeAtEnd ?? false),
          expanded:
              surface == LiveUpdatePreviewSurface.androidNotificationExpanded,
          appName: appName,
          now: at,
          dark: brightness == Brightness.dark,
        ),
      LiveUpdatePreviewSurface.androidStatusBarChip => _AndroidChip(
        state: _androidState(androidStale),
        removed: androidStale && (content.android?.removeAtEnd ?? false),
        now: at,
      ),
    };
    final body = showDisclaimer
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [picture, const SizedBox(height: 6), const _Disclaimer()],
          )
        : picture;
    return Directionality(
      textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      // Its own text style, so that the app's theme doesn't change it.
      child: DefaultTextStyle(style: const TextStyle(), child: body),
    );
  }

  IosPreviewState _iosState(bool isStale) {
    if (isStale && content.endedContent != null) {
      return IosPreviewState.ended(content, hidden: hideSensitiveContent);
    }
    return hideSensitiveContent
        ? IosPreviewState.public(content)
        : IosPreviewState.of(content);
  }

  AndroidPreviewState _androidState(bool isStale) => AndroidPreviewState.of(
    content,
    version: androidVersion,
    hidden: hideSensitiveContent,
    ended: isStale,
  );

  static bool _staleAt(DateTime? at, DateTime now) =>
      at != null && !at.isAfter(now);
}

/// Every [LiveUpdatePreviewSurface] of one [content], each with its name,
/// and one line saying that the pictures are approximate.
class LiveUpdatePreviewGallery extends StatelessWidget {
  /// Creates a gallery of [content] on [surfaces].
  const LiveUpdatePreviewGallery({
    super.key,
    required this.content,
    this.surfaces = LiveUpdatePreviewSurface.values,
    this.now,
    this.stale,
    this.hideSensitiveContent = false,
    this.androidVersion = 16,
    this.appName = 'App',
    this.brightness = Brightness.dark,
    this.showDisclaimer = true,
    this.labelStyle,
  });

  /// The content to show.
  final LiveUpdateContent content;

  /// The surfaces to show, in this order.
  final List<LiveUpdatePreviewSurface> surfaces;

  /// See [LiveUpdatePreview.now].
  final DateTime? now;

  /// See [LiveUpdatePreview.stale].
  final bool? stale;

  /// See [LiveUpdatePreview.hideSensitiveContent].
  final bool hideSensitiveContent;

  /// See [LiveUpdatePreview.androidVersion].
  final int androidVersion;

  /// See [LiveUpdatePreview.appName].
  final String appName;

  /// See [LiveUpdatePreview.brightness].
  final Brightness brightness;

  /// Whether to show a line saying that the pictures are approximate.
  final bool showDisclaimer;

  /// The style of the surface names, merged onto the gallery's own 13 point
  /// gray text.
  final TextStyle? labelStyle;

  @override
  Widget build(BuildContext context) {
    final at = now ?? DateTime.now();
    return Directionality(
      textDirection: Directionality.maybeOf(context) ?? TextDirection.ltr,
      child: DefaultTextStyle(
        style: const TextStyle(fontSize: 13, color: Color(0xFF8E8E93)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showDisclaimer) ...[
              const _Disclaimer(),
              const SizedBox(height: 12),
            ],
            for (final surface in surfaces) ...[
              Text(_label(surface), style: labelStyle),
              const SizedBox(height: 6),
              LiveUpdatePreview(
                content: content,
                surface: surface,
                now: at,
                stale: stale,
                hideSensitiveContent: hideSensitiveContent,
                androidVersion: androidVersion,
                appName: appName,
                brightness: brightness,
                showDisclaimer: false,
              ),
              const SizedBox(height: 16),
            ],
          ],
        ),
      ),
    );
  }

  static String _label(LiveUpdatePreviewSurface surface) => switch (surface) {
    LiveUpdatePreviewSurface.iosLockScreen => 'iOS Lock Screen',
    LiveUpdatePreviewSurface.iosIslandCompact => 'Dynamic Island (compact)',
    LiveUpdatePreviewSurface.iosIslandMinimal => 'Dynamic Island (minimal)',
    LiveUpdatePreviewSurface.iosIslandExpanded => 'Dynamic Island (expanded)',
    LiveUpdatePreviewSurface.androidNotification => 'Android notification',
    LiveUpdatePreviewSurface.androidNotificationExpanded =>
      'Android notification (expanded)',
    LiveUpdatePreviewSurface.androidStatusBarChip => 'Android status bar chip',
  };
}

class _Disclaimer extends StatelessWidget {
  const _Disclaimer();

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    // Wraps instead of running wider than the pictures.
    constraints: const BoxConstraints(maxWidth: 400),
    child: const Text(
      'Approximate preview: the device shows it differently. Check it on a '
      'device.',
      style: TextStyle(fontSize: 11, color: Color(0xFF8E8E93)),
    ),
  );
}

// iOS ---------------------------------------------------------------------

const _white = Color(0xFFFFFFFF);
const _black = Color(0xFF000000);
const _iosBlue = Color(0xFF0A84FF);
const _islandSecondary = Color(0x99FFFFFF);

TextStyle _ios(double size, Color color, [FontWeight? weight]) =>
    TextStyle(fontSize: size, color: color, fontWeight: weight, height: 1.2);

/// Colors of the Lock Screen view (`LiveUpdatesPalette`).
class _Palette {
  _Palette(IosPreviewState s, {required bool dark})
    : tint = s.tint,
      background =
          s.background ??
          (dark ? const Color(0xD91C1C1E) : const Color(0xD9F2F2F7)),
      foreground = s.foreground ?? (dark ? _white : _black),
      secondary =
          s.foreground?.withValues(alpha: .7) ??
          (dark ? const Color(0x99FFFFFF) : const Color(0x993C3C43));

  final Color? tint;
  final Color background;
  final Color foreground;
  final Color secondary;

  Color get accent => tint ?? _iosBlue;
  Color get emphasis => tint ?? foreground;
}

class _IosLockScreen extends StatelessWidget {
  const _IosLockScreen({
    required this.state,
    required this.now,
    required this.dark,
  });

  final IosPreviewState state;
  final DateTime now;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final p = _Palette(state, dark: dark);
    final s = state;
    final gap = s.secondaryRow == null ? 10.0 : 6.0;
    final rows = <Widget>[
      ...switch (s.layout) {
        'standard' => [
          _StandardRow(state: s, palette: p, now: now),
          ?_secondaryRow(s, p, now),
        ],
        'timer' => [
          Row(
            children: [
              if (s.showThumbnail) ...[
                _Thumbnail(state: s, size: 40, tint: p.emphasis),
                const SizedBox(width: 12),
              ],
              Expanded(
                // The timer takes its width first; the title the rest.
                child: _RowLayout(
                  order: const [1, 0],
                  children: [
                    _TitleBlock(state: s, palette: p),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        s.timerText(now),
                        style: _ios(34, p.emphasis, FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ?_secondaryRow(s, p, now),
        ],
        'metrics' => [
          _Header(state: s, palette: p),
          _MetricsRow(state: s, palette: p, now: now, large: true),
        ],
        'stepper' => [
          _Header(state: s, palette: p),
          _StepperRow(state: s, palette: p),
        ],
        'journey' => [
          _Header(state: s, palette: p),
          _JourneyRow(state: s, palette: p, now: now),
        ],
        _ => [
          _CustomLayoutNote(
            'Custom layout "${s.layout}": check it with Xcode previews.',
            color: p.secondary,
          ),
        ],
      },
      if (s.actions.isNotEmpty) _Buttons(state: s, palette: p),
    ];
    return _Width(
      max: 370,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.background,
          borderRadius: BorderRadius.circular(22),
        ),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) SizedBox(height: gap),
                rows[i],
              ],
            ],
          ),
        ),
      ),
    );
  }

  static Widget? _secondaryRow(IosPreviewState s, _Palette p, DateTime now) =>
      switch (s.secondaryRow) {
        'metrics' => _MetricsRow(state: s, palette: p, now: now, inline: true),
        'stepper' => _StepperRow(state: s, palette: p),
        'journey' => _JourneyRow(state: s, palette: p, now: now),
        _ => null,
      };
}

class _StandardRow extends StatelessWidget {
  const _StandardRow({
    required this.state,
    required this.palette,
    required this.now,
  });

  final IosPreviewState state;
  final _Palette palette;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final p = palette;
    final trailing = s.lockScreenTrailingShown;
    final progress = s.progressAt(now);
    return Row(
      children: [
        if (s.showThumbnail) ...[
          _Thumbnail(state: s, size: 40, tint: p.emphasis),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              // A timer, icon or ring takes its width first and the title
              // the rest; text gives way to the title, as on the device.
              _RowLayout(
                order:
                    trailing != null &&
                        const {'timer', 'icon', 'progress'}.contains(trailing)
                    ? const [1, 0]
                    : const [0, 1],
                children: [
                  Text(
                    s.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _ios(17, p.foreground, FontWeight.w600),
                  ),
                  if (trailing != null)
                    _LockScreenItem(
                      state: s,
                      content: trailing,
                      palette: p,
                      now: now,
                    ),
                ],
              ),
              if (s.body case final body? when trailing != 'body') ...[
                SizedBox(height: s.isTall ? 2 : 4),
                Text(
                  body,
                  maxLines: s.bodyLines,
                  overflow: TextOverflow.ellipsis,
                  style: _ios(15, p.secondary),
                ),
              ],
              if (s.caption case final caption? when trailing != 'caption') ...[
                SizedBox(height: s.isTall ? 2 : 4),
                Text(
                  caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _ios(12, p.secondary),
                ),
              ],
              if (progress != null && s.secondaryRow != 'journey') ...[
                SizedBox(height: s.isTall ? 4 : 6),
                _LinearProgress(value: progress, color: p.accent),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _LockScreenItem extends StatelessWidget {
  const _LockScreenItem({
    required this.state,
    required this.content,
    required this.palette,
    required this.now,
  });

  final IosPreviewState state;
  final String content;
  final _Palette palette;
  final DateTime now;

  @override
  Widget build(BuildContext context) => switch (content) {
    'timer' => FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        state.timerText(now),
        style: _ios(17, palette.emphasis, FontWeight.w600),
      ),
    ),
    'icon' => _IslandIcon(state: state, size: 20, tint: palette.tint),
    _ => Text(
      state.text(content) ?? '',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: _ios(15, palette.emphasis, FontWeight.w600),
    ),
  };
}

class _Header extends StatelessWidget {
  const _Header({required this.state, required this.palette});

  final IosPreviewState state;
  final _Palette palette;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (state.showThumbnail) ...[
        _Thumbnail(state: state, size: 28, tint: palette.emphasis),
        const SizedBox(width: 10),
      ],
      Expanded(
        child: _TitleBlock(state: state, palette: palette),
      ),
    ],
  );
}

class _TitleBlock extends StatelessWidget {
  const _TitleBlock({required this.state, required this.palette});

  final IosPreviewState state;
  final _Palette palette;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      _line(state.title, _ios(17, palette.foreground, FontWeight.w600)),
      if (state.body case final body?) ...[
        const SizedBox(height: 2),
        _line(body, _ios(15, palette.secondary)),
      ],
      if (state.caption case final caption?) ...[
        const SizedBox(height: 2),
        _line(caption, _ios(12, palette.secondary)),
      ],
    ],
  );
}

/// [lines] 2 points apart in a column, or `null` without any.
Widget? _texts(List<Widget> lines) => lines.isEmpty
    ? null
    : Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final (i, line) in lines.indexed) ...[
            if (i > 0) const SizedBox(height: 2),
            line,
          ],
        ],
      );

Widget _line(String text, TextStyle style) =>
    Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);

class _MetricsRow extends StatelessWidget {
  const _MetricsRow({
    required this.state,
    required this.palette,
    required this.now,
    this.large = false,
    this.inline = false,
    this.island = false,
  });

  final IosPreviewState state;
  final _Palette palette;
  final DateTime now;
  final bool large;
  final bool inline;
  final bool island;

  @override
  Widget build(BuildContext context) {
    final label = island ? _islandSecondary : palette.secondary;
    final value = island ? _white : palette.foreground;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (i, m) in state.metrics.take(3).indexed) ...[
          if (i > 0) const SizedBox(width: 12),
          Expanded(
            child: inline
                ? Row(
                    children: [
                      Flexible(child: _line(m.label, _ios(12, label))),
                      const SizedBox(width: 4),
                      Flexible(
                        flex: 2,
                        child: _MetricValue(
                          metric: m,
                          now: now,
                          style: _ios(15, value, FontWeight.w600),
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _line(m.label, _ios(12, label)),
                      const SizedBox(height: 2),
                      _MetricValue(
                        metric: m,
                        now: now,
                        style: large
                            ? _ios(22, value, FontWeight.w600)
                            : _ios(17, value, FontWeight.w600),
                      ),
                    ],
                  ),
          ),
        ],
      ],
    );
  }
}

class _MetricValue extends StatelessWidget {
  const _MetricValue({
    required this.metric,
    required this.now,
    required this.style,
  });

  final LiveUpdateMetric metric;
  final DateTime now;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final unit = metric.unit;
    return Text.rich(
      TextSpan(
        text: metricText(metric, now, minutesSeconds: true),
        children: [
          if (unit != null)
            TextSpan(
              text: ' $unit',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w400),
            ),
        ],
      ),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

/// The value of [m] at [now] (`LiveUpdatesMetricValue`).
@visibleForTesting
///
/// With [minutesSeconds] a paused timer or stopwatch is shown in minutes and
/// seconds (`75:00`), as the iOS widget does.
String metricText(
  LiveUpdateMetric m,
  DateTime now, {
  bool minutesSeconds = false,
}) => switch ((m.kind, m.value)) {
  (LiveUpdateMetricKind.integer, final num n) => formatInteger(n),
  (LiveUpdateMetricKind.decimal, final num n) when n.isFinite => formatDecimal(
    n,
    m.fractionDigits ?? 1,
  ),
  (LiveUpdateMetricKind.timer, final DateTime end) => formatTimer(
    end: end,
    now: now,
  ),
  (LiveUpdateMetricKind.stopwatch, final DateTime start) => formatTimer(
    start: start,
    now: now,
  ),
  (
    LiveUpdateMetricKind.pausedTimer || LiveUpdateMetricKind.pausedStopwatch,
    final Duration d,
  ) =>
    minutesSeconds
        ? _minutesSeconds(d.isNegative ? Duration.zero : d)
        : formatDuration(d.isNegative ? Duration.zero : d),
  (_, final String s) => s,
  _ => '–',
};

String _minutesSeconds(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.state,
    required this.palette,
    this.island = false,
  });

  final IosPreviewState state;
  final _Palette palette;
  final bool island;

  @override
  Widget build(BuildContext context) {
    final steps = state.steps;
    if (steps == null || steps.labels.isEmpty) return const SizedBox.shrink();
    final total = steps.labels.length;
    final current = steps.current.clamp(0, total - 1);
    // At most 8 dots: a window around the current stage.
    final first = math.max(0, math.min(current - 3, total - 8));
    final last = math.min(total, first + 8);
    final accent = palette.accent;
    final off = (island ? _white : palette.foreground).withValues(alpha: .3);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        // Painted, so that the dots shrink instead of overflowing when
        // the preview is very narrow.
        SizedBox(
          height: 14,
          width: double.infinity,
          child: CustomPaint(
            painter: _StepsPainter(
              count: last - first,
              current: current - first,
              done: accent,
              todo: off,
              rtl: Directionality.of(context) == TextDirection.rtl,
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: _line(
                steps.labels[current],
                _ios(15, island ? _white : palette.foreground, FontWeight.w600),
              ),
            ),
            Text(
              '${current + 1}/$total',
              style: _ios(12, island ? _islandSecondary : palette.secondary),
            ),
          ],
        ),
      ],
    );
  }
}

class _StepsPainter extends CustomPainter {
  _StepsPainter({
    required this.count,
    required this.current,
    required this.done,
    required this.todo,
    required this.rtl,
  });

  final int count;
  final int current;
  final Color done;
  final Color todo;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    if (count == 0) return;
    // Dots of 9 (the current one 14) with lines between, smaller when the
    // dots alone do not fit.
    final natural = 9.0 * (count - 1) + 14;
    final scale = math.min(1.0, size.width / natural);
    final dots = [
      for (var i = 0; i < count; i++) (i == current ? 14 : 9) * scale,
    ];
    final gap = count > 1
        ? (size.width - dots.fold<double>(0, (a, b) => a + b)) / (count - 1)
        : 0.0;
    final y = size.height / 2;
    final paint = Paint();
    var x = 0.0;
    double at(double v) => rtl ? size.width - v : v;
    for (var i = 0; i < count; i++) {
      final color = i <= current ? done : todo;
      if (i > 0 && gap > 0) {
        canvas.drawRect(
          Rect.fromPoints(Offset(at(x - gap), y - 1.5), Offset(at(x), y + 1.5)),
          paint..color = color,
        );
      }
      canvas.drawCircle(
        Offset(at(x + dots[i] / 2), y),
        dots[i] / 2,
        paint..color = color,
      );
      x += dots[i] + gap;
    }
  }

  @override
  bool shouldRepaint(_StepsPainter old) =>
      old.count != count ||
      old.current != current ||
      old.done != done ||
      old.todo != todo ||
      old.rtl != rtl;
}

class _JourneyRow extends StatelessWidget {
  const _JourneyRow({
    required this.state,
    required this.palette,
    required this.now,
    this.island = false,
  });

  final IosPreviewState state;
  final _Palette palette;
  final DateTime now;
  final bool island;

  @override
  Widget build(BuildContext context) {
    final j = state.journey;
    if (j == null) return const SizedBox.shrink();
    Widget end(String place, String? detail, CrossAxisAlignment align) =>
        Column(
          crossAxisAlignment: align,
          mainAxisSize: MainAxisSize.min,
          children: [
            _line(
              place,
              _ios(17, island ? _white : palette.foreground, FontWeight.w600),
            ),
            if (detail != null)
              _line(
                detail,
                _ios(12, island ? _islandSecondary : palette.secondary),
              ),
          ],
        );
    // The places take their width (each at most half of what the bar
    // leaves) and the bar the rest, at least 40.
    return _RowLayout(
      order: const [0, 2, 1],
      gap: 10,
      fill: 1,
      minFill: 40,
      halfCaps: true,
      children: [
        end(j.from, j.fromDetail, CrossAxisAlignment.start),
        _LinearProgress(
          value: state.progressAt(now) ?? 0,
          color: palette.accent,
        ),
        end(j.to, j.toDetail, CrossAxisAlignment.end),
      ],
    );
  }
}

class _Buttons extends StatelessWidget {
  const _Buttons({required this.state, required this.palette});

  final IosPreviewState state;
  final _Palette palette;

  @override
  Widget build(BuildContext context) {
    // A button background fills the buttons, with white text by default.
    final fill =
        state.buttonBackground ?? palette.accent.withValues(alpha: .18);
    // A fully transparent fill (the alpha byte the widget gets is 0) shows
    // only the border: its color, else the accent, for the text.
    final clear = switch (state.buttonBackground) {
      final fill? => fill.toARGB32() >>> 24 == 0,
      _ => false,
    };
    final text =
        state.buttonForeground ??
        (clear ? state.buttonBorder ?? palette.accent : null) ??
        (state.buttonBackground != null ? _white : palette.accent);
    return Row(
      children: [
        for (final (i, a) in state.actions.indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Container(
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: fill,
                // Bordered buttons are capsules on the device.
                borderRadius: BorderRadius.circular(
                  state.buttonBorder == null ? 8 : 17,
                ),
                border: switch (state.buttonBorder) {
                  final color? => Border.all(
                    color: color,
                    width: state.buttonBorderWidth,
                  ),
                  _ => null,
                },
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // The icon gives way first when the button is narrow.
                  if ((a.iosIcon ?? a.icon) case final icon?)
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsetsDirectional.only(end: 4),
                        child: _IconGlyph(icon: icon, size: 16, color: text),
                      ),
                    ),
                  Flexible(
                    child: _line(a.title, _ios(15, text, FontWeight.w500)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// The compact Dynamic Island.
class _IosCompact extends StatelessWidget {
  const _IosCompact({required this.state, required this.now});

  final IosPreviewState state;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final s = state;
    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: _IslandShape(
        radius: 19,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: SizedBox(
          height: 37,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _IslandItem(
                state: s,
                content: s.pick(s.compactLeading, const ['icon']),
                now: now,
              ),
              // The camera.
              const SizedBox(width: 120),
              _IslandItem(
                state: s,
                content: s.pick(s.compactTrailing, const [
                  'progress',
                  'timer',
                  'title',
                ]),
                now: now,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _IosMinimal extends StatelessWidget {
  const _IosMinimal({required this.state, required this.now});

  final IosPreviewState state;
  final DateTime now;

  @override
  Widget build(BuildContext context) => Container(
    width: 37,
    height: 37,
    alignment: Alignment.center,
    decoration: const BoxDecoration(color: _black, shape: BoxShape.circle),
    child: _IslandItem(state: state, content: state.minimalShown, now: now),
  );
}

class _IosExpanded extends StatelessWidget {
  const _IosExpanded({required this.state, required this.now});

  final IosPreviewState state;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final s = state;
    final tint = s.tint ?? _white;
    final palette = _IslandPalette(s);
    final leading = s.expandedLeadingShown;
    final trailingChoice = s.expandedTrailingShown;
    final Widget? trailing;
    if (trailingChoice != null && trailingChoice != 'timer') {
      trailing = _IslandItem(
        state: s,
        content: trailingChoice,
        now: now,
        large: true,
      );
    } else if (s.hasTimer &&
        (trailingChoice == 'timer' || leading != 'timer')) {
      trailing = Text(s.timerText(now), style: _ios(17, tint, FontWeight.w600));
    } else if (s.progress case final p? when leading != 'progress') {
      trailing = Text(
        '${(p * 100).round()}%',
        style: _ios(17, tint, FontWeight.w600),
      );
    } else {
      trailing = null;
    }
    final sides = [leading, trailingChoice];
    // The body and caption are 2 points apart, as on the Lock Screen. With
    // a caption below it, the body keeps to two lines unless bodyMaxLines;
    // with buttons and a caption or the progress bar, to one.
    final caption = sides.contains('caption') ? null : s.caption;
    final progress = sides.contains('progress') ? null : s.progressAt(now);
    final bodyLines =
        s.bodyMaxLines ??
        (s.actions.isNotEmpty && (caption != null || progress != null)
            ? 1
            : caption == null
            ? null
            : 2);
    final texts = _texts([
      if (s.body case final body? when !sides.contains('body'))
        Text(
          body,
          maxLines: bodyLines,
          overflow: bodyLines == null ? null : TextOverflow.ellipsis,
          style: _ios(15, _islandSecondary),
        ),
      if (caption != null) _line(caption, _ios(12, _islandSecondary)),
    ]);
    final bottom = <Widget>[
      ...switch (s.layout) {
        'metrics' => [
          _MetricsRow(state: s, palette: palette, now: now, island: true),
        ],
        'stepper' => [_StepperRow(state: s, palette: palette, island: true)],
        'journey' => [
          _JourneyRow(state: s, palette: palette, now: now, island: true),
        ],
        _ when s.secondaryRow == 'metrics' => [
          _MetricsRow(state: s, palette: palette, now: now, island: true),
        ],
        _ when s.secondaryRow == 'stepper' => [
          _StepperRow(state: s, palette: palette, island: true),
        ],
        _ when s.secondaryRow == 'journey' => [
          _JourneyRow(state: s, palette: palette, now: now, island: true),
        ],
        _ => [
          ?texts,
          if (progress != null)
            _LinearProgress(
              value: progress,
              color: palette.accent,
              track: _islandSecondary,
            ),
        ],
      },
      if (s.actions.isNotEmpty) _Buttons(state: s, palette: palette),
    ];
    return _Width(
      max: 370,
      child: _IslandShape(
        radius: 44,
        padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                switch (leading) {
                  null ||
                  'icon' => _IslandIcon(state: s, size: 40, tint: s.tint),
                  final choice => Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 72),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: _IslandItem(
                          state: s,
                          content: choice,
                          now: now,
                          large: true,
                        ),
                      ),
                    ),
                  ),
                },
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    s.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: _ios(17, _white, FontWeight.w600),
                  ),
                ),
                if (trailing != null) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 96),
                      child: FittedBox(fit: BoxFit.scaleDown, child: trailing),
                    ),
                  ),
                ],
              ],
            ),
            for (final row in bottom) ...[const SizedBox(height: 6), row],
          ],
        ),
      ),
    );
  }
}

/// The Dynamic Island keeps its own dark colors: only the accent applies.
class _IslandPalette extends _Palette {
  _IslandPalette(super.s) : super(dark: true);

  @override
  Color get foreground => _white;

  @override
  Color get secondary => _islandSecondary;
}

class _IslandShape extends StatelessWidget {
  const _IslandShape({
    required this.radius,
    required this.padding,
    required this.child,
  });

  final double radius;
  final EdgeInsets padding;
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: _black,
      borderRadius: BorderRadius.circular(radius),
    ),
    child: Padding(padding: padding, child: child),
  );
}

/// One small item of the Dynamic Island (`LiveUpdatesIslandItem`).
class _IslandItem extends StatelessWidget {
  const _IslandItem({
    required this.state,
    required this.content,
    required this.now,
    this.large = false,
  });

  final IosPreviewState state;
  final String? content;
  final DateTime now;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final tint = state.tint ?? _white;
    final size = large ? 17.0 : 14.0;
    return switch (content) {
      'progress' when state.hasProgress => _CircularProgress(
        value: state.progressAt(now) ?? 0,
        color: state.tint ?? _iosBlue,
        size: large ? 36 : 20,
      ),
      'timer' => ConstrainedBox(
        constraints: BoxConstraints(maxWidth: large ? 72 : 52),
        child: Text(
          state.timerText(now),
          maxLines: 1,
          style: _ios(size, tint, FontWeight.w600),
        ),
      ),
      'icon' => _IslandIcon(
        state: state,
        size: large ? 40 : 22,
        tint: state.tint,
      ),
      final String text? when state.text(text) != null => ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 64),
        child: _line(state.text(text)!, _ios(size, tint, FontWeight.w600)),
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

// Shared pieces -------------------------------------------------------------

/// Keeps [child] at most [max] wide, and as wide as that when it can be.
///
/// No LayoutBuilder, so that the preview also works where intrinsic sizes
/// are asked for, as in a dialog; heights are measured at the width the
/// child gets.
class _Width extends SingleChildRenderObjectWidget {
  const _Width({required this.max, required Widget super.child});

  final double max;

  @override
  _RenderWidth createRenderObject(BuildContext context) => _RenderWidth(max);

  @override
  void updateRenderObject(BuildContext context, _RenderWidth renderObject) {
    renderObject.max = max;
  }
}

class _RenderWidth extends RenderProxyBox {
  _RenderWidth(this._max);

  double _max;
  set max(double value) {
    if (value == _max) return;
    _max = value;
    markNeedsLayout();
  }

  double _width(double maxWidth) =>
      maxWidth.isFinite ? math.min(maxWidth, _max) : _max;

  @override
  double computeMinIntrinsicWidth(double height) => _max;

  @override
  double computeMaxIntrinsicWidth(double height) => _max;

  @override
  double computeMinIntrinsicHeight(double width) =>
      super.computeMinIntrinsicHeight(_width(width));

  @override
  double computeMaxIntrinsicHeight(double width) =>
      super.computeMaxIntrinsicHeight(_width(width));

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final width = constraints.constrainWidth(_width(constraints.maxWidth));
    final size =
        child?.getDryLayout(BoxConstraints.tightFor(width: width)) ??
        Size(width, 0);
    return constraints.constrain(size);
  }

  @override
  void performLayout() {
    final width = constraints.constrainWidth(_width(constraints.maxWidth));
    final child = this.child;
    if (child == null) {
      size = constraints.constrain(Size(width, 0));
      return;
    }
    child.layout(
      BoxConstraints.tightFor(width: width).copyWith(
        minHeight: constraints.minHeight,
        maxHeight: constraints.maxHeight,
      ),
      parentUsesSize: true,
    );
    size = constraints.constrain(child.size);
  }
}

/// A row whose children take their natural width in [order] (each at most
/// what is left), so that the first in [order] has priority. The child at
/// [fill] instead takes the rest (at least [minFill]); with [halfCaps] the
/// others take at most half of what the fill leaves. Without a fill, the
/// last child is placed at the end of the row. Children are centered
/// vertically. No LayoutBuilder, so that intrinsic sizes can be asked for.
class _RowLayout extends MultiChildRenderObjectWidget {
  const _RowLayout({
    required this.order,
    required super.children,
    this.gap = 8,
    this.fill,
    this.minFill = 0,
    this.halfCaps = false,
  });

  final List<int> order;
  final double gap;
  final int? fill;
  final double minFill;
  final bool halfCaps;

  @override
  _RenderRowLayout createRenderObject(BuildContext context) => _RenderRowLayout(
    order: order,
    gap: gap,
    fill: fill,
    minFill: minFill,
    halfCaps: halfCaps,
    rtl: Directionality.of(context) == TextDirection.rtl,
  );

  @override
  void updateRenderObject(BuildContext context, _RenderRowLayout r) {
    r
      ..order = order
      ..gap = gap
      ..fill = fill
      ..minFill = minFill
      ..halfCaps = halfCaps
      ..rtl = Directionality.of(context) == TextDirection.rtl
      ..markNeedsLayout();
  }
}

class _RowLayoutParentData extends ContainerBoxParentData<RenderBox> {}

class _RenderRowLayout extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _RowLayoutParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _RowLayoutParentData> {
  _RenderRowLayout({
    required this.order,
    required this.gap,
    required this.fill,
    required this.minFill,
    required this.halfCaps,
    required this.rtl,
  });

  List<int> order;
  double gap;
  int? fill;
  double minFill;
  bool halfCaps;
  bool rtl;

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _RowLayoutParentData) {
      child.parentData = _RowLayoutParentData();
    }
  }

  List<RenderBox> get _children {
    final list = <RenderBox>[];
    var child = firstChild;
    while (child != null) {
      list.add(child);
      child = childAfter(child);
    }
    return list;
  }

  /// The children's sizes for [constraints], laid out (or measured with
  /// [dry]) in [order].
  List<Size> _sizes(BoxConstraints constraints, {required bool dry}) {
    final children = _children;
    final n = children.length;
    final sizes = List<Size>.filled(n, Size.zero);
    final fillIndex = fill != null && fill! < n ? fill : null;
    final gaps = gap * math.max(0, n - 1);
    final width = constraints.maxWidth;
    final bounded = width.isFinite;
    final reserve = fillIndex == null ? 0.0 : minFill;
    var left = bounded
        ? math.max(0.0, width - gaps - reserve)
        : double.infinity;
    final cap = halfCaps && bounded && fillIndex != null ? left / 2 : left;
    Size measure(RenderBox child, BoxConstraints c) {
      if (dry) return child.getDryLayout(c);
      child.layout(c, parentUsesSize: true);
      return child.size;
    }

    for (final i in order) {
      if (i >= n || i == fillIndex) continue;
      final size = measure(
        children[i],
        BoxConstraints(
          maxWidth: math.min(left, cap),
          maxHeight: constraints.maxHeight,
        ),
      );
      sizes[i] = size;
      if (bounded) left = math.max(0.0, left - size.width);
    }
    if (fillIndex != null) {
      final rest = bounded ? left + reserve : minFill;
      sizes[fillIndex] = measure(
        children[fillIndex],
        BoxConstraints(
          minWidth: rest,
          maxWidth: rest,
          maxHeight: constraints.maxHeight,
        ),
      );
    }
    for (var i = 0; i < n; i++) {
      if (order.contains(i) || i == fillIndex) continue;
      // Children left out of [order] are laid out with no width.
      sizes[i] = measure(children[i], const BoxConstraints(maxWidth: 0));
    }
    return sizes;
  }

  Size _sizeFor(BoxConstraints constraints, List<Size> sizes) {
    final natural =
        sizes.fold<double>(0, (sum, s) => sum + s.width) +
        gap * math.max(0, sizes.length - 1);
    final height = sizes.fold<double>(0, (h, s) => math.max(h, s.height));
    return constraints.constrain(
      Size(
        constraints.maxWidth.isFinite ? constraints.maxWidth : natural,
        height,
      ),
    );
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) =>
      _sizeFor(constraints, _sizes(constraints, dry: true));

  @override
  void performLayout() {
    final sizes = _sizes(constraints, dry: false);
    size = _sizeFor(constraints, sizes);
    final children = _children;
    final n = children.length;
    final fillIndex = fill != null && fill! < n ? fill! : null;
    // Up to the fill (or all but the last) from the start, the rest from
    // the end.
    final split = fillIndex ?? math.max(0, n - 2);
    var x = 0.0;
    for (var i = 0; i <= split && i < n; i++) {
      _place(children[i], sizes[i], x);
      x += sizes[i].width + gap;
    }
    var end = size.width;
    for (var i = n - 1; i > split; i--) {
      end -= sizes[i].width;
      _place(children[i], sizes[i], end);
      end -= gap;
    }
  }

  void _place(RenderBox child, Size childSize, double x) {
    final dx = rtl ? size.width - x - childSize.width : x;
    (child.parentData! as _RowLayoutParentData).offset = Offset(
      dx,
      (size.height - childSize.height) / 2,
    );
  }

  @override
  double computeMinIntrinsicWidth(double height) => 0;

  @override
  double computeMaxIntrinsicWidth(double height) {
    final children = _children;
    final n = children.length;
    final fillIndex = fill != null && fill! < n ? fill : null;
    var widest = 0.0;
    var sum = 0.0;
    for (final i in order) {
      if (i >= n || i == fillIndex) continue;
      final w = children[i].getMaxIntrinsicWidth(height);
      widest = math.max(widest, w);
      sum += w;
    }
    final fillWidth = fillIndex == null
        ? 0.0
        : math.max(minFill, children[fillIndex].getMaxIntrinsicWidth(height));
    // With half caps, each item gets at most half of what the fill leaves.
    final items = halfCaps && fillIndex != null ? 2 * widest : sum;
    return items + fillWidth + gap * math.max(0, n - 1);
  }

  @override
  double computeMinIntrinsicHeight(double width) => _sizeFor(
    BoxConstraints(maxWidth: width),
    _sizes(BoxConstraints(maxWidth: width), dry: true),
  ).height;

  @override
  double computeMaxIntrinsicHeight(double width) =>
      computeMinIntrinsicHeight(width);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);
}

class _LinearProgress extends StatelessWidget {
  const _LinearProgress({required this.value, required this.color, this.track});

  final double value;
  final Color color;
  final Color? track;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(2),
    child: SizedBox(
      height: 4,
      width: double.infinity,
      child: ColoredBox(
        color: (track ?? const Color(0xFF8E8E93)).withValues(alpha: .3),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: FractionallySizedBox(
            widthFactor: value.clamp(0, 1),
            heightFactor: 1,
            child: ColoredBox(color: color),
          ),
        ),
      ),
    ),
  );
}

class _CircularProgress extends StatelessWidget {
  const _CircularProgress({
    required this.value,
    required this.color,
    required this.size,
  });

  final double value;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _RingPainter(value.clamp(0, 1), color)),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.color);

  final double value;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide / 8;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      paint..color = color.withValues(alpha: .3),
    );
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * value,
      false,
      paint..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color;
}

/// Lock Screen thumbnail: the image, else the icon.
class _Thumbnail extends StatelessWidget {
  const _Thumbnail({required this.state, required this.size, this.tint});

  final IosPreviewState state;
  final double size;
  final Color? tint;

  @override
  Widget build(BuildContext context) =>
      _Picture.maybe(state.image, size, circle: state.circleImage) ??
      _IconGlyph(
        icon: state.iosIcon ?? state.icon,
        size: size,
        color: tint,
        circle: state.circleImage,
      );
}

/// Dynamic Island icon: the island icon, else the image, else the icon.
class _IslandIcon extends StatelessWidget {
  const _IslandIcon({required this.state, required this.size, this.tint});

  final IosPreviewState state;
  final double size;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final circle = state.circleImage;
    if (state.islandIcon case final icon?) {
      return _IconGlyph(icon: icon, size: size, color: tint, circle: circle);
    }
    return _Picture.maybe(state.image, size, circle: circle) ??
        _IconGlyph(
          icon: state.iosIcon ?? state.icon,
          size: size,
          color: tint,
          circle: circle,
        );
  }
}

/// A [LiveUpdateImage] clipped to a rounded square, or with [circle] to a
/// circle ([LiveUpdateContent.imageShape]): assets, bytes and https images
/// are drawn, decoded to at most [LiveUpdateImage.maxDimension] pixels on
/// each side as the plugin stores them; files and other URLs are a
/// placeholder ([maybe] is `null` only without an image).
class _Picture extends StatelessWidget {
  const _Picture._(this.image, this.size, this.circle);

  // A file would need dart:io, which the preview does not use so that it
  // also runs on the web: it is drawn as a placeholder of the same size.
  static _Picture? maybe(
    LiveUpdateImage? image,
    double size, {
    bool circle = false,
  }) => image == null ? null : _Picture._(image, size, circle);

  final LiveUpdateImage image;
  final double size;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final placeholder = _IconGlyph(icon: null, size: size, color: null);
    Widget error(BuildContext _, Object _, StackTrace? _) => placeholder;
    final ImageProvider? provider = switch (image) {
      LiveUpdateImage(:final assetName?) => AssetImage(assetName),
      LiveUpdateImage(:final bytes?) => MemoryImage(bytes),
      // The plugin downloads only over https.
      LiveUpdateImage(:final url?) when url.isScheme('https') => NetworkImage(
        url.toString(),
      ),
      _ => null,
    };
    final picture = provider == null
        ? placeholder
        : Image(
            // Scaled to fit maxDimension, as the plugin stores pictures,
            // which also bounds the memory a large picture takes.
            image: ResizeImage(
              provider,
              width: image.maxDimension,
              height: image.maxDimension,
              policy: ResizeImagePolicy.fit,
            ),
            fit: BoxFit.cover,
            errorBuilder: error,
          );
    final square = SizedBox.square(dimension: size, child: picture);
    return circle
        ? ClipOval(child: square)
        : ClipRRect(borderRadius: BorderRadius.circular(8), child: square);
  }
}

/// An icon: a Flutter asset is drawn (with [circle], filling a circle, as
/// iOS does for picture icons with [LiveUpdateContent.imageShape]); a
/// system symbol or an app resource, which Flutter cannot draw, is a round
/// badge with its first letter.
class _IconGlyph extends StatelessWidget {
  const _IconGlyph({
    required this.icon,
    required this.size,
    this.color,
    this.circle = false,
  });

  final LiveUpdateIcon? icon;
  final double size;
  final Color? color;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final tint = color ?? _iosBlue;
    final name = icon?.symbolName ?? icon?.name ?? '';
    final badge = Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: .25),
        shape: BoxShape.circle,
      ),
      child: Text(
        name.isEmpty ? '' : name.substring(0, 1).toUpperCase(),
        style: TextStyle(
          fontSize: size * .5,
          color: tint,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
    if (icon?.assetName case final asset?) {
      final picture = SizedBox.square(
        dimension: size,
        child: Image.asset(
          asset,
          fit: circle ? BoxFit.cover : BoxFit.contain,
          errorBuilder: (_, _, _) => badge,
        ),
      );
      return circle ? ClipOval(child: picture) : picture;
    }
    return badge;
  }
}

class _CustomLayoutNote extends StatelessWidget {
  const _CustomLayoutNote(this.text, {required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 400),
    child: Text(
      text,
      style: TextStyle(fontSize: 13, color: color, fontStyle: FontStyle.italic),
    ),
  );
}

// Android -------------------------------------------------------------------

const _androidAccent = Color(0xFF6750A4);

class _AndroidColors {
  _AndroidColors({required bool dark, Color? accent})
    : card = dark ? const Color(0xFF2B2930) : const Color(0xFFF7F2FA),
      text = dark ? const Color(0xFFE6E0E9) : const Color(0xFF1D1B20),
      secondary = dark ? const Color(0xFFCAC4D0) : const Color(0xFF49454F),
      accent = accent ?? (dark ? const Color(0xFFD0BCFF) : _androidAccent);

  final Color card;
  final Color text;
  final Color secondary;
  final Color accent;
}

class _AndroidNotification extends StatelessWidget {
  const _AndroidNotification({
    required this.state,
    required this.removed,
    required this.expanded,
    required this.appName,
    required this.now,
    required this.dark,
  });

  final AndroidPreviewState state;
  final bool removed;
  final bool expanded;
  final String appName;
  final DateTime now;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final c = state.content;
    final android = c.android;
    final colors = _AndroidColors(
      dark: dark,
      accent: android?.color ?? c.color,
    );
    final time = state.headerTime(now);
    // Android 16 and 17 show the sub text in the header (Android 17 in the
    // title line), above the content text; a long one is cut, not the time.
    final header = state.contentsHidden
        ? appName
        : [appName, ?state.subText].join(' · ');
    final headerTime = state.contentsHidden ? null : time;
    final lines = state.lines;
    final bigText = expanded && !state.styled && lines.length >= 2;
    final actions = state.ended || state.contentsHidden
        ? const <LiveUpdateAction>[]
        : c.actions.take(3).toList();
    final picture = _Picture.maybe(
      c.image,
      40,
      circle: c.imageShape == LiveUpdateImageShape.circle,
    );
    final progress = state.progressAt(now);
    Widget content;
    if (removed || state.secret) {
      return _CustomLayoutNote(
        removed
            ? 'Removed at endAt (AndroidLiveUpdateOptions.removeAtEnd).'
            : 'Not shown on the lock screen '
                  '(AndroidLockScreenVisibility.secret).',
        color: colors.secondary,
      );
    }
    if (state.contentsHidden) {
      content = _line('Contents hidden', _ios(14, colors.secondary));
    } else if (android?.customLayout != null) {
      content = _CustomLayoutNote(
        'Custom layout: check it with the Android Studio layout preview.',
        color: colors.secondary,
      );
    } else {
      content = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _line(c.title, _ios(15, colors.text, FontWeight.w500)),
                    if (bigText)
                      Text(lines.join('\n'), style: _ios(14, colors.secondary))
                    else if (state.contentText case final text?)
                      Text(
                        text,
                        // Fewer lines next to a progress bar: two with
                        // Android 16+'s progress style, else one.
                        maxLines: !expanded
                            ? 1
                            : progress == null
                            ? 4
                            : state.styled
                            ? 2
                            : 1,
                        overflow: TextOverflow.ellipsis,
                        style: _ios(14, colors.secondary),
                      ),
                  ],
                ),
              ),
              if (picture != null && !state.metricStyle) ...[
                const SizedBox(width: 12),
                picture,
              ],
            ],
          ),
          if (state.metricStyle) ...[
            const SizedBox(height: 10),
            _AndroidMetrics(state: state, colors: colors, now: now),
          ] else if (progress != null) ...[
            const SizedBox(height: 10),
            state.styled
                ? _AndroidProgressStyle(
                    state: state,
                    value: progress,
                    colors: colors,
                  )
                : _LinearProgress(
                    value: progress,
                    color: colors.accent,
                    track: colors.secondary,
                  ),
          ],
        ],
      );
    }
    return _Width(
      max: 400,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.card,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  _AndroidSmallIcon(state: state, size: 18, colors: colors),
                  const SizedBox(width: 8),
                  Flexible(child: _line(header, _ios(12, colors.secondary))),
                  if (headerTime != null)
                    Text(' · $headerTime', style: _ios(12, colors.secondary)),
                ],
              ),
              const SizedBox(height: 8),
              content,
              if (expanded && actions.isNotEmpty) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    for (final (i, a) in actions.indexed) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          height: 36,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: colors.accent.withValues(alpha: .16),
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: _line(
                            a.title,
                            _ios(14, colors.accent, FontWeight.w500),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _AndroidSmallIcon extends StatelessWidget {
  const _AndroidSmallIcon({
    required this.state,
    required this.size,
    required this.colors,
    this.onChip = false,
  });

  final AndroidPreviewState state;
  final double size;
  final _AndroidColors colors;
  final bool onChip;

  @override
  Widget build(BuildContext context) {
    final icon = state.content.android?.smallIcon ?? state.content.icon;
    // Android has no system symbols: the default icon is shown.
    final shown = icon?.symbolName != null ? null : icon;
    return _IconGlyph(
      icon: shown,
      size: size,
      color: onChip ? _white : colors.accent,
    );
  }
}

/// The limits the Android builder applies to segments and points.
const _maxProgressParts = 20;
const _maxSegmentLength = 10000;

/// Android 16 `ProgressStyle`: segments (and stages) with points.
class _AndroidProgressStyle extends StatelessWidget {
  const _AndroidProgressStyle({
    required this.state,
    required this.value,
    required this.colors,
  });

  final AndroidPreviewState state;
  final double value;
  final _AndroidColors colors;

  @override
  Widget build(BuildContext context) {
    final android = state.content.android;
    final segments = <(double, Color?)>[
      for (final s
          in (android?.progressSegments ?? const <AndroidProgressSegment>[])
              .take(_maxProgressParts))
        (s.length.clamp(1, _maxSegmentLength).toDouble(), s.color),
    ];
    final rawPoints = android?.progressPoints ?? const <AndroidProgressPoint>[];
    final points = <(double, Color?)>[
      for (final p in rawPoints.take(_maxProgressParts))
        if (p.position.isFinite) (p.position.clamp(0, 1).toDouble(), p.color),
    ];
    if (segments.isEmpty &&
        state.stepCount >= 2 &&
        state.stepCount - 1 <= _maxProgressParts &&
        rawPoints.isEmpty) {
      for (var i = 1; i < state.stepCount; i++) {
        segments.add((1, null));
        points.add((i / (state.stepCount - 1), null));
      }
    }
    if (segments.isEmpty) segments.add((1, null));
    final total = segments.fold<double>(0, (sum, s) => sum + s.$1);
    return SizedBox(
      height: 12,
      width: double.infinity,
      child: CustomPaint(
        painter: _ProgressStylePainter(
          segments: [
            for (final (length, color) in segments)
              (length / total, color ?? colors.accent),
          ],
          points: [
            for (final (at, color) in points) (at, color ?? colors.accent),
          ],
          value: value,
          rtl: Directionality.of(context) == TextDirection.rtl,
        ),
      ),
    );
  }
}

class _ProgressStylePainter extends CustomPainter {
  _ProgressStylePainter({
    required this.segments,
    required this.points,
    required this.value,
    required this.rtl,
  });

  /// Each segment's share of the bar and its color.
  final List<(double, Color)> segments;
  final List<(double, Color)> points;
  final double value;

  /// Whether the bar runs from right to left.
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final width = size.width;
    if (rtl) {
      canvas
        ..save()
        ..translate(width, 0)
        ..scale(-1, 1);
    }
    final paint = Paint();
    var start = 0.0;
    for (final (share, color) in segments) {
      final from = start;
      start += share;
      final left = width * from + 1;
      final right = math.max(left, width * start - 1);
      final bar = Rect.fromLTRB(left, 4, right, 8);
      canvas.drawRRect(
        RRect.fromRectAndRadius(bar, const Radius.circular(2)),
        paint..color = color.withValues(alpha: .3),
      );
      final filled = ((value - from) / share).clamp(0.0, 1.0);
      if (filled > 0) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTRB(left, 4, left + (right - left) * filled, 8),
            const Radius.circular(2),
          ),
          paint..color = color,
        );
      }
    }
    for (final (at, color) in points) {
      final x = (width * at).clamp(4.0, math.max(4.0, width - 4)).toDouble();
      canvas.drawCircle(Offset(x, 6), 4, paint..color = color);
    }
    if (rtl) canvas.restore();
  }

  @override
  bool shouldRepaint(_ProgressStylePainter old) =>
      old.value != value ||
      old.rtl != rtl ||
      !_sameParts(old.segments, segments) ||
      !_sameParts(old.points, points);

  static bool _sameParts(List<(double, Color)> a, List<(double, Color)> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Android 17 `MetricStyle`: up to three labeled values.
class _AndroidMetrics extends StatelessWidget {
  const _AndroidMetrics({
    required this.state,
    required this.colors,
    required this.now,
  });

  final AndroidPreviewState state;
  final _AndroidColors colors;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final metrics = state.styledMetrics;
    final critical = state.content.criticalMetric;
    return Row(
      children: [
        for (final (n, (i, m)) in metrics.indexed) ...[
          if (n > 0) const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _line(
                  [metricText(m, now), ?m.unit].join(' '),
                  _ios(
                    i == critical ? 18 : 16,
                    i == critical ? colors.accent : colors.text,
                    FontWeight.w600,
                  ),
                ),
                _line(m.label, _ios(12, colors.secondary)),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _AndroidChip extends StatelessWidget {
  const _AndroidChip({
    required this.state,
    required this.removed,
    required this.now,
  });

  final AndroidPreviewState state;
  final bool removed;
  final DateTime now;

  /// Android 17 `MetricStyle` shows the critical metric in the chip.
  String? _criticalMetric(LiveUpdateContent c) {
    if (!state.metricStyle) return null;
    for (final (i, m) in state.styledMetrics) {
      if (i == c.criticalMetric) return [metricText(m, now), ?m.unit].join(' ');
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final colors = _AndroidColors(
      dark: true,
      accent: state.content.android?.color ?? state.content.color,
    );
    if (removed || !state.promotable) {
      return _CustomLayoutNote(
        removed || state.ended || state.secret
            ? 'No status bar chip for this state.'
            : 'Not promoted, so no status bar chip: promotion needs '
                  'Android 16, AndroidLiveUpdateMode.liveUpdate, a title and '
                  'no custom layout.',
        color: colors.secondary,
      );
    }
    final c = state.content;
    // With the contents hidden only the icon is left.
    final text = state.contentsHidden
        ? null
        : c.android?.shortCriticalText ??
              _criticalMetric(c) ??
              (state.metricStyle ? null : state.pausedTimer) ??
              state.chronometer(now);
    // Bounded, so that the text can shrink in a narrow space.
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 160),
      child: Container(
        height: 26,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: c.android?.color ?? c.color ?? _androidAccent,
          borderRadius: BorderRadius.circular(13),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _AndroidSmallIcon(
              state: state,
              size: 16,
              colors: colors,
              onChip: true,
            ),
            if (text != null) ...[
              const SizedBox(width: 4),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 96),
                  child: _line(text, _ios(13, _white, FontWeight.w600)),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
