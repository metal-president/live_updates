import 'package:live_updates/live_updates.dart';

import 'recipe.dart';

/// A cooking timer that can be paused: the time left and the current step
/// (iOS metrics layout, Android 17 `MetricStyle`).
///
/// While it runs, [end] is set and the system counts down. While it is
/// paused, [remaining] is set and the time left stays still
/// ([LiveUpdateMetric.pausedTimer]). The countdown is also the update's
/// [LiveUpdateContent.timer], which older Android versions show as the
/// notification's chronometer and the Dynamic Island shows in its compact
/// view.
///
/// At [end], [LiveUpdateContent.endedContent] shows "Ready" even if the app
/// is not running. On Android that needs exact alarms
/// ([LiveUpdates.canScheduleExactly]); without them the notification is
/// removed at [end]. It makes no sound: for an alarm, also schedule a
/// notification or send a push.
///
/// Android versions before 17 do not show paused timers, so the body says
/// how much time is left while paused.
LiveUpdateContent cookingTimerContent({
  required String dish,
  required String step,
  DateTime? end,
  Duration? remaining,
}) {
  assert((end == null) != (remaining == null), 'Pass end or remaining.');
  final running = end != null;
  return LiveUpdateContent(
    title: dish,
    body: running
        ? 'Ready at ${hhmm(end)}'
        : 'Paused, ${minutesSeconds(remaining!)} left',
    icon: const LiveUpdateIcon.symbol('timer'),
    route: '/timer',
    metrics: [
      if (running)
        LiveUpdateMetric.timer('Left', end)
      else
        LiveUpdateMetric.pausedTimer('Left', remaining!),
      LiveUpdateMetric.text('Step', step),
    ],
    timer: running ? LiveUpdateTimer.countdown(end) : null,
    endAt: end,
    endedContent: running
        ? LiveUpdateEndedContent(
            title: dish,
            body: 'Ready',
            icon: const LiveUpdateIcon.symbol('checkmark.circle.fill'),
          )
        : null,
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
      const LiveUpdateAction(
        id: 'cancel',
        title: 'Cancel',
        icon: LiveUpdateIcon.symbol('xmark'),
      ),
    ],
    ios: IosLiveUpdateOptions(
      layout: IosLiveUpdateLayout.metrics,
      compactTrailing: running ? IosIslandContent.timer : IosIslandContent.body,
    ),
    android: const AndroidLiveUpdateOptions(
      smallIcon: LiveUpdateIcon.native('ic_stat_timer'),
    ),
  );
}

/// Simulates a 10 minute timer that the buttons pause and resume.
class CookingTimerRecipe extends Recipe {
  static const _length = Duration(minutes: 10);

  DateTime? _end;
  Duration? _remaining;

  CookingTimerRecipe() {
    reset();
  }

  @override
  String get name => 'Cooking timer';

  @override
  String get description =>
      'A countdown that can be paused, and the step (metrics layout). Next '
      'or the buttons: pause and resume';

  @override
  LiveUpdateContent content() => cookingTimerContent(
    dish: 'Pasta',
    step: 'Boil',
    end: _end,
    remaining: _remaining,
  );

  @override
  bool next() {
    _toggle();
    return true;
  }

  @override
  bool onAction(String actionId) {
    if (actionId == 'pause' && _end != null ||
        actionId == 'resume' && _remaining != null) {
      _toggle();
      return true;
    }
    return false;
  }

  void _toggle() {
    if (_end case final end?) {
      final left = end.difference(DateTime.now());
      if (left <= Duration.zero) {
        // Already over: start again.
        reset();
        return;
      }
      _remaining = left;
      _end = null;
    } else {
      _end = DateTime.now().add(_remaining!);
      _remaining = null;
    }
  }

  @override
  void reset() {
    _end = DateTime.now().add(_length);
    _remaining = null;
  }
}
