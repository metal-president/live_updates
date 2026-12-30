import 'dart:typed_data';
import 'dart:ui' show Color;

import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:meta/meta.dart';

import 'content_check.dart';
import 'log_id.dart';

// All model classes are `final` so that new optional fields can be added in
// minor releases without breaking code that would otherwise implement them.

/// Content shown by a live update on every platform.
@immutable
final class LiveUpdateContent {
  /// Creates live update content.
  const LiveUpdateContent({
    required this.title,
    this.body,
    this.caption,
    this.progress,
    this.icon,
    this.color,
    this.route,
    this.image,
    this.imageShape = LiveUpdateImageShape.standard,
    this.actions = const [],
    this.timer,
    this.metrics = const [],
    @experimental this.criticalMetric,
    this.steps,
    this.journey,
    this.extra = const {},
    this.extraImages = const {},
    this.publicContent,
    this.endAt,
    this.endedContent,
    this.alert,
    this.ios,
    this.android,
  }) : assert(progress == null || (progress >= 0 && progress <= 1)),
       assert(criticalMetric == null || criticalMetric >= 0);

  /// Primary text.
  final String title;

  /// Secondary text.
  final String? body;

  /// One more short line, such as an order number or "Gate B12". An empty
  /// string is the same as `null`.
  ///
  /// iOS: the built-in layouts show it below the body in a smaller font, on
  /// one line (also in the expanded Dynamic Island with the standard and
  /// timer layouts, unless an [IosLiveUpdateOptions.secondaryRow] is shown
  /// there), and [IosIslandContent.caption] shows it in a small Dynamic
  /// Island area. Android 16+ (except [AndroidLiveUpdateMode.classic]):
  /// it follows the body in the notification text, below the title as on
  /// iOS, and the text made from [steps], [journey] and [metrics] follows
  /// it ("body · caption · 2/4 Preparing"), joined by
  /// [AndroidLiveUpdateOptions.separator]. The collapsed notification shows
  /// one line, so a long body can cut off the caption; expanded, the text
  /// wraps (to fewer lines with a progress bar). Android 17 `MetricStyle`
  /// shows no notification text, so with it the caption is the sub text,
  /// also without a body (not shown in the expanded notification when
  /// Android does not promote it). In classic mode and on Android 15 and
  /// earlier, the collapsed notification shows the same one line, and the
  /// expanded notification shows each part on a line of its own. A custom
  /// layout shows it in the `TextView` with the id `live_update_caption`.
  /// Android uses at most 80 characters of it in the notification text (as
  /// for the text made from steps and the journey).
  ///
  /// Like the body, it is shown on the Lock Screen unless the system hides
  /// sensitive content there: with a [publicContent], that content is shown
  /// then, without the caption. [endedContent] has no caption either.
  final String? caption;

  /// Progress between 0 and 1, or `null` when there is no progress bar.
  final double? progress;

  /// Icon of the update on both platforms: the small icon of the Android
  /// notification (status bar, Live Update chip) and the icon of the iOS
  /// widget template (thumbnail when there is no [image], and the Dynamic
  /// Island unless [IosLiveUpdateOptions.islandIcon] or [image] is set).
  ///
  /// [AndroidLiveUpdateOptions.smallIcon] and [IosLiveUpdateOptions.icon]
  /// take precedence on their platform. Without any icon, or when the icon
  /// cannot be found, the platform default is used (see [LiveUpdateIcon]).
  final LiveUpdateIcon? icon;

  /// Accent color on both platforms: on iOS the progress bars, buttons, the
  /// timer and the Dynamic Island keyline of the generated widget, on
  /// Android the accent color of the notification. `null` keeps the system
  /// colors.
  ///
  /// [IosLiveUpdateOptions.color] and [AndroidLiveUpdateOptions.color] take
  /// precedence on their platform, as for [icon]. See
  /// [IosLiveUpdateOptions.color] for how the iOS Lock Screen and the
  /// Always-On display show it.
  final Color? color;

  /// Route delivered to [LiveUpdates.onTap] when the user taps the update.
  final String? route;

  /// Picture shown with the update: a thumbnail in the iOS widget template
  /// and the large icon of the Android notification (not shown on Android 17
  /// with [metrics]).
  ///
  /// On iOS it is shared with the widget extension through an App Group set
  /// up by `create ios`.
  final LiveUpdateImage? image;

  /// The shape [image] and picture icons are cut to: on iOS in the Dynamic
  /// Island and the Lock Screen thumbnail (the [image], and an
  /// [IosLiveUpdateOptions.islandIcon], [IosLiveUpdateOptions.icon] or
  /// [icon] that is an [LiveUpdateIcon.asset] or [LiveUpdateIcon.native]
  /// picture; SF Symbols and symbol or template images keep their shape),
  /// on Android the large icon (the [image]). It also applies to
  /// [endedContent] (its image, and on iOS its icon).
  ///
  /// [LiveUpdateImageShape.circle] fills a circle with the middle of the
  /// picture, as for a profile photo. Not the Android small icon or status
  /// bar chip, which the system draws from a one-color mask, nor custom
  /// layouts, which draw pictures themselves (an iOS layout of your own can
  /// pass `circle: state.liveUpdatesCircleImage` to `LiveUpdatesPhoto`).
  ///
  /// iOS needs the widget files that `dart run live_updates:create ios`
  /// writes from live_updates 0.7.0 on (widget template version 3); older
  /// ones ignore it.
  final LiveUpdateImageShape imageShape;

  /// Buttons. Presses arrive on [LiveUpdates.onAction] and
  /// [LiveUpdate.actions] while the app is in the foreground, else at the
  /// background action handler.
  ///
  /// iOS renders them in the widget template (keep the list short: the whole
  /// content must stay under ActivityKit's 4 KB limit). Android shows up to
  /// three as notification actions.
  final List<LiveUpdateAction> actions;

  /// A countdown or stopwatch that the system keeps running between updates,
  /// such as the time until a delivery arrives. Prefer it to updating a text
  /// every second, which uses up the update budget on both platforms.
  ///
  /// iOS shows it in the widget template; Android shows it as the
  /// notification's chronometer (replacing [AndroidLiveUpdateOptions.when]).
  final LiveUpdateTimer? timer;

  /// Values such as a score, a distance or a countdown (up to three are
  /// used). iOS shows them with [IosLiveUpdateLayout.metrics]; Android 17
  /// (except [AndroidLiveUpdateMode.classic]) shows them with `MetricStyle`
  /// instead of the progress bar (and without the body); otherwise Android
  /// adds the number and text metrics, and the time of paused timers and
  /// stopwatches, to the text (use [timer] for a running countdown there).
  ///
  /// Keep labels short: Android recommends 10 characters or fewer.
  final List<LiveUpdateMetric> metrics;

  /// Index in [metrics] of the most important one, which Android may show in
  /// the status bar chip of a promoted Live Update. Defaults to the first;
  /// ignored when out of range.
  @experimental
  final int? criticalMetric;

  /// Stages of a process and the current one, such as an order going from
  /// placed to delivered. iOS shows them with [IosLiveUpdateLayout.stepper];
  /// Android 16+ turns them into progress segments and points (unless
  /// [AndroidLiveUpdateOptions.progressSegments] or `progressPoints` are
  /// set) and shows the current stage in the text.
  final LiveUpdateSteps? steps;

  /// Where something travels from and to. iOS shows it with
  /// [IosLiveUpdateLayout.journey]; Android shows "from → to" in the text.
  final LiveUpdateJourney? journey;

  /// Additional text values for layouts of your own, by key, such as
  /// `{'eta': '5 min'}`.
  ///
  /// A customized iOS widget reads them as `context.state.extra["eta"]`
  /// (and [IosIslandContent.extra] shows one in the Dynamic Island). An
  /// Android custom layout ([AndroidLiveUpdateOptions.customLayout]) shows
  /// each in the `TextView` with the id `live_update_extra_<key>`; Android
  /// uses only keys made of lowercase letters, digits and underscores.
  /// The built-in layouts do not show them. On iOS they count toward
  /// ActivityKit's 4 KB limit for the content.
  final Map<String, String> extra;

  /// Additional pictures for layouts of your own, by key, stored like
  /// [image] (scaled to [LiveUpdateImage.maxDimension], reused when
  /// identical and cleaned up when unused for a day).
  ///
  /// A customized iOS widget reads one as
  /// `LiveUpdatesImages.url(context.state.extraImages["map"])` (they are
  /// saved in the App Group). An Android custom layout
  /// ([AndroidLiveUpdateOptions.customLayout]) shows each in the
  /// `ImageView` with the id `live_update_extra_image_<key>` (Android stores
  /// them only for content with a custom layout). Keep them few
  /// and small: the iOS widget extension has little memory and Android
  /// limits the size of a notification. A picture that cannot be stored
  /// (such as a missing asset) is left out with a warning. A push or remote
  /// payload cannot add pictures.
  final Map<String, LiveUpdateImage> extraImages;

  /// What the Lock Screen shows instead of this content while the system
  /// hides sensitive content there. `null` shows this content as usual.
  ///
  /// Whether content is hidden depends on the person's device settings
  /// (see [LiveUpdatePublicContent]); the library never hides it on its own.
  ///
  /// [copyWith] keeps it when given `null`, as for the other fields: to
  /// remove it, use [copyWithout].
  final LiveUpdatePublicContent? publicContent;

  /// When the activity this content describes is over, such as the
  /// delivery time. At that time the live update reports
  /// [LiveUpdateState.stale] and [endedContent] replaces this content, even
  /// if the app is not running; without [endedContent] nothing visible
  /// changes. The live update keeps running (it stays in
  /// [LiveUpdates.active]) until the app ends it or the time limit removes
  /// it; an update with new content makes it active again.
  ///
  /// iOS: it is the activity's stale date (unless
  /// [IosLiveUpdateOptions.staleDate] is set, which wins), and the generated
  /// widget shows [endedContent] once the activity is stale. The system
  /// removes a Live Activity after at most eight hours (plus up to four
  /// hours on the Lock Screen).
  ///
  /// Android: an alarm makes the update stale and shows [endedContent] as a
  /// regular notification (no longer ongoing or promoted, so the user can
  /// swipe it away); it is on time with exact alarms
  /// ([LiveUpdates.canScheduleExactly]), otherwise within ten minutes, or
  /// later while the device is in Doze.
  /// [AndroidLiveUpdateOptions.removeAtEnd] removes the notification at
  /// this time instead, and [AndroidLiveUpdateOptions.maxDuration] limits
  /// how long it is shown.
  final DateTime? endAt;

  /// What is shown from [endAt] on, such as "Delivered". `null` keeps this
  /// content.
  final LiveUpdateEndedContent? endedContent;

  /// Alerts the user with this post of the content, on both platforms: the
  /// device plays a sound and may light up the screen or show a banner.
  /// Use it for changes the user must notice, such as "Your order is here",
  /// not for every update.
  ///
  /// iOS shows it with an update (and with a scheduled start); starting a
  /// Live Activity from the app is always silent. Android plays the sound
  /// and vibration of the notification channel; the first post of an
  /// update alerts anyway. Android allows one alert per update every 10
  /// seconds.
  ///
  /// [LiveUpdate.end] never alerts, also with this set on its final
  /// content: [LiveUpdate.update] with the alert first.
  final LiveUpdateAlert? alert;

  /// iOS-only options.
  final IosLiveUpdateOptions? ios;

  /// Android-only options.
  final AndroidLiveUpdateOptions? android;

  /// Checks this content without a device and returns what the platforms
  /// would not show as written, such as a chosen iOS layout whose data is
  /// missing (the widget falls back to the standard layout), more metrics
  /// than are shown, or content that likely exceeds ActivityKit's size
  /// limit. An empty list means no issue was found.
  ///
  /// Only behavior of this package and documented platform limits are
  /// checked; the device stays the reference for how content looks. Use it
  /// in unit tests:
  ///
  /// ```dart
  /// expect(content.check(), isEmpty);
  /// ```
  ///
  /// [remote] also checks for what a push or remote payload cannot carry,
  /// for content your server sends or that it will replace (pictures, iOS
  /// asset icons, Android layout names).
  ///
  /// [startedAt] is when the live update started, for an update of a
  /// running one: Android's [AndroidLiveUpdateOptions.maxDuration] counts
  /// from then. It defaults to now, as for content that starts a live update.
  /// [key] is the key you pass to [LiveUpdates.startOrUpdate] or
  /// [LiveUpdates.schedule]: it counts toward ActivityKit's size limit with
  /// the content.
  ///
  /// Debug builds already assert some ranges (such as [progress]) when the
  /// content is created; this reports them for content created in release
  /// builds.
  List<LiveUpdateIssue> check({
    bool remote = false,
    DateTime? startedAt,
    String? key,
  }) => checkContent(this, remote: remote, startedAt: startedAt, key: key);

  /// Returns a copy with the given fields replaced. A `null` argument keeps
  /// the current value: to remove a value, such as the [timer] once a
  /// delivery has arrived, use [copyWithout]. [alert] is the exception: it
  /// belongs to one post, so the copy has it only when given.
  LiveUpdateContent copyWith({
    String? title,
    String? body,
    String? caption,
    double? progress,
    LiveUpdateIcon? icon,
    Color? color,
    String? route,
    LiveUpdateImage? image,
    LiveUpdateImageShape? imageShape,
    List<LiveUpdateAction>? actions,
    LiveUpdateTimer? timer,
    List<LiveUpdateMetric>? metrics,
    @experimental int? criticalMetric,
    LiveUpdateSteps? steps,
    LiveUpdateJourney? journey,
    Map<String, String>? extra,
    Map<String, LiveUpdateImage>? extraImages,
    LiveUpdatePublicContent? publicContent,
    DateTime? endAt,
    LiveUpdateEndedContent? endedContent,
    LiveUpdateAlert? alert,
    IosLiveUpdateOptions? ios,
    AndroidLiveUpdateOptions? android,
  }) => LiveUpdateContent(
    title: title ?? this.title,
    body: body ?? this.body,
    caption: caption ?? this.caption,
    progress: progress ?? this.progress,
    icon: icon ?? this.icon,
    color: color ?? this.color,
    route: route ?? this.route,
    image: image ?? this.image,
    imageShape: imageShape ?? this.imageShape,
    actions: actions ?? this.actions,
    timer: timer ?? this.timer,
    metrics: metrics ?? this.metrics,
    criticalMetric: criticalMetric ?? this.criticalMetric,
    steps: steps ?? this.steps,
    journey: journey ?? this.journey,
    extra: extra ?? this.extra,
    extraImages: extraImages ?? this.extraImages,
    publicContent: publicContent ?? this.publicContent,
    endAt: endAt ?? this.endAt,
    endedContent: endedContent ?? this.endedContent,
    // One post's alert: not carried over to the next update.
    alert: alert,
    ios: ios ?? this.ios,
    android: android ?? this.android,
  );

  /// Returns a copy without the fields given as `true`, such as the timer
  /// and the progress once a delivery has arrived:
  ///
  /// ```dart
  /// final arrived = content
  ///     .copyWithout(timer: true, progress: true)
  ///     .copyWith(body: 'At your door');
  /// ```
  ///
  /// A removed list or map, such as [actions], becomes empty. As with
  /// [copyWith], the copy has no [alert].
  LiveUpdateContent copyWithout({
    bool body = false,
    bool caption = false,
    bool progress = false,
    bool icon = false,
    bool color = false,
    bool route = false,
    bool image = false,
    bool actions = false,
    bool timer = false,
    bool metrics = false,
    @experimental bool criticalMetric = false,
    bool steps = false,
    bool journey = false,
    bool extra = false,
    bool extraImages = false,
    bool publicContent = false,
    bool endAt = false,
    bool endedContent = false,
    bool ios = false,
    bool android = false,
  }) => LiveUpdateContent(
    title: title,
    body: body ? null : this.body,
    caption: caption ? null : this.caption,
    progress: progress ? null : this.progress,
    icon: icon ? null : this.icon,
    color: color ? null : this.color,
    route: route ? null : this.route,
    image: image ? null : this.image,
    imageShape: imageShape,
    actions: actions ? const [] : this.actions,
    timer: timer ? null : this.timer,
    metrics: metrics ? const [] : this.metrics,
    criticalMetric: criticalMetric ? null : this.criticalMetric,
    steps: steps ? null : this.steps,
    journey: journey ? null : this.journey,
    extra: extra ? const {} : this.extra,
    extraImages: extraImages ? const {} : this.extraImages,
    publicContent: publicContent ? null : this.publicContent,
    endAt: endAt ? null : this.endAt,
    endedContent: endedContent ? null : this.endedContent,
    ios: ios ? null : this.ios,
    android: android ? null : this.android,
  );

  @override
  bool operator ==(Object other) =>
      other is LiveUpdateContent &&
      other.title == title &&
      other.body == body &&
      other.caption == caption &&
      other.progress == progress &&
      other.icon == icon &&
      other.color == color &&
      other.route == route &&
      other.image == image &&
      other.imageShape == imageShape &&
      listEquals(other.actions, actions) &&
      other.timer == timer &&
      listEquals(other.metrics, metrics) &&
      other.criticalMetric == criticalMetric &&
      other.steps == steps &&
      other.journey == journey &&
      mapEquals(other.extra, extra) &&
      mapEquals(other.extraImages, extraImages) &&
      other.publicContent == publicContent &&
      other.endAt == endAt &&
      other.endedContent == endedContent &&
      other.alert == alert &&
      other.ios == ios &&
      other.android == android;

  @override
  int get hashCode => Object.hash(
    // Nested: Object.hash takes at most 20 values.
    Object.hash(
      title,
      body,
      caption,
      progress,
      icon,
      color,
      route,
      image,
      imageShape,
    ),
    Object.hashAll(actions),
    timer,
    Object.hashAll(metrics),
    criticalMetric,
    steps,
    journey,
    Object.hashAllUnordered(extra.entries.map((e) => (e.key, e.value))),
    Object.hashAllUnordered(extraImages.entries.map((e) => (e.key, e.value))),
    publicContent,
    endAt,
    endedContent,
    alert,
    ios,
    android,
  );

  /// The [title] and [body] as they are, which can be personal: do not log
  /// it where others can read the log.
  @override
  String toString() =>
      'LiveUpdateContent(title: $title, body: $body, progress: $progress)';
}

/// What a live update shows from [LiveUpdateContent.endAt] on, such as
/// "Delivered" ([LiveUpdateContent.endedContent]).
///
/// Only [title], [body], the icon, [image], the colors and the tap route are
/// shown; the caption, progress, the timer, buttons and layout data are left
/// out.
///
/// While the system hides sensitive content on the Lock Screen, iOS shows
/// [LiveUpdatePublicContent.title] with the icon instead, when the content
/// has a [LiveUpdateContent.publicContent]. Android shows only basic
/// information such as the icon.
@immutable
final class LiveUpdateEndedContent {
  /// Creates ended content.
  const LiveUpdateEndedContent({
    required this.title,
    this.body,
    this.icon,
    this.image,
  });

  /// Primary text.
  final String title;

  /// Secondary text.
  final String? body;

  /// Icon used instead of [LiveUpdateContent.icon] from
  /// [LiveUpdateContent.endAt] on. Platform options still take precedence
  /// ([IosLiveUpdateOptions.icon], [AndroidLiveUpdateOptions.smallIcon]).
  /// `null` keeps the icon of the content.
  final LiveUpdateIcon? icon;

  /// Picture shown from [LiveUpdateContent.endAt] on, as
  /// [LiveUpdateContent.image] is before. `null` shows no picture. It is
  /// prepared when the content is posted and kept until it is shown.
  final LiveUpdateImage? image;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdateEndedContent &&
      other.title == title &&
      other.body == body &&
      other.icon == icon &&
      other.image == image;

  @override
  int get hashCode => Object.hash(title, body, icon, image);

  /// The [title] and [body] as they are, which can be personal: do not log
  /// it where others can read the log.
  @override
  String toString() => 'LiveUpdateEndedContent(title: $title, body: $body)';
}

/// Content shown on the Lock Screen instead of the full [LiveUpdateContent]
/// while the system hides sensitive content there
/// ([LiveUpdateContent.publicContent]).
///
/// Whether that happens depends on the person's device settings; the library
/// never hides content on its own:
///
/// * Android: when the person chose to hide sensitive notification content
///   on the lock screen, the system shows this version of the notification
///   (`Notification.Builder.setPublicVersion`) while the device is locked.
/// * iOS: when the system hides private data of the Live Activity on the
///   Lock Screen (the widget sees the `privacy` or `placeholder` redaction
///   reason), the generated widget shows this content. In tests on iOS 27
///   this happened while the device was locked with Live Activities turned
///   off under Settings > Face ID & Passcode > Allow Access When Locked;
///   the system used either reason.
///
/// Only [title], [body], the icon, the colors and, as chosen with
/// [keepProgress] and [keepTimer], the progress and the timer are shown.
/// The caption, images, buttons, metrics, steps, the journey, extra values
/// and Android's `shortCriticalText` are left out.
///
/// From [LiveUpdateContent.endAt] on, when the update has a
/// [LiveUpdateContent.endedContent], only the [title] is still shown (iOS), or
/// nothing of it (Android).
@immutable
final class LiveUpdatePublicContent {
  /// Creates public content.
  const LiveUpdatePublicContent({
    required this.title,
    this.body,
    this.keepProgress = true,
    this.keepTimer = true,
  });

  /// Primary text, such as "Delivery in progress".
  final String title;

  /// Secondary text.
  final String? body;

  /// Whether [LiveUpdateContent.progress] is still shown. Progress made only
  /// from [LiveUpdateContent.steps] is not kept, because the steps are left
  /// out.
  final bool keepProgress;

  /// Whether [LiveUpdateContent.timer] (and on Android
  /// [AndroidLiveUpdateOptions.when]) is still shown. The progress bar of a
  /// [LiveUpdateTimer.countdown] with a start needs both [keepProgress] and
  /// [keepTimer].
  final bool keepTimer;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdatePublicContent &&
      other.title == title &&
      other.body == body &&
      other.keepProgress == keepProgress &&
      other.keepTimer == keepTimer;

  @override
  int get hashCode => Object.hash(title, body, keepProgress, keepTimer);

  /// The [title] and [body] as they are, which can be personal: do not log
  /// it where others can read the log.
  @override
  String toString() => 'LiveUpdatePublicContent(title: $title, body: $body)';
}

/// A timer counted by the system (see [LiveUpdateContent.timer]).
@immutable
final class LiveUpdateTimer {
  /// Counts down to [end]. iOS stops at zero; Android cannot stop a
  /// notification's countdown, so it removes the notification at [end] (see
  /// [AndroidLiveUpdateOptions.removeAtCountdownEnd]).
  ///
  /// With [start], the content without a [LiveUpdateContent.progress] also
  /// shows a progress bar for the time from [start] to [end], such as a
  /// parking session. iOS fills it as time passes, also while the app is not
  /// running. Android cannot fill a bar by itself: it shows how far the time
  /// was when the content was posted, so update the content to move it. A
  /// [start] that is not before [end] shows no bar. While a locked device
  /// hides sensitive content, the bar needs both
  /// [LiveUpdatePublicContent.keepProgress] and
  /// [LiveUpdatePublicContent.keepTimer]. The bar goes with the timer when
  /// the update ends; to keep one, give the final content a
  /// [LiveUpdateContent.progress].
  const LiveUpdateTimer.countdown(DateTime this.end, {this.start})
    : pausedTime = null;

  /// Counts up from [start].
  const LiveUpdateTimer.stopwatch(DateTime this.start)
    : end = null,
      pausedTime = null;

  /// A paused countdown or stopwatch that shows [pausedTime], such as the
  /// time left of a paused workout. To resume, post a new
  /// [LiveUpdateTimer.countdown] that ends [pausedTime] from now, or a
  /// [LiveUpdateTimer.stopwatch] that started [pausedTime] ago.
  ///
  /// Android shows the time as text: in the status bar chip of a promoted
  /// Live Update (unless [AndroidLiveUpdateOptions.shortCriticalText] is
  /// set) and in the notification text, unless one of the first three
  /// metrics is a [LiveUpdateMetric.pausedTimer] or
  /// [LiveUpdateMetric.pausedStopwatch] of the same time (and none runs,
  /// on Android 17). Unlike a running timer, it stays when the update ends.
  const LiveUpdateTimer.paused(Duration this.pausedTime)
    : start = null,
      end = null;

  /// Start of a stopwatch, or of a countdown that shows a progress bar;
  /// otherwise `null`.
  final DateTime? start;

  /// End of a countdown, otherwise `null`.
  final DateTime? end;

  /// The time a paused timer shows, `null` while it runs.
  final Duration? pausedTime;

  /// Whether this is a running countdown.
  bool get countsDown => end != null;

  /// Whether this is a paused timer.
  bool get isPaused => pausedTime != null;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdateTimer &&
      other.start == start &&
      other.end == end &&
      other.pausedTime == pausedTime;

  @override
  int get hashCode => Object.hash(start, end, pausedTime);
}

/// Stages of a process ([LiveUpdateContent.steps]).
@immutable
final class LiveUpdateSteps {
  /// Creates steps; [current] is the index in [labels] of the current stage.
  const LiveUpdateSteps(this.labels, {required this.current})
    : assert(current >= 0);

  /// Short names of the stages, in order.
  ///
  /// iOS draws at most 8 dots, around the current stage; Android 16+ makes
  /// progress segments for up to 21 stages; beyond that it shows a plain
  /// progress bar and the stage in the text.
  final List<String> labels;

  /// Index of the current stage in [labels].
  final int current;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdateSteps &&
      listEquals(other.labels, labels) &&
      other.current == current;

  @override
  int get hashCode => Object.hash(Object.hashAll(labels), current);
}

/// Where something travels from and to ([LiveUpdateContent.journey]).
@immutable
final class LiveUpdateJourney {
  /// Creates a journey.
  const LiveUpdateJourney({
    required this.from,
    required this.to,
    this.fromDetail,
    this.toDetail,
  });

  /// Starting point, such as a station or an address.
  final String from;

  /// Destination.
  final String to;

  /// Extra line for [from], such as a departure time.
  final String? fromDetail;

  /// Extra line for [to], such as an arrival time.
  final String? toDetail;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdateJourney &&
      other.from == from &&
      other.to == to &&
      other.fromDetail == fromDetail &&
      other.toDetail == toDetail;

  @override
  int get hashCode => Object.hash(from, to, fromDetail, toDetail);
}

/// A button on a live update.
@immutable
final class LiveUpdateAction {
  /// Creates an action. [id] is reported in [LiveUpdateActionEvent.actionId].
  const LiveUpdateAction({
    required this.id,
    required this.title,
    this.opensApp = false,
    this.requiresUnlock = false,
    this.icon,
    this.iosIcon,
    this.androidIcon,
  }) : assert(id != '', 'The id of a button must not be empty');

  /// Identifier delivered with the press. Must not be empty, and should
  /// differ from the ids of the other buttons of the content (see
  /// [LiveUpdateIssueCode.duplicateActionId]). On Android, a remote payload's
  /// button without an id is left out, and so is one whose id has half of a
  /// surrogate pair alone, such as an emoji cut in two.
  final String id;

  /// Button label.
  final String title;

  /// Opens the app when pressed. The press then waits until the app listens
  /// to [LiveUpdates.onAction] (or that update's [LiveUpdate.actions]); it
  /// never goes to the background action handler.
  ///
  /// Otherwise the press is handled in the background: through a
  /// `LiveActivityIntent` on iOS and a broadcast on Android. It reaches
  /// [LiveUpdates.onAction] (or that update's [LiveUpdate.actions]) while the
  /// app is in the foreground; otherwise the background action handler runs
  /// it (without one, it waits until the app listens in the foreground).
  final bool opensApp;

  /// Asks for the unlock when the user presses the button on a locked device
  /// (on iOS, Face ID or the passcode), before the press is handled in the
  /// background. Use it for destructive actions such as cancelling an order.
  /// Ignored for [opensApp] buttons, which always open the app.
  ///
  /// On iOS, a press on another device on which the user is authenticated, such
  /// as an Apple Watch, counts too. On Android 12 and later the system asks for
  /// presses on the screen: an app that the user gave notification access can
  /// send the press without the unlock (see
  /// [Android limits](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/platform-limits.md#android-limits)).
  /// For an action that must never run on a locked device, use [opensApp] and
  /// ask in your app. On Android 11 and earlier, pressing such a button also
  /// closes the notification shade.
  ///
  /// Set it from the start and in all content of a key, also in what your
  /// server sends and in schedules: the content applied last to a live update
  /// decides, and that can be an older one. The screen can still show a button
  /// from before the content changed. A press of that one does nothing once
  /// content is applied in which it asks for the unlock, on iOS only with the
  /// widget files of 0.8.2 or later. See [When a button starts to ask for the
  /// unlock](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/usage.md#when-a-button-starts-to-ask-for-the-unlock).
  ///
  /// When one of several buttons with the same [id] requires the unlock or
  /// opens the app, the others require the unlock too: their presses cannot be
  /// told apart.
  final bool requiresUnlock;

  /// Icon of the button on both platforms. [iosIcon] and [androidIcon]
  /// take precedence on their platform; one that cannot be found is
  /// replaced as described in [LiveUpdateIcon] (no icon on iOS).
  ///
  /// iOS shows it next to the title, such as `LiveUpdateIcon.symbol('xmark')`.
  /// Android 7.0 and later do not show action icons in notifications, but
  /// still pass them on (for example to watches); without one the default
  /// icon is used.
  final LiveUpdateIcon? icon;

  /// Icon of the button on iOS, used instead of [icon].
  final LiveUpdateIcon? iosIcon;

  /// Icon of the button on Android, used instead of [icon].
  final LiveUpdateIcon? androidIcon;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdateAction &&
      other.id == id &&
      other.title == title &&
      other.opensApp == opensApp &&
      other.requiresUnlock == requiresUnlock &&
      other.icon == icon &&
      other.iosIcon == iosIcon &&
      other.androidIcon == androidIcon;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    opensApp,
    requiresUnlock,
    icon,
    iosIcon,
    androidIcon,
  );
}

/// A press of a [LiveUpdateAction].
///
/// A press is delivered at least once: in rare cases (for example when the
/// app is stopped while the background action handler runs it) the same
/// press comes again. Use [id] to recognize it, such as an idempotency key
/// for a request to your server.
@immutable
final class LiveUpdateActionEvent {
  /// Creates an event.
  const LiveUpdateActionEvent({
    required this.id,
    required this.updateId,
    required this.actionId,
    this.key,
    required this.pressedAt,
  });

  /// Identifies this press, unique per press on the device.
  final String id;

  /// [LiveUpdate.id] of the update the button belongs to.
  final String updateId;

  /// [LiveUpdateAction.id] of the pressed button.
  final String actionId;

  /// [LiveUpdate.key] of the update the button belongs to, as the platform
  /// knew it when the button was pressed, or `null` for an update started
  /// without a key. On Android it can also be `null` once the update ended;
  /// [updateId] is the key then.
  final String? key;

  /// When the button was pressed.
  final DateTime pressedAt;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdateActionEvent &&
      other.id == id &&
      other.updateId == updateId &&
      other.actionId == actionId &&
      other.key == key &&
      other.pressedAt == pressedAt;

  @override
  int get hashCode => Object.hash(id, updateId, actionId, key, pressedAt);

  @override
  // The key may be your own id, such as an order number: keep it out of logs
  // (on Android it is the update id of an update started with a key).
  String toString() => 'LiveUpdateActionEvent(${logId(updateId)}, $actionId)';
}

/// A tap on a live update, outside its buttons ([LiveUpdates.onTap],
/// [LiveUpdates.launchTap]).
@immutable
final class LiveUpdateTap {
  /// Creates a tap.
  const LiveUpdateTap({required this.updateId, this.key, this.route});

  /// [LiveUpdate.id] of the tapped update.
  final String updateId;

  /// [LiveUpdate.key] of the tapped update, or `null` for an update started
  /// without a key.
  final String? key;

  /// [LiveUpdateContent.route] of the content the update showed, if any.
  final String? route;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdateTap &&
      other.updateId == updateId &&
      other.key == key &&
      other.route == route;

  @override
  int get hashCode => Object.hash(updateId, key, route);

  @override
  // The key and route may hold your own ids: keep them out of logs (on
  // Android the key is the update id of an update started with a key).
  String toString() => 'LiveUpdateTap(${logId(updateId)})';
}

/// An icon for [LiveUpdateContent.icon], [IosLiveUpdateOptions.icon],
/// [IosLiveUpdateOptions.islandIcon], [AndroidLiveUpdateOptions.smallIcon],
/// [AndroidLiveUpdateOptions.progressTrackerIcon] and the icons of
/// [LiveUpdateAction].
///
/// An icon is exactly one of: a native resource ([LiveUpdateIcon.native]),
/// a Flutter asset ([LiveUpdateIcon.asset]) or an iOS system symbol
/// ([LiveUpdateIcon.symbol]).
///
/// Each platform uses the first icon that is set, in this order:
///
/// 1. the platform option ([AndroidLiveUpdateOptions.smallIcon] or
///    [IosLiveUpdateOptions.icon]; in the Dynamic Island
///    [IosLiveUpdateOptions.islandIcon] and then [LiveUpdateContent.image]
///    come first),
/// 2. [LiveUpdateContent.icon],
/// 3. the platform default: on Android the drawable named by the
///    `com.t_tech_app.live_updates.default_icon` meta-data in the app
///    manifest, else the app icon; on iOS a system symbol.
///
/// When the chosen icon cannot be shown (a resource or asset that does not
/// exist, or a symbol on Android), the platform default is used and a
/// warning is logged. Lower entries of the list are not tried, so a typo
/// does not silently pick another icon.
@immutable
final class LiveUpdateIcon {
  /// A resource of the app: on Android a drawable (or mipmap) such as
  /// `ic_stat_delivery` (the name only, without extension or `@drawable/`),
  /// on iOS an image in the widget extension's asset catalog.
  ///
  /// Android release builds remove resources that the app's own code does
  /// not reference, so list the drawables you name here in a keep file (see
  /// [Android icons](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/usage.md#android-icons)).
  const LiveUpdateIcon.native(String this.name)
    : assetName = null,
      symbolName = null;

  /// An image from the app's Flutter assets, such as `assets/delivery.png`.
  ///
  /// On iOS it is scaled down to [maxDimension] pixels and copied into
  /// the App Group shared with the widget extension (set up by
  /// `create ios`); for remote updates call [LiveUpdates.preloadIcons]
  /// first, because a push does not run the app.
  const LiveUpdateIcon.asset(String this.assetName)
    : name = null,
      symbolName = null;

  /// An iOS system symbol, such as `shippingbox.fill`. Android has no
  /// symbols and uses its default icon instead (so set
  /// [AndroidLiveUpdateOptions.smallIcon] when [LiveUpdateContent.icon] is a
  /// symbol).
  const LiveUpdateIcon.symbol(String this.symbolName)
    : name = null,
      assetName = null;

  /// Longest side in pixels of an [LiveUpdateIcon.asset] icon stored for
  /// the iOS widget (40 points, the largest icon of the widget template, at
  /// 3x). ActivityKit may fail to start an activity whose images are larger
  /// than its presentation.
  static const maxDimension = 120;

  /// Resource name for [LiveUpdateIcon.native].
  final String? name;

  /// Asset name for [LiveUpdateIcon.asset].
  final String? assetName;

  /// Symbol name for [LiveUpdateIcon.symbol].
  final String? symbolName;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdateIcon &&
      other.name == name &&
      other.assetName == assetName &&
      other.symbolName == symbolName;

  @override
  int get hashCode => Object.hash(name, assetName, symbolName);

  @override
  String toString() => switch (this) {
    LiveUpdateIcon(:final name?) => 'LiveUpdateIcon.native($name)',
    LiveUpdateIcon(:final assetName?) => 'LiveUpdateIcon.asset($assetName)',
    _ => 'LiveUpdateIcon.symbol($symbolName)',
  };
}

/// An image for [LiveUpdateContent.image].
///
/// Images are decoded, scaled to fit [maxDimension] pixels and stored as PNG
/// before being handed to the platform. Identical images are stored once. An
/// image that cannot be read, downloaded, decoded or stored, or that has more
/// than 52 million pixels, fails the call with a [LiveUpdateException] (an
/// image of [LiveUpdateContent.extraImages] is left out instead). Its message
/// names the image and the type of the error, not the error's own message. A
/// file is named by its path, and a URL without its query but with its host
/// and path, so keep secrets out of those.
@immutable
final class LiveUpdateImage {
  /// An image from the app's assets, such as `assets/courier.png`.
  const LiveUpdateImage.asset(String this.assetName, {this.maxDimension = 256})
    : assert(maxDimension > 0, 'maxDimension must be positive'),
      filePath = null,
      bytes = null,
      url = null;

  /// An image file on the device.
  const LiveUpdateImage.file(String this.filePath, {this.maxDimension = 256})
    : assert(maxDimension > 0, 'maxDimension must be positive'),
      assetName = null,
      bytes = null,
      url = null;

  /// Encoded image bytes (PNG, JPEG, WebP, ...).
  const LiveUpdateImage.memory(Uint8List this.bytes, {this.maxDimension = 256})
    : assert(maxDimension > 0, 'maxDimension must be positive'),
      assetName = null,
      filePath = null,
      url = null;

  /// An image downloaded over HTTPS when the update is posted (at most three
  /// redirects, all to HTTPS). The images of one call, downloads and resizing
  /// together, have 8 seconds: a slower download fails the call with a
  /// [LiveUpdateException] (an image of [LiveUpdateContent.extraImages] is
  /// left out instead). It is downloaded again on every call that passes it,
  /// so the call fails while the device is offline. For a slow source, or a
  /// picture that stays the same across updates, download the image yourself
  /// and pass it with [LiveUpdateImage.file] or [LiveUpdateImage.memory].
  const LiveUpdateImage.network(Uri this.url, {this.maxDimension = 256})
    : assert(maxDimension > 0, 'maxDimension must be positive'),
      assetName = null,
      filePath = null,
      bytes = null;

  /// Asset name for [LiveUpdateImage.asset].
  final String? assetName;

  /// Path for [LiveUpdateImage.file].
  final String? filePath;

  /// Bytes for [LiveUpdateImage.memory].
  final Uint8List? bytes;

  /// URL for [LiveUpdateImage.network].
  final Uri? url;

  /// Longest side in pixels after scaling. Live Activities are rendered with
  /// a tight memory budget, so keep this small. Android custom layouts show
  /// a picture at most 512 pixels on its longest side.
  final int maxDimension;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdateImage &&
      other.assetName == assetName &&
      other.filePath == filePath &&
      identical(other.bytes, bytes) &&
      other.url == url &&
      other.maxDimension == maxDimension;

  @override
  int get hashCode =>
      Object.hash(assetName, filePath, bytes, url, maxDimension);
}

/// Options that only apply to iOS Live Activities.
@immutable
final class IosLiveUpdateOptions {
  /// Creates iOS options.
  const IosLiveUpdateOptions({
    this.staleDate,
    this.relevanceScore,
    this.compactLeading,
    this.compactTrailing,
    this.minimal,
    this.layout,
    this.color,
    this.backgroundColor,
    this.foregroundColor,
    this.buttonBackgroundColor,
    this.buttonForegroundColor,
    this.buttonBorderColor,
    this.buttonBorderWidth,
    this.icon,
    this.islandIcon,
    this.secondaryRow,
    this.expandedLeading,
    this.expandedTrailing,
    this.lockScreenTrailing,
    this.showThumbnail = true,
    this.bodyMaxLines,
  });

  /// When the system marks the activity as stale.
  final DateTime? staleDate;

  /// Ordering hint when several activities are active.
  final double? relevanceScore;

  /// What the generated widget shows on the leading side of the compact
  /// Dynamic Island. `null` (or content that is missing) shows
  /// [IosIslandContent.icon].
  final IosIslandContent? compactLeading;

  /// What the generated widget shows on the trailing side of the compact
  /// Dynamic Island. `null` (or content that is missing, such as
  /// [IosIslandContent.progress] without a progress) falls back to the
  /// progress, else the timer, else the title.
  final IosIslandContent? compactTrailing;

  /// What the generated widget shows in the minimal Dynamic Island (when
  /// several activities share it). `null` falls back to the progress, else
  /// the icon.
  final IosIslandContent? minimal;

  /// Lock Screen layout of the generated widget: one of the UI patterns in
  /// [IosLiveUpdateLayout]. `null` is [IosLiveUpdateLayout.standard].
  final IosLiveUpdateLayout? layout;

  /// Accent color of the generated widget, used instead of
  /// [LiveUpdateContent.color]: progress bars, buttons, the timer and the
  /// Dynamic Island keyline. Without either, the system colors are used.
  ///
  /// In tests on iOS 27 the default Lock Screen card was black in Light and
  /// Dark Mode alike; Apple's guidelines describe a light background in Light
  /// Mode, which other versions or setups may show. The Dynamic Island is
  /// always black. Pick a color that reads well on dark and on light
  /// backgrounds. While the Always-On display dims the Lock Screen, the
  /// system colors are used (the button colors may stay, see
  /// [buttonBackgroundColor]).
  final Color? color;

  /// Background of the Lock Screen presentation. `null` keeps the system
  /// background (black in tests on iOS 27; possibly light in Light Mode
  /// elsewhere, see [color]). With a custom
  /// background, also set [foregroundColor].
  final Color? backgroundColor;

  /// Text color of the Lock Screen presentation: the title and other primary
  /// text (and the timer when no [color] is set); secondary text uses it at
  /// 70% opacity. `null` keeps the system text color. The Dynamic Island
  /// keeps its own (dark) colors.
  final Color? foregroundColor;

  /// Background of the buttons ([LiveUpdateContent.actions]) of the
  /// generated widget, on the Lock Screen and in the expanded Dynamic
  /// Island. With it the buttons are filled with this color; their text and
  /// icons are white unless [buttonForegroundColor] is set, so with a light
  /// background also set [buttonForegroundColor]. `null` keeps the light
  /// fill of the accent ([color], else the system's). The button colors
  /// stay while the Always-On display dims the Lock Screen (where the
  /// system may adapt colors), unlike [color], [backgroundColor] and
  /// [foregroundColor]; without a [buttonBackgroundColor], or with a
  /// fully transparent one, the buttons take the system style there
  /// ([buttonForegroundColor] and [buttonBorderColor] give way too), as
  /// the card they were chosen for does.
  ///
  /// Android has no counterpart: notification buttons have no color of
  /// their own, and a Live Update cannot be colorized, so the system picks
  /// their colors.
  final Color? buttonBackgroundColor;

  /// Text and icon color of the buttons ([LiveUpdateContent.actions]) of
  /// the generated widget, on the Lock Screen and in the expanded Dynamic
  /// Island. SF Symbols and template images take this color; other pictures
  /// keep theirs. `null` keeps the accent ([color], else the system's), or
  /// white on a [buttonBackgroundColor] (on a fully transparent one, the
  /// [buttonBorderColor], else the accent). While the Always-On display
  /// dims the Lock Screen it stays only with a [buttonBackgroundColor] that
  /// is not fully transparent. Android has no counterpart (see
  /// [buttonBackgroundColor]).
  final Color? buttonForegroundColor;

  /// Border color of the buttons ([LiveUpdateContent.actions]) of the
  /// generated widget, on the Lock Screen and in the expanded Dynamic
  /// Island. With it each button gets a border of [buttonBorderWidth] along
  /// its edge and the shape of a capsule; `null` draws none (as before).
  /// With a fully transparent [buttonBackgroundColor] (`Color(0x00000000)`)
  /// the buttons show only the border, and their text takes this color
  /// unless [buttonForegroundColor] is set. While the Always-On display dims
  /// the Lock Screen the border stays only with a [buttonBackgroundColor]
  /// that is not fully transparent, like [buttonForegroundColor]; other
  /// buttons take the system style there. Android has no counterpart (see
  /// [buttonBackgroundColor]).
  final Color? buttonBorderColor;

  /// Width of the button border ([buttonBorderColor]) in points, clamped to
  /// 0.5–4. `null` (or a value that is not a finite number) is 1. Without a
  /// [buttonBorderColor] there is no border, so this has no effect. Android
  /// has no counterpart.
  final double? buttonBorderWidth;

  /// [buttonBorderWidth] for equality: `null` when it is not a finite
  /// number, so that options with a `NaN` width equal each other.
  double? get _borderWidth => switch (buttonBorderWidth) {
    final w? when w.isFinite => w,
    _ => null,
  };

  /// Icon of the generated widget on iOS, used instead of
  /// [LiveUpdateContent.icon]: the thumbnail when there is no
  /// [LiveUpdateContent.image], and the Dynamic Island when neither
  /// [islandIcon] nor [LiveUpdateContent.image] is set. `null` uses
  /// [LiveUpdateContent.icon]. See [LiveUpdateIcon] for the order and the
  /// default.
  final LiveUpdateIcon? icon;

  /// Icon of the generated widget in the Dynamic Island (the leading side of
  /// the compact and expanded presentations, and [IosIslandContent.icon]),
  /// so that a photo [LiveUpdateContent.image] can stay on the Lock Screen
  /// while the island shows a simple shape. Apple recommends that compact
  /// and minimal content fits a 28-point circle when the island is limited in
  /// width (for example in landscape).
  ///
  /// The island shows the first that is set: [islandIcon],
  /// [LiveUpdateContent.image], [icon], [LiveUpdateContent.icon], the
  /// default symbol. An [islandIcon] that cannot be found shows the default
  /// symbol (see [LiveUpdateIcon]).
  final LiveUpdateIcon? islandIcon;

  /// A row of layout data that the generated widget adds below the standard
  /// row (or the header of [IosLiveUpdateLayout.timer]), above the buttons,
  /// such as the metrics under the title, body and progress bar.
  ///
  /// It applies when the layout shown is [IosLiveUpdateLayout.standard] or
  /// [IosLiveUpdateLayout.timer] (also when another layout falls back to the
  /// standard one); the other layouts already show their data and ignore it.
  /// Without the data ([LiveUpdateContent.metrics], `steps` or `journey`) no
  /// row is added. With [IosLiveUpdateRow.journey] the standard row leaves
  /// out its progress bar, which the journey row shows. In the expanded
  /// Dynamic Island the row replaces the body, caption and progress bar, as
  /// with the dedicated layouts. It is not shown in place of
  /// [LiveUpdateContent.publicContent] nor from [LiveUpdateContent.endAt] on
  /// ([LiveUpdateContent.endedContent]).
  ///
  /// A customized widget can read it as `context.state.secondaryRow`.
  /// Android already shows the metrics, steps and journey (as text or as
  /// notification styles), so it has no Android counterpart.
  final IosLiveUpdateRow? secondaryRow;

  /// What the generated widget shows on the leading side of the expanded
  /// Dynamic Island. `null` (or content that is missing) shows the icon (see
  /// [islandIcon]); [IosIslandContent.progress] shows a ring, as in the other
  /// areas. [IosIslandContent.title] is not used here (the center shows it);
  /// a body or caption shown here is left out below, and so is the progress
  /// bar while the ring is shown here. When [expandedTrailing]
  /// is not set (or its data is missing), the trailing side does not repeat
  /// a timer or progress shown here: with [IosIslandContent.timer] it shows
  /// the progress (nothing without one), with [IosIslandContent.progress]
  /// the timer (nothing without one).
  ///
  /// Needs a layout file (`<name>LiveActivity.swift`) of layout version 2,
  /// which `dart run live_updates:create ios` writes from 0.5.7 on. A layout
  /// file written before keeps the icon; `LiveUpdates.diagnose()` reports
  /// it, and [Upgrading the layout file](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/ios-setup.md#upgrading-the-layout-file)
  /// shows the change.
  final IosIslandContent? expandedLeading;

  /// What the generated widget shows on the trailing side of the expanded
  /// Dynamic Island. `null` (or content that is missing) shows the timer,
  /// else the progress as a percentage; [IosIslandContent.progress] shows a
  /// ring, as in the other areas. [IosIslandContent.title] is not used here
  /// (the center shows it); a body or caption shown here is left out below,
  /// and so is the progress bar while the ring is shown here.
  final IosIslandContent? expandedTrailing;

  /// What the generated widget shows on the trailing side of the title in
  /// the standard layout's Lock Screen row. `null` (or content that is
  /// missing) shows the timer when there is one. [IosIslandContent.title]
  /// and [IosIslandContent.progress] are not used here (the row already
  /// shows them) and also show the default. A body or caption shown here
  /// moves from its line below the title.
  ///
  /// Choosing something other than [IosIslandContent.timer] means the
  /// standard layout no longer shows the timer (while the chosen content is
  /// present).
  ///
  /// The timer, metrics, stepper and journey layouts ignore it. The
  /// [LiveUpdateContent.publicContent] and [LiveUpdateContent.endedContent]
  /// views show the standard row, and with it this choice, whatever the
  /// layout.
  final IosIslandContent? lockScreenTrailing;

  /// Whether the generated widget shows the image or icon on the Lock Screen
  /// (the thumbnail of the standard row and of the headers of the other
  /// layouts, also while sensitive content is hidden and from
  /// [LiveUpdateContent.endAt] on). `false` gives the text the full width.
  /// The Dynamic Island icons are not affected. Android has no counterpart:
  /// the large icon follows [LiveUpdateContent.image].
  final bool showThumbnail;

  /// Most lines of the body in the standard layout's Lock Screen row,
  /// clamped to 1–3. `null` is 2, or 1 when the content has a
  /// [LiveUpdateContent.caption] or a [secondaryRow] applies, so that the
  /// presentation stays within the height the system allows (the system may
  /// truncate taller content). The headers of the other layouts always show
  /// one line. When set, it also limits the body in the expanded Dynamic
  /// Island (unset, the island shows the whole body, or two lines with a
  /// caption below it).
  /// Android has no counterpart: the system decides how many lines show.
  final int? bodyMaxLines;

  @override
  bool operator ==(Object other) =>
      other is IosLiveUpdateOptions &&
      other.staleDate == staleDate &&
      other.relevanceScore == relevanceScore &&
      other.compactLeading == compactLeading &&
      other.compactTrailing == compactTrailing &&
      other.minimal == minimal &&
      other.layout == layout &&
      other.color == color &&
      other.backgroundColor == backgroundColor &&
      other.foregroundColor == foregroundColor &&
      other.buttonBackgroundColor == buttonBackgroundColor &&
      other.buttonForegroundColor == buttonForegroundColor &&
      other.buttonBorderColor == buttonBorderColor &&
      other._borderWidth == _borderWidth &&
      other.icon == icon &&
      other.islandIcon == islandIcon &&
      other.secondaryRow == secondaryRow &&
      other.expandedLeading == expandedLeading &&
      other.expandedTrailing == expandedTrailing &&
      other.lockScreenTrailing == lockScreenTrailing &&
      other.showThumbnail == showThumbnail &&
      other.bodyMaxLines == bodyMaxLines;

  @override
  int get hashCode => Object.hash(
    staleDate,
    relevanceScore,
    compactLeading,
    compactTrailing,
    minimal,
    layout,
    color,
    backgroundColor,
    foregroundColor,
    icon,
    islandIcon,
    Object.hash(
      secondaryRow,
      expandedLeading,
      expandedTrailing,
      lockScreenTrailing,
      showThumbnail,
      bodyMaxLines,
      buttonBackgroundColor,
      buttonForegroundColor,
      buttonBorderColor,
      _borderWidth,
    ),
  );
}

/// A row of layout data added below the standard row of the generated iOS
/// widget ([IosLiveUpdateOptions.secondaryRow]).
@immutable
final class IosLiveUpdateRow {
  const IosLiveUpdateRow._(this.value);

  /// Up to three labeled values side by side ([LiveUpdateContent.metrics]),
  /// in a smaller font than [IosLiveUpdateLayout.metrics].
  static const metrics = IosLiveUpdateRow._('metrics');

  /// Stages as dots on a line with the current one highlighted
  /// ([LiveUpdateContent.steps]).
  static const stepper = IosLiveUpdateRow._('stepper');

  /// From and to with the progress between them
  /// ([LiveUpdateContent.journey], [LiveUpdateContent.progress]).
  static const journey = IosLiveUpdateRow._('journey');

  /// Name read by the widget.
  final String value;

  @override
  bool operator ==(Object other) =>
      other is IosLiveUpdateRow && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'IosLiveUpdateRow($value)';
}

/// A Lock Screen UI pattern of the generated iOS widget
/// ([IosLiveUpdateOptions.layout]).
///
/// The generated layout file switches on `context.state.layout`, so a
/// [IosLiveUpdateLayout.custom] name can select a layout you add there.
@immutable
final class IosLiveUpdateLayout {
  const IosLiveUpdateLayout._(this.value);

  /// Image, title, body, progress bar and buttons.
  static const standard = IosLiveUpdateLayout._('standard');

  /// A large countdown or stopwatch ([LiveUpdateContent.timer]) next to the
  /// title.
  static const timer = IosLiveUpdateLayout._('timer');

  /// Up to three labeled values side by side ([LiveUpdateContent.metrics]).
  static const metrics = IosLiveUpdateLayout._('metrics');

  /// Stages as dots on a line with the current one highlighted
  /// ([LiveUpdateContent.steps]).
  static const stepper = IosLiveUpdateLayout._('stepper');

  /// From and to with the progress between them
  /// ([LiveUpdateContent.journey], [LiveUpdateContent.progress]).
  static const journey = IosLiveUpdateLayout._('journey');

  /// A layout of your own, handled in the generated layout file.
  const IosLiveUpdateLayout.custom(this.value);

  /// Name read by the widget.
  final String value;

  @override
  bool operator ==(Object other) =>
      other is IosLiveUpdateLayout && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'IosLiveUpdateLayout($value)';
}

/// Content for a small area of the generated iOS widget: the Dynamic Island
/// ([IosLiveUpdateOptions.compactLeading],
/// [IosLiveUpdateOptions.compactTrailing], [IosLiveUpdateOptions.minimal],
/// [IosLiveUpdateOptions.expandedLeading],
/// [IosLiveUpdateOptions.expandedTrailing]) and the trailing side of the
/// standard Lock Screen row ([IosLiveUpdateOptions.lockScreenTrailing]).
///
/// Text (title, body, caption, extra) is left out when the island is limited
/// in width (iOS 27, for example in landscape). A customized widget can read
/// the choice as `context.state.compactLeading`,
/// `context.state.compactTrailing`, `context.state.minimal`,
/// `context.state.expandedLeading`, `context.state.expandedTrailing` and
/// `context.state.lockScreenTrailing`.
@immutable
final class IosIslandContent {
  const IosIslandContent._(this.value);

  /// A circular progress ring ([LiveUpdateContent.progress]).
  static const progress = IosIslandContent._('progress');

  /// The timer ([LiveUpdateContent.timer]), as wide as its digits.
  ///
  /// Where the island is limited in width (iOS 27), it shows the progress
  /// ring instead (nothing without a progress). In the minimal island,
  /// which has no room for the digits, it shows the progress ring, else
  /// the icon.
  static const timer = IosIslandContent._('timer');

  /// The title.
  static const title = IosIslandContent._('title');

  /// The body.
  static const body = IosIslandContent._('body');

  /// The caption ([LiveUpdateContent.caption]).
  static const caption = IosIslandContent._('caption');

  /// The icon ([IosLiveUpdateOptions.islandIcon], else the image or icon,
  /// as described there).
  static const icon = IosIslandContent._('icon');

  /// The value of [LiveUpdateContent.extra] for [key], such as a short
  /// gate number.
  const IosIslandContent.extra(String key) : value = 'extra:$key';

  /// Wire value read by the widget.
  final String value;

  @override
  bool operator ==(Object other) =>
      other is IosIslandContent && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'IosIslandContent($value)';
}

/// An alert with a post of a live update ([LiveUpdateContent.alert]).
@immutable
final class LiveUpdateAlert {
  /// Creates an alert. Without [title] or [body], the content's title and
  /// body are used, or those of its [LiveUpdateContent.publicContent] when it
  /// has one, as the alert can show on a locked device.
  const LiveUpdateAlert({this.title, this.body, this.iosSound});

  /// Title of the alert on iOS, where the system shows it on devices without
  /// the Dynamic Island and on Apple Watch. Android alerts with the
  /// notification itself, so it is not used there.
  final String? title;

  /// Body of the alert on iOS (see [title]).
  final String? body;

  /// Name of a sound file in the app bundle, such as `'arrived.caf'`, that
  /// iOS plays instead of the default sound. Android always plays the sound
  /// of the notification channel ([AndroidLiveUpdateOptions.channelId]).
  final String? iosSound;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdateAlert &&
      other.title == title &&
      other.body == body &&
      other.iosSound == iosSound;

  @override
  int get hashCode => Object.hash(title, body, iosSound);

  /// The [title] and [body] as they are, which can be personal: do not log
  /// it where others can read the log.
  @override
  String toString() =>
      'LiveUpdateAlert(title: $title, body: $body, iosSound: $iosSound)';
}

/// Options that only apply to Android notifications.
@immutable
final class AndroidLiveUpdateOptions {
  /// Creates Android options.
  const AndroidLiveUpdateOptions({
    this.channelId = defaultChannelId,
    this.channelName,
    this.smallIcon,
    this.shortCriticalText,
    this.color,
    this.when,
    this.showChronometer = false,
    this.mode = AndroidLiveUpdateMode.liveUpdate,
    @experimental this.bodySemanticStyle,
    @experimental this.progressSemanticStyle,
    this.progressSegments = const [],
    this.progressPoints = const [],
    this.progressTrackerIcon,
    this.timeoutAfter,
    this.lockScreenVisibility = AndroidLockScreenVisibility.private,
    this.maxDuration = const Duration(hours: 8),
    this.removeAtEnd = false,
    this.removeAtCountdownEnd = true,
    @experimental this.customLayout,
    this.separator = defaultSeparator,
  });

  /// The [separator] used when none is given: a middle dot with a space on
  /// each side.
  static const defaultSeparator = ' \u00b7 ';

  /// The channel id used when none is given: [channelId] and
  /// `LiveUpdates.diagnose(androidChannelId:)` default to it.
  static const defaultChannelId = 'live_updates';

  /// Notification channel id. The channel is created on first use.
  final String channelId;

  /// Name of the notification channel, shown in the system settings.
  ///
  /// The first live update on a channel creates it with this name ("Live
  /// updates" when `null` or blank). When [LiveUpdates.start],
  /// [LiveUpdates.startOrUpdate], [LiveUpdate.update] or [LiveUpdate.end]
  /// passes a name that differs from the channel's, the channel is renamed;
  /// `null` or a blank name keeps its name. Only the name changes: the
  /// importance and the other settings of a channel are the user's. Pass
  /// the name in the user's language, and again after the language changes.
  ///
  /// Remote payloads create the default channel as "Live updates" and never
  /// rename a channel, and neither do scheduled updates when they are shown.
  /// See [Android limits](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/platform-limits.md#android-limits) for a
  /// channel that a remote `start` may create first.
  final String? channelName;

  /// Small icon of the notification on Android, used instead of
  /// [LiveUpdateContent.icon]. The system shows it in the status bar, in the
  /// Live Update chip and in the notification header.
  ///
  /// Android draws only the alpha channel of a small icon (in white or in
  /// [color]), so use a single-color drawable or asset with transparency;
  /// a full-color picture such as the app icon becomes a solid shape. See
  /// [LiveUpdateIcon] for the order and the default.
  final LiveUpdateIcon? smallIcon;

  /// Short text for the status bar chip of a promoted Live Update, such as
  /// "5 min". Android shows it in full only when it is shorter than 7
  /// characters; longer text may be cut.
  final String? shortCriticalText;

  /// Accent color of the notification, used instead of
  /// [LiveUpdateContent.color].
  final Color? color;

  /// Time shown in the notification, or the chronometer base when
  /// [showChronometer] is set.
  final DateTime? when;

  /// Show a running chronometer based on [when] instead of a timestamp.
  final bool showChronometer;

  /// How the notification is shown on Android 16 and later (older versions
  /// always show a regular ongoing notification with a progress bar).
  ///
  /// Android reserves Live Updates ([AndroidLiveUpdateMode.liveUpdate]) for
  /// ongoing, user-initiated, time-sensitive activities such as navigation,
  /// calls, rides or food delivery, and not for ads, promotions, chat
  /// messages, alerts, upcoming calendar events or quick access to app
  /// features. Use [AndroidLiveUpdateMode.ongoing] or
  /// [AndroidLiveUpdateMode.classic] for anything else.
  final AndroidLiveUpdateMode mode;

  /// Semantic color of [LiveUpdateContent.body] (Android 17+). The system
  /// picks the actual color, and only applies it to promoted Live Updates.
  /// Not visible on Android 17 when [LiveUpdateContent.metrics] are set,
  /// because the body is not shown.
  @experimental
  final LiveUpdateSemanticStyle? bodySemanticStyle;

  /// Semantic color of the progress bar (Android 17+, promoted Live Updates).
  /// Used when there are no [progressSegments].
  @experimental
  final LiveUpdateSemanticStyle? progressSemanticStyle;

  /// Parts of the progress bar, such as the stages of a delivery (Android
  /// 16+ `ProgressStyle`). Lengths are relative; [LiveUpdateContent.progress]
  /// still runs from 0 to 1 over the whole bar.
  ///
  /// Shown only with a [LiveUpdateContent.progress] (or
  /// [LiveUpdateContent.steps]), and not on Android 17
  /// when [LiveUpdateContent.metrics] are set (they replace the progress
  /// bar). The same applies
  /// to [progressPoints] and [progressTrackerIcon].
  final List<AndroidProgressSegment> progressSegments;

  /// Marks on the progress bar, such as stops (Android 16+).
  final List<AndroidProgressPoint> progressPoints;

  /// Icon shown at the current position of the progress bar, such as a
  /// car or a parcel (Android 16+). A [LiveUpdateIcon.native] drawable or a
  /// [LiveUpdateIcon.asset]; one that cannot be found (or a symbol) shows no
  /// tracker and logs a warning.
  final LiveUpdateIcon? progressTrackerIcon;

  /// Removes the notification after this time (at least one minute, counted
  /// from the latest post) even if the app is not running, so a forgotten
  /// update does not stay on screen. A timed-out update reports
  /// [LiveUpdateState.ended], and its key can be started again.
  /// Android 8+; on iOS use [IosLiveUpdateOptions.staleDate] and end the
  /// activity.
  final Duration? timeoutAfter;

  /// How much of the notification a secure lock screen shows. See
  /// [AndroidLockScreenVisibility].
  final AndroidLockScreenVisibility lockScreenVisibility;

  /// How long the notification is shown at most, counted from when the
  /// live update started (later updates do not reset it), even if the app
  /// is not running. The update then reports [LiveUpdateState.ended]. `null`
  /// means no limit. Android 8+.
  ///
  /// The default of eight hours matches iOS, where the system ends a Live
  /// Activity after at most eight hours (and keeps it on the Lock Screen for
  /// up to four more). Content without [LiveUpdateContent.android] and
  /// remote payloads without `maxDurationMillis` use the default too.
  final Duration? maxDuration;

  /// Removes the notification at [LiveUpdateContent.endAt] (exactly, even
  /// if the app is not running) instead of showing
  /// [LiveUpdateContent.endedContent]. Android 8+.
  final bool removeAtEnd;

  /// Removes the notification when the countdown of [LiveUpdateContent.timer]
  /// ends (exactly, even if the app is not running), because an Android
  /// notification's countdown cannot stop at zero and would count below it.
  /// iOS stops the countdown at zero and keeps showing the activity. The
  /// update then reports [LiveUpdateState.ended]. Content whose countdown is
  /// already over is still shown, without the timer. When
  /// [LiveUpdateContent.endedContent] replaces the content at an
  /// [LiveUpdateContent.endAt] up to that time, it does so instead, if the
  /// app may set exact alarms (else the removal wins, as the replacement
  /// could come late; and should the alarm not come, the notification is
  /// removed 10 minutes after the countdown). Only [LiveUpdateTimer.countdown] is covered, not
  /// timer metrics. Pass `false` to keep the notification, for example when
  /// your server updates it at that time. Android 8+.
  final bool removeAtCountdownEnd;

  /// Shows the notification with layouts of your own (XML files in
  /// `res/layout`) instead of the system template, which the app fills
  /// by view id. See [AndroidCustomLayout] and
  /// [Customizing the Android notification](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/custom-layouts.md#customizing-the-android-notification).
  ///
  /// Android never promotes a notification with a custom layout to a Live
  /// Update, so it shows as a regular ongoing notification in every [mode],
  /// the default one included; progress styles, `MetricStyle`, the status
  /// bar chip and [shortCriticalText] are not used.
  /// Android 12+ draws the layout inside the system's notification frame
  /// (with the app icon and name); for apps that target Android 12+, the
  /// custom content of the collapsed notification is at most 48 dp high.
  /// The lock screen version made from
  /// [LiveUpdateContent.publicContent] keeps the system template. A layout
  /// that cannot be found shows the system template, with a warning in the
  /// log.
  @experimental
  final AndroidCustomLayout? customLayout;

  /// What Android puts between the parts of the notification text, such as
  /// `' | '` (default [defaultSeparator], `' · '`).
  ///
  /// The parts are the body, [LiveUpdateContent.caption], and as text the
  /// paused time of the timer, the steps ("2/4 Preparing"), the journey
  /// ("From → To") and the metrics ("Label: value unit"). On Android 16+
  /// (Live Update and ongoing modes) they follow each other in that order on
  /// the line below the title, where iOS shows the body, the caption and the
  /// secondary row ("On the way · Order #1234 · 2/4 Preparing"). The
  /// collapsed notification shows one line, so a long body can cut off what
  /// follows; expanded, the text wraps (to fewer lines with a progress
  /// bar). Android 17 `MetricStyle` shows no notification text: the caption
  /// and the rest are the sub text then, in the header line. In classic
  /// mode and on Android 15 and earlier, the body and the caption are lines
  /// of their own and the separator joins the rest. A custom layout shows
  /// each part in its own view instead.
  ///
  /// At most 10 UTF-16 code units (an emoji counts as two or more); an
  /// empty or longer one shows the default, and [LiveUpdateContent.check]
  /// reports it ([LiveUpdateIssueCode.invalidSeparator]).
  final String separator;

  @override
  bool operator ==(Object other) =>
      other is AndroidLiveUpdateOptions &&
      other.channelId == channelId &&
      other.channelName == channelName &&
      other.smallIcon == smallIcon &&
      other.shortCriticalText == shortCriticalText &&
      other.color == color &&
      other.when == when &&
      other.showChronometer == showChronometer &&
      other.mode == mode &&
      other.bodySemanticStyle == bodySemanticStyle &&
      other.progressSemanticStyle == progressSemanticStyle &&
      listEquals(other.progressSegments, progressSegments) &&
      listEquals(other.progressPoints, progressPoints) &&
      other.progressTrackerIcon == progressTrackerIcon &&
      other.timeoutAfter == timeoutAfter &&
      other.lockScreenVisibility == lockScreenVisibility &&
      other.maxDuration == maxDuration &&
      other.removeAtEnd == removeAtEnd &&
      other.removeAtCountdownEnd == removeAtCountdownEnd &&
      other.customLayout == customLayout &&
      other.separator == separator;

  @override
  int get hashCode => Object.hash(
    // Nested: Object.hash takes at most 20 values.
    Object.hash(
      channelId,
      channelName,
      smallIcon,
      shortCriticalText,
      color,
      separator,
    ),
    when,
    showChronometer,
    mode,
    bodySemanticStyle,
    progressSemanticStyle,
    Object.hashAll(progressSegments),
    Object.hashAll(progressPoints),
    progressTrackerIcon,
    timeoutAfter,
    lockScreenVisibility,
    maxDuration,
    removeAtEnd,
    removeAtCountdownEnd,
    customLayout,
  );
}

/// Layouts of your own for an Android notification
/// ([AndroidLiveUpdateOptions.customLayout]), by resource name: `'courier'`
/// is the file `res/layout/courier.xml` of the app.
///
/// The library fills views with these ids (missing ones are skipped):
///
/// * `live_update_title` (`TextView`): [LiveUpdateContent.title].
/// * `live_update_body` (`TextView`): [LiveUpdateContent.body]; hidden
///   without one.
/// * `live_update_caption` (`TextView`): [LiveUpdateContent.caption];
///   hidden without one.
/// * `live_update_progress` (`ProgressBar`): [LiveUpdateContent.progress],
///   else how far the time of a countdown with a start is; hidden without
///   either.
/// * `live_update_timer` (`Chronometer`): [LiveUpdateContent.timer]
///   (stopped at the time of a paused timer); hidden without one or once a
///   countdown is over.
/// * `live_update_image` (`ImageView`): [LiveUpdateContent.image]; hidden
///   without one.
/// * `live_update_metric_0_label` to `live_update_metric_2_label` and
///   `live_update_metric_0_value` to `live_update_metric_2_value`
///   (`TextView`): the label and the value with its unit of the first three
///   [LiveUpdateContent.metrics] by position; a paused timer or stopwatch
///   shows its time. Hidden without that metric and for a running timer or
///   stopwatch, which text cannot count.
/// * `live_update_step_current` and `live_update_step_position`
///   (`TextView`): the label of the current stage of
///   [LiveUpdateContent.steps] and its position, such as "2/4"; hidden
///   without two or more stages.
/// * `live_update_journey_from`, `live_update_journey_to`,
///   `live_update_journey_from_detail` and `live_update_journey_to_detail`
///   (`TextView`): [LiveUpdateContent.journey]; hidden without one, the
///   details also without their value.
/// * `live_update_extra_<key>` (`TextView`): the value of
///   [LiveUpdateContent.extra] for `<key>`, made visible (keys starting
///   with `image_` are left out).
/// * `live_update_extra_image_<key>` (`ImageView`): the picture of
///   [LiveUpdateContent.extraImages] for `<key>`, made visible.
///
/// Views of extra values keep what the layout defines while the content has
/// no value for them, so give them `android:visibility="gone"`.
///
/// Remote payloads can only use layouts whose name starts with
/// `live_update_`.
///
/// `dart run live_updates:create android` writes a pair of layouts
/// to start from. The release build's resource shrinker removes layouts
/// that are only used by name; see
/// [Release builds](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/custom-layouts.md#release-builds) to keep them.
@experimental
@immutable
final class AndroidCustomLayout {
  /// Uses the layout named [collapsed], and [expanded] (if given) when the
  /// notification is expanded.
  const AndroidCustomLayout(this.collapsed, {this.expanded})
    : assert(collapsed != '', 'collapsed must name a layout'),
      assert(expanded != '', 'expanded must name a layout or be null');

  /// Resource name of the layout of the collapsed notification, such as
  /// `'live_update_courier'` for `res/layout/live_update_courier.xml`.
  final String collapsed;

  /// Resource name of the layout of the expanded notification, or `null` to
  /// use [collapsed] there too.
  final String? expanded;

  @override
  bool operator ==(Object other) =>
      other is AndroidCustomLayout &&
      other.collapsed == collapsed &&
      other.expanded == expanded;

  @override
  int get hashCode => Object.hash(collapsed, expanded);

  @override
  String toString() => 'AndroidCustomLayout($collapsed, expanded: $expanded)';
}

/// The shape of the picture of a live update
/// ([LiveUpdateContent.imageShape]).
///
/// New values may be added in minor releases.
enum LiveUpdateImageShape {
  /// The platform's shape: on iOS a rounded square for the image (icons as
  /// they are), on Android the system's large icon.
  standard,

  /// A circle filled with the middle of the picture.
  circle,
}

/// What a secure Android lock screen shows of a notification
/// ([AndroidLiveUpdateOptions.lockScreenVisibility]).
///
/// There is no option to always show the full content: it would override
/// the person's choice to hide sensitive content.
///
/// New values may be added in minor releases.
enum AndroidLockScreenVisibility {
  /// Shows the full notification unless the person hides sensitive
  /// notification content on the lock screen; then
  /// [LiveUpdateContent.publicContent] when set, otherwise only basic
  /// information without the content (`Notification.VISIBILITY_PRIVATE`).
  private,

  /// Always shows nothing of the notification on a secure lock screen,
  /// whatever the person's setting (`Notification.VISIBILITY_SECRET`);
  /// [LiveUpdateContent.publicContent] is not used there.
  secret,
}

/// A part of the Android progress bar
/// ([AndroidLiveUpdateOptions.progressSegments]).
@immutable
final class AndroidProgressSegment {
  /// Creates a segment with a relative [length] (greater than 0).
  const AndroidProgressSegment(
    this.length, {
    this.color,
    @experimental this.semanticStyle,
  }) : assert(length > 0);

  /// Length relative to the other segments.
  final int length;

  /// Color of the segment.
  final Color? color;

  /// Semantic color (Android 17+, promoted Live Updates); wins over [color].
  @experimental
  final LiveUpdateSemanticStyle? semanticStyle;

  @override
  bool operator ==(Object other) =>
      other is AndroidProgressSegment &&
      other.length == length &&
      other.color == color &&
      other.semanticStyle == semanticStyle;

  @override
  int get hashCode => Object.hash(length, color, semanticStyle);
}

/// A mark on the Android progress bar
/// ([AndroidLiveUpdateOptions.progressPoints]).
@immutable
final class AndroidProgressPoint {
  /// Creates a point at [position], between 0 and 1 of the bar.
  const AndroidProgressPoint(
    this.position, {
    this.color,
    @experimental this.semanticStyle,
  }) : assert(position >= 0 && position <= 1);

  /// Position between 0 (start) and 1 (end).
  final double position;

  /// Color of the point.
  final Color? color;

  /// Semantic color (Android 17+, promoted Live Updates); wins over [color].
  @experimental
  final LiveUpdateSemanticStyle? semanticStyle;

  @override
  bool operator ==(Object other) =>
      other is AndroidProgressPoint &&
      other.position == position &&
      other.color == color &&
      other.semanticStyle == semanticStyle;

  @override
  int get hashCode => Object.hash(position, color, semanticStyle);
}

/// How an Android notification is shown ([AndroidLiveUpdateOptions.mode]).
///
/// New values may be added in minor releases.
enum AndroidLiveUpdateMode {
  /// Android 16+ styles (`ProgressStyle` with segments and points, Android
  /// 17 `MetricStyle`) and a request to promote the notification to a Live
  /// Update (status bar chip, top of the shade). Only for activities that fit
  /// Android's Live Update guidance.
  liveUpdate,

  /// The same Android 16+ styles, without asking for promotion: a regular
  /// ongoing notification.
  ongoing,

  /// A regular ongoing notification with the standard progress bar on every
  /// Android version, as on Android 15 and earlier. Progress segments and
  /// points, semantic colors and `shortCriticalText` are not used, metrics
  /// are added to the text, and the body is always shown.
  classic,
}

/// Meaning of a color in an Android 17 Live Update. Android chooses the
/// actual color so that it stays consistent across apps.
///
/// New values may be added in minor releases.
@experimental
enum LiveUpdateSemanticStyle {
  /// Neutral, informational content.
  info,

  /// A safe situation.
  safe,

  /// Caution.
  caution,

  /// Danger: stop.
  danger,
}

/// Kind of value held by an [LiveUpdateMetric].
///
/// New values may be added in minor releases; handle unknown values with a
/// default branch.
enum LiveUpdateMetricKind {
  /// [LiveUpdateMetric.integer].
  integer,

  /// [LiveUpdateMetric.decimal].
  decimal,

  /// [LiveUpdateMetric.text].
  text,

  /// [LiveUpdateMetric.timer].
  timer,

  /// [LiveUpdateMetric.stopwatch].
  stopwatch,

  /// [LiveUpdateMetric.pausedTimer].
  pausedTimer,

  /// [LiveUpdateMetric.pausedStopwatch].
  pausedStopwatch,
}

/// One value of [LiveUpdateContent.metrics].
///
/// Timers and stopwatches are counted by the system, so they keep running
/// without updates from the app.
@immutable
final class LiveUpdateMetric {
  /// A whole number, such as `1979` steps. Android stores it as a 32-bit
  /// integer, so larger values are clamped.
  const LiveUpdateMetric.integer(
    this.label,
    int this.value, {
    this.unit,
    @experimental this.semanticStyle,
  }) : kind = LiveUpdateMetricKind.integer,
       fractionDigits = null;

  /// A decimal number, such as `4.2` km, shown with at most
  /// [fractionDigits] digits after the decimal point. NaN and infinite values
  /// are left out.
  const LiveUpdateMetric.decimal(
    this.label,
    double this.value, {
    this.unit,
    this.fractionDigits = 1,
    @experimental this.semanticStyle,
  }) : kind = LiveUpdateMetricKind.decimal,
       assert(fractionDigits == null || fractionDigits >= 0);

  /// Short text, such as a gate or a platform number.
  const LiveUpdateMetric.text(
    this.label,
    String this.value, {
    this.unit,
    @experimental this.semanticStyle,
  }) : kind = LiveUpdateMetricKind.text,
       fractionDigits = null;

  /// A countdown to [end].
  const LiveUpdateMetric.timer(
    this.label,
    DateTime end, {
    @experimental this.semanticStyle,
  }) : kind = LiveUpdateMetricKind.timer,
       value = end,
       unit = null,
       fractionDigits = null;

  /// Time elapsed since [start].
  const LiveUpdateMetric.stopwatch(
    this.label,
    DateTime start, {
    @experimental this.semanticStyle,
  }) : kind = LiveUpdateMetricKind.stopwatch,
       value = start,
       unit = null,
       fractionDigits = null;

  /// A paused countdown with [remaining] time left.
  const LiveUpdateMetric.pausedTimer(
    this.label,
    Duration remaining, {
    @experimental this.semanticStyle,
  }) : kind = LiveUpdateMetricKind.pausedTimer,
       value = remaining,
       unit = null,
       fractionDigits = null;

  /// A paused stopwatch showing [elapsed].
  const LiveUpdateMetric.pausedStopwatch(
    this.label,
    Duration elapsed, {
    @experimental this.semanticStyle,
  }) : kind = LiveUpdateMetricKind.pausedStopwatch,
       value = elapsed,
       unit = null,
       fractionDigits = null;

  /// What the value means, such as "Distance".
  final String label;

  /// Kind of [value].
  final LiveUpdateMetricKind kind;

  /// An `int`, `double`, `String`, `DateTime` or `Duration`, depending on
  /// [kind]. The getters below give it with its type.
  final Object value;

  /// The number of [LiveUpdateMetricKind.integer], else `null`.
  int? get intValue =>
      kind == LiveUpdateMetricKind.integer ? value as int : null;

  /// The number of [LiveUpdateMetricKind.decimal], else `null`.
  double? get doubleValue =>
      kind == LiveUpdateMetricKind.decimal ? value as double : null;

  /// The text of [LiveUpdateMetricKind.text], else `null`.
  String? get stringValue =>
      kind == LiveUpdateMetricKind.text ? value as String : null;

  /// The end of a [LiveUpdateMetricKind.timer] or the start of a
  /// [LiveUpdateMetricKind.stopwatch], else `null`.
  DateTime? get dateTimeValue => switch (kind) {
    LiveUpdateMetricKind.timer ||
    LiveUpdateMetricKind.stopwatch => value as DateTime,
    _ => null,
  };

  /// The time left of a [LiveUpdateMetricKind.pausedTimer] or the time shown
  /// by a [LiveUpdateMetricKind.pausedStopwatch], else `null`.
  Duration? get durationValue => switch (kind) {
    LiveUpdateMetricKind.pausedTimer ||
    LiveUpdateMetricKind.pausedStopwatch => value as Duration,
    _ => null,
  };

  /// Unit shown with a number or text, such as "km".
  final String? unit;

  /// Maximum digits after the decimal point of [LiveUpdateMetricKind.decimal].
  final int? fractionDigits;

  /// Semantic color of the value on a promoted Android 17 Live Update.
  @experimental
  final LiveUpdateSemanticStyle? semanticStyle;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdateMetric &&
      other.label == label &&
      other.kind == kind &&
      other.value == value &&
      other.unit == unit &&
      other.fractionDigits == fractionDigits &&
      other.semanticStyle == semanticStyle;

  @override
  int get hashCode =>
      Object.hash(label, kind, value, unit, fractionDigits, semanticStyle);
}

/// Lifecycle state of a live update.
///
/// No values are added in minor releases.
enum LiveUpdateState {
  /// Visible and updatable.
  active,

  /// Past [LiveUpdateContent.endAt] (on iOS also an
  /// [IosLiveUpdateOptions.staleDate]); update it or end it.
  stale,

  /// Ended by the app or a remote update (on Android also removed by
  /// [AndroidLiveUpdateOptions.timeoutAfter], [AndroidLiveUpdateOptions.maxDuration],
  /// [AndroidLiveUpdateOptions.removeAtEnd] or at the end of a countdown); may
  /// still be visible until
  /// its dismissal time (see [LiveUpdate.end]).
  ended,

  /// Removed from the screen, by the system or the user. On Android not
  /// reported for the notification that stays after [LiveUpdate.end].
  dismissed,
}

/// How Android times a scheduled live update ([LiveUpdates.schedule]).
///
/// Android delivers alarms on time only to apps that may schedule exact
/// alarms: the app has to declare the `SCHEDULE_EXACT_ALARM` permission in
/// its manifest (this package does not), and from Android 14 on the user
/// has to allow it, as it is denied by default for most apps (see
/// [LiveUpdates.canScheduleExactly] and [LiveUpdates.openExactAlarmSettings]).
/// Without it the update is shown within [window] after the scheduled time,
/// or later while the device is in Doze.
@immutable
final class AndroidScheduleOptions {
  /// Creates Android scheduling options.
  const AndroidScheduleOptions({
    this.exact = true,
    this.window = const Duration(minutes: 10),
  });

  /// Whether to use an exact alarm when the app may schedule one. When
  /// `false`, or when it may not, the update is shown within [window].
  final bool exact;

  /// How late after the scheduled time Android may show the update when
  /// it does not use an exact alarm. Android may stretch short windows
  /// (by default to at least ten minutes) to save battery. [Duration.zero]
  /// is the shortest window: it does not ask for an exact alarm.
  final Duration window;

  @override
  bool operator ==(Object other) =>
      other is AndroidScheduleOptions &&
      other.exact == exact &&
      other.window == window;

  @override
  int get hashCode => Object.hash(exact, window);

  @override
  String toString() => 'AndroidScheduleOptions(exact: $exact, window: $window)';
}

/// How a live update receives pushes from your server on iOS: not at all
/// ([none], the default), with its own APNs token ([token]) or through an
/// APNs broadcast channel ([LiveUpdatePush.channel]).
///
/// Android ignores it: remote updates arrive there as payloads (see
/// [LiveUpdates.handleRemotePayload]); broadcast with FCM topics.
@immutable
final class LiveUpdatePush {
  const LiveUpdatePush._(this.usesToken, this.channelId);

  /// Subscribes the Live Activity to the APNs broadcast channel [channelId]
  /// (iOS 18+), so one push updates every device on that channel, such as a
  /// sports score. Create the channel with APNs' channel management API (see
  /// `tool/send_push.dart`); it needs Broadcast Capability for the App ID.
  /// Broadcasts can update and end activities but not start them. Calls with
  /// it throw [LiveUpdateException] ([LiveUpdateFailure.unsupported]) before
  /// iOS 18 and in [LiveUpdates.schedule] (a scheduled activity cannot join
  /// a channel), and [ArgumentError] when [channelId] is empty.
  const LiveUpdatePush.channel(String channelId) : this._(false, channelId);

  /// No pushes: only the app updates the live update.
  static const none = LiveUpdatePush._(false, null);

  /// A push token for this live update (see [LiveUpdate.pushTokens]), so your
  /// server can update and end it. It needs the Push Notifications
  /// capability. A scheduled update gets its token once it starts.
  static const token = LiveUpdatePush._(true, null);

  /// Whether the live update gets its own push token ([token]).
  final bool usesToken;

  /// The broadcast channel ([LiveUpdatePush.channel]), else `null`.
  final String? channelId;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdatePush &&
      other.usesToken == usesToken &&
      other.channelId == channelId;

  @override
  int get hashCode => Object.hash(usesToken, channelId);

  @override
  String toString() => switch (this) {
    LiveUpdatePush(:final channelId?) => 'LiveUpdatePush.channel($channelId)',
    LiveUpdatePush(usesToken: true) => 'LiveUpdatePush.token',
    _ => 'LiveUpdatePush.none',
  };
}

/// A push token issued by the platform.
@immutable
final class LiveUpdatePushToken {
  /// Creates a push token.
  const LiveUpdatePushToken(this.hex);

  /// Token as a lowercase hex string, ready for APNs.
  final String hex;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdatePushToken && other.hex == hex;

  @override
  int get hashCode => hex.hashCode;

  @override
  // The token is a credential for pushing to this device: keep it out of logs.
  String toString() => 'LiveUpdatePushToken(<redacted>)';
}

/// What a [LiveUpdateToken] is for.
///
/// New values may be added in minor releases: give a `switch` over it a
/// default branch.
enum LiveUpdateTokenType {
  /// Firebase Installation ID of this app instance, the recommended FCM send
  /// target. Only from `LiveUpdatesFcm.tokens` of the `live_updates_fcm`
  /// package.
  fcmInstallationId,

  /// Legacy FCM registration token. Only from `LiveUpdatesFcm.tokens` of the
  /// `live_updates_fcm` package, with `includeRegistrationToken: true`.
  fcmRegistrationToken,

  /// iOS push-to-start token: starts a Live Activity remotely (iOS 17.2+).
  pushToStart,

  /// iOS push token of one running Live Activity, started with
  /// [LiveUpdatePush.token]: updates or ends it.
  activity,
}

/// A token to register with your server, from [LiveUpdates.tokens].
@immutable
final class LiveUpdateToken {
  /// Creates a token.
  const LiveUpdateToken({
    required this.type,
    required this.value,
    this.updateId,
    this.key,
  });

  /// What the token is for.
  final LiveUpdateTokenType type;

  /// The token. APNs tokens are lowercase hex; FCM values are opaque
  /// strings.
  final String value;

  /// [LiveUpdate.id] for [LiveUpdateTokenType.activity] tokens, else `null`.
  final String? updateId;

  /// [LiveUpdate.key] of that update, so your server can address it by your
  /// own id (the same id Android uses as `live_updates_id`).
  final String? key;

  @override
  bool operator ==(Object other) =>
      other is LiveUpdateToken &&
      other.type == type &&
      other.value == value &&
      other.updateId == updateId &&
      other.key == key;

  @override
  int get hashCode => Object.hash(type, value, updateId, key);

  @override
  // Tokens are credentials for pushing to this device: keep them out of
  // logs, and the key too (on Android it is the update id of an update
  // started with a key).
  String toString() {
    final id = updateId;
    return 'LiveUpdateToken(${type.name}${id == null ? '' : ', ${logId(id)}'})';
  }
}

/// Why a [LiveUpdateException] was thrown, in terms shared by both
/// platforms.
///
/// New values may be added in minor releases; handle unknown values with a
/// default branch.
enum LiveUpdateFailure {
  /// The user turned live updates off: Live Activities for the app on iOS,
  /// notifications for the app or for its channel on Android. See
  /// [LiveUpdates.openSettings]. Android reports only this reason, [ended]
  /// and [other].
  disabled,

  /// iOS: too many Live Activities are running, for the app or on the
  /// device.
  limitReached,

  /// iOS: the app must be in the foreground, for example to start a Live
  /// Activity or to schedule one.
  notInForeground,

  /// iOS: the device or this iOS version does not support the call, for
  /// example [LiveUpdates.schedule] before iOS 26 or a broadcast channel
  /// before iOS 18.
  unsupported,

  /// The live update can no longer be updated ([LiveUpdate.update]): it
  /// ended, the user dismissed it, or the system no longer lists it. Start a
  /// new one if it is still needed, for example with
  /// [LiveUpdates.startOrUpdate] (which does not show a key the user
  /// dismissed).
  ended,

  /// Any other failure; see [LiveUpdateException.message].
  other,
}

/// Thrown when the platform rejects a live update operation.
final class LiveUpdateException implements Exception {
  /// Creates an exception with a platform [message] and, when known, the
  /// [reason].
  const LiveUpdateException(
    this.message, {
    this.reason = LiveUpdateFailure.other,
  });

  /// Platform-provided description.
  final String message;

  /// Why the operation failed, to decide what to tell the user, such as
  /// offering [LiveUpdates.openSettings] for [LiveUpdateFailure.disabled].
  /// [LiveUpdateFailure.other] when the platform gives no specific reason.
  final LiveUpdateFailure reason;

  @override
  String toString() => 'LiveUpdateException: $message';
}
