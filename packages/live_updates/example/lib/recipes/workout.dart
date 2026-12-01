import 'package:live_updates/live_updates.dart';

import 'recipe.dart';

/// A workout: the time, the distance and the heart rate (iOS metrics layout,
/// Android 17 `MetricStyle`; older Android versions show the distance and
/// heart rate in the text and, while it runs, the time as the chronometer).
///
/// While it runs, [startedAt] is set (the time spent before the last pause
/// subtracted) and the system counts the time up. While it is paused,
/// [elapsed] is set and the time stays still
/// ([LiveUpdateMetric.pausedStopwatch]). Post new content when the distance
/// or heart rate changes noticeably, not every second: the system counts
/// the time.
LiveUpdateContent workoutContent({
  required String activity,
  required double distanceKm,
  required int heartRate,
  DateTime? startedAt,
  Duration? elapsed,
}) {
  assert(
    (startedAt == null) != (elapsed == null),
    'Pass startedAt or elapsed.',
  );
  final running = startedAt != null;
  return LiveUpdateContent(
    title: activity,
    // Android versions before 17 do not show a paused stopwatch.
    body: running ? 'In progress' : 'Paused at ${minutesSeconds(elapsed!)}',
    icon: const LiveUpdateIcon.symbol('figure.run'),
    route: '/workout',
    metrics: [
      if (running)
        LiveUpdateMetric.stopwatch('Time', startedAt)
      else
        LiveUpdateMetric.pausedStopwatch('Time', elapsed!),
      LiveUpdateMetric.decimal('Distance', distanceKm, unit: 'km'),
      LiveUpdateMetric.integer('Heart', heartRate, unit: 'bpm'),
    ],
    timer: running ? LiveUpdateTimer.stopwatch(startedAt) : null,
    actions: [
      if (running)
        const LiveUpdateAction(
          id: 'pause',
          title: 'Pause',
          icon: LiveUpdateIcon.symbol('pause.fill'),
        )
      else
        const LiveUpdateAction(
          id: 'resume',
          title: 'Resume',
          icon: LiveUpdateIcon.symbol('play.fill'),
        ),
      // Opens the app, which saves the workout and ends the update (in the
      // example, only while the Samples screen is open).
      const LiveUpdateAction(
        id: 'finish',
        title: 'Finish',
        icon: LiveUpdateIcon.symbol('stop.fill'),
        opensApp: true,
      ),
    ],
    ios: IosLiveUpdateOptions(
      layout: IosLiveUpdateLayout.metrics,
      compactTrailing: running ? IosIslandContent.timer : IosIslandContent.body,
    ),
    android: const AndroidLiveUpdateOptions(
      smallIcon: LiveUpdateIcon.native('ic_stat_workout'),
    ),
  );
}

/// Simulates a run: Next adds distance, the buttons pause and resume.
class WorkoutRecipe extends Recipe {
  DateTime? _startedAt;
  Duration? _elapsed;
  var _distanceKm = 0.0;
  var _heartRate = 0;

  WorkoutRecipe() {
    reset();
  }

  @override
  String get name => 'Workout';

  @override
  String get description =>
      'Time, distance and heart rate (metrics layout). Next: 400 m more; '
      'the buttons pause and resume';

  @override
  LiveUpdateContent content() => workoutContent(
    activity: 'Run',
    distanceKm: _distanceKm,
    heartRate: _heartRate,
    startedAt: _startedAt,
    elapsed: _elapsed,
  );

  @override
  bool next() {
    _distanceKm += .4;
    _heartRate = _heartRate >= 160 ? 140 : _heartRate + 5;
    return true;
  }

  @override
  bool onAction(String actionId) {
    if (actionId == 'pause' && _startedAt != null) {
      _elapsed = DateTime.now().difference(_startedAt!);
      _startedAt = null;
      return true;
    }
    if (actionId == 'resume' && _elapsed != null) {
      // Counting from a start moved forward by the paused time.
      _startedAt = DateTime.now().subtract(_elapsed!);
      _elapsed = null;
      return true;
    }
    return false;
  }

  @override
  bool finishesOn(String actionId) =>
      actionId == 'finish' || super.finishesOn(actionId);

  @override
  void reset() {
    _startedAt = DateTime.now();
    _elapsed = null;
    _distanceKm = 0;
    _heartRate = 120;
  }
}
