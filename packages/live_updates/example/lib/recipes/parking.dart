import 'package:live_updates/live_updates.dart';

import 'recipe.dart';

/// A parking session: a large countdown to the end of the paid time (iOS
/// timer layout), where the car is, and a button that adds time.
///
/// At [paidUntil], [LiveUpdateContent.endedContent] shows "Expired" even if
/// the app is not running (it makes no sound). On Android that needs exact
/// alarms ([LiveUpdates.canScheduleExactly]); without them the notification
/// is removed at [paidUntil]. Extending posts new content
/// with a later [paidUntil], which moves the countdown and that time.
/// Keep a session under 8 hours: iOS ends a Live Activity after that, and
/// Android removes the update ([AndroidLiveUpdateOptions.maxDuration]).
LiveUpdateContent parkingContent({
  required String spot,
  required DateTime paidUntil,
  Duration extendBy = const Duration(minutes: 30),
}) => LiveUpdateContent(
  title: 'Parking',
  body: spot,
  caption: 'Paid until ${hhmm(paidUntil)}',
  icon: const LiveUpdateIcon.symbol('parkingsign.circle.fill'),
  route: '/parking',
  timer: LiveUpdateTimer.countdown(paidUntil),
  endAt: paidUntil,
  endedContent: LiveUpdateEndedContent(
    title: 'Parking',
    body: 'Expired at ${hhmm(paidUntil)}',
    icon: const LiveUpdateIcon.symbol('exclamationmark.circle.fill'),
  ),
  actions: [
    LiveUpdateAction(
      id: 'extend',
      title: '+${extendBy.inMinutes} min',
      icon: const LiveUpdateIcon.symbol('plus'),
    ),
  ],
  ios: const IosLiveUpdateOptions(
    layout: IosLiveUpdateLayout.timer,
    compactTrailing: IosIslandContent.timer,
  ),
  android: const AndroidLiveUpdateOptions(
    smallIcon: LiveUpdateIcon.native('ic_stat_parking'),
  ),
);

/// Simulates 20 paid minutes that the button extends.
class ParkingRecipe extends Recipe {
  static const _extendBy = Duration(minutes: 30);

  /// The iOS limit of a Live Activity, and Android's default
  /// [AndroidLiveUpdateOptions.maxDuration].
  static const _maxDuration = Duration(hours: 8);

  late DateTime _startedAt;
  late DateTime _paidUntil;

  ParkingRecipe() {
    reset();
  }

  @override
  String get name => 'Parking';

  @override
  String get description =>
      'A large countdown to the end of the paid time (timer layout). Next or '
      'the button: 30 more minutes';

  @override
  LiveUpdateContent content() => parkingContent(
    spot: 'Level 2, space 45',
    paidUntil: _paidUntil,
    extendBy: _extendBy,
  );

  @override
  bool next() => _extend();

  @override
  bool onAction(String actionId) => actionId == 'extend' && _extend();

  /// Adds time, unless the session would outlast the live update. A real
  /// app would then remove the button.
  bool _extend() {
    // Expired: the new time counts from now.
    final now = DateTime.now();
    final until = (_paidUntil.isBefore(now) ? now : _paidUntil).add(_extendBy);
    if (until.isAfter(_startedAt.add(_maxDuration))) return false;
    _paidUntil = until;
    return true;
  }

  @override
  void reset() {
    _startedAt = DateTime.now();
    _paidUntil = _startedAt.add(const Duration(minutes: 20));
  }
}
