import 'package:live_updates/live_updates.dart';

import 'recipe.dart';

/// Stages of a train trip, in order.
enum TripStage { boarding, onBoard, arrived }

/// A train trip: the stations with their times (iOS journey layout, Android
/// "from → to" in the text), the platform and seat in the caption, and a
/// countdown to the departure, then to the arrival.
///
/// [progress] is how far the train has gone, between 0 and 1. When the
/// train is late, post the new [arriveAt] with the delay in [delay]: the
/// times and the countdown follow it, and the body says so. [notify] makes
/// a sound with this post: pass it for a change the traveler must notice,
/// such as a new platform, not with every update.
LiveUpdateContent tripContent({
  required TripStage stage,
  required String from,
  required String to,
  required String platform,
  required String seat,
  required DateTime departAt,
  required DateTime arriveAt,
  Duration delay = Duration.zero,
  double progress = 0,
  bool notify = false,
}) {
  final late = delay > Duration.zero;
  return LiveUpdateContent(
    title: switch (stage) {
      TripStage.boarding => 'Train to $to',
      TripStage.onBoard => 'On the way to $to',
      TripStage.arrived => 'Arrived in $to',
    },
    body: switch (stage) {
      TripStage.boarding => 'Departs at ${hhmm(departAt)}',
      TripStage.onBoard when late =>
        '${delay.inMinutes} min late, arriving at ${hhmm(arriveAt)}',
      TripStage.onBoard => 'Arriving at ${hhmm(arriveAt)}',
      TripStage.arrived => 'Have a good day',
    },
    caption: stage == TripStage.arrived ? null : 'Platform $platform, $seat',
    icon: const LiveUpdateIcon.symbol('tram.fill'),
    route: '/trips/current',
    progress: switch (stage) {
      TripStage.boarding => 0,
      TripStage.onBoard => progress,
      TripStage.arrived => 1,
    },
    journey: LiveUpdateJourney(
      from: from,
      to: to,
      fromDetail: hhmm(departAt),
      toDetail: hhmm(arriveAt),
    ),
    timer: switch (stage) {
      TripStage.boarding => LiveUpdateTimer.countdown(departAt),
      TripStage.onBoard => LiveUpdateTimer.countdown(arriveAt),
      TripStage.arrived => null,
    },
    alert: notify ? LiveUpdateAlert(title: 'Platform $platform') : null,
    ios: IosLiveUpdateOptions(
      layout: IosLiveUpdateLayout.journey,
      compactTrailing: stage == TripStage.arrived
          ? IosIslandContent.progress
          : IosIslandContent.timer,
    ),
    android: const AndroidLiveUpdateOptions(
      smallIcon: LiveUpdateIcon.native('ic_stat_train'),
      // Keep the notification when a countdown ends: the train may be late.
      removeAtCountdownEnd: false,
    ),
  );
}

/// Simulates a trip: boarding, then on board (with a delay on the way),
/// then the arrival.
class TripRecipe extends Recipe {
  var _stage = TripStage.boarding;
  var _progress = 0.0;
  var _delay = Duration.zero;
  late DateTime _departAt = _newDeparture();

  static DateTime _newDeparture() =>
      DateTime.now().add(const Duration(minutes: 8));

  DateTime get _arriveAt =>
      _departAt.add(const Duration(minutes: 52)).add(_delay);

  @override
  String get name => 'Train trip';

  @override
  String get description =>
      'Stations, times and a countdown (journey layout). Next: departure, '
      'a delay, the arrival';

  @override
  LiveUpdateContent content() => tripContent(
    stage: _stage,
    from: 'Central',
    to: 'Harbor',
    platform: '4',
    seat: 'car 7, seat 12A',
    departAt: _departAt,
    arriveAt: _arriveAt,
    delay: _delay,
    progress: _progress,
  );

  @override
  bool next() {
    switch (_stage) {
      case TripStage.boarding:
        _stage = TripStage.onBoard;
        _progress = 0.1;
      case TripStage.onBoard when _delay == Duration.zero:
        _delay = const Duration(minutes: 5);
        _progress = 0.5;
      case TripStage.onBoard:
        _stage = TripStage.arrived;
      case TripStage.arrived:
        return false;
    }
    return true;
  }

  @override
  void reset() {
    _stage = TripStage.boarding;
    _progress = 0;
    _delay = Duration.zero;
    _departAt = _newDeparture();
  }
}
