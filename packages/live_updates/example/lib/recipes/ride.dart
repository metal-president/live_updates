import 'package:live_updates/live_updates.dart';

import 'recipe.dart';

/// Stages of a ride, in order.
enum RideStage { driverOnTheWay, onTrip, arrived }

/// Ride hailing: from the pickup to the destination (iOS journey layout,
/// Android "from → to" in the text), the vehicle in the caption and a
/// countdown to the next arrival.
///
/// [progress] is how far the trip has gone, between 0 and 1. The buttons
/// are shown only while the driver is on the way: Call opens the app, and
/// Cancel asks to unlock the device first because it cannot be undone.
/// [notify] makes a sound with this post: pass it once, with the first post
/// of the trip, not with every update.
///
/// When the driver is late, post a new [pickupAt] or [arriveAt]. Android
/// would remove the notification when its countdown ends, so that is turned
/// off here ([AndroidLiveUpdateOptions.removeAtCountdownEnd]).
LiveUpdateContent rideContent({
  required RideStage stage,
  required String pickup,
  required String destination,
  required String vehicle,
  required DateTime pickupAt,
  required DateTime arriveAt,
  double progress = 0,
  bool notify = false,
}) {
  final arrived = stage == RideStage.arrived;
  return LiveUpdateContent(
    title: switch (stage) {
      RideStage.driverOnTheWay => 'Your driver is on the way',
      RideStage.onTrip => 'On the way to $destination',
      RideStage.arrived => 'You have arrived',
    },
    body: switch (stage) {
      RideStage.driverOnTheWay => 'Pickup at ${hhmm(pickupAt)}',
      RideStage.onTrip => 'Arriving at ${hhmm(arriveAt)}',
      RideStage.arrived => 'Thanks for riding',
    },
    caption: arrived ? null : vehicle,
    icon: const LiveUpdateIcon.symbol('car.fill'),
    route: '/ride',
    progress: switch (stage) {
      RideStage.driverOnTheWay => 0,
      RideStage.onTrip => progress,
      RideStage.arrived => 1,
    },
    journey: LiveUpdateJourney(
      from: pickup,
      to: destination,
      fromDetail: hhmm(pickupAt),
      toDetail: hhmm(arriveAt),
    ),
    timer: switch (stage) {
      RideStage.driverOnTheWay => LiveUpdateTimer.countdown(pickupAt),
      RideStage.onTrip => LiveUpdateTimer.countdown(arriveAt),
      RideStage.arrived => null,
    },
    actions: stage == RideStage.driverOnTheWay
        ? const [
            LiveUpdateAction(
              id: 'call',
              title: 'Call',
              icon: LiveUpdateIcon.symbol('phone.fill'),
              opensApp: true,
            ),
            LiveUpdateAction(
              id: 'cancel',
              title: 'Cancel',
              icon: LiveUpdateIcon.symbol('xmark'),
              requiresUnlock: true,
            ),
          ]
        : const [],
    alert: notify
        ? const LiveUpdateAlert(title: 'Your trip has started')
        : null,
    ios: IosLiveUpdateOptions(
      layout: IosLiveUpdateLayout.journey,
      compactTrailing: arrived
          ? IosIslandContent.progress
          : IosIslandContent.timer,
      expandedTrailing: arrived ? null : IosIslandContent.timer,
    ),
    android: const AndroidLiveUpdateOptions(
      smallIcon: LiveUpdateIcon.native('ic_stat_car'),
      removeAtCountdownEnd: false,
    ),
  );
}

/// Simulates a ride from the pickup to the destination.
class RideRecipe extends Recipe {
  var _stage = RideStage.driverOnTheWay;
  var _progress = 0.0;
  late DateTime _pickupAt;
  late DateTime _arriveAt;

  RideRecipe() {
    reset();
  }

  @override
  String get name => 'Ride';

  @override
  String get description =>
      'Pickup to destination with the vehicle (journey layout). Next: the '
      'driver arrives, then the trip goes on';

  @override
  LiveUpdateContent content() => rideContent(
    stage: _stage,
    pickup: 'Station',
    destination: 'Home',
    vehicle: 'Gray hatchback, AB 123',
    pickupAt: _pickupAt,
    arriveAt: _arriveAt,
    progress: _progress,
    // Once: the first post of the trip.
    notify: _stage == RideStage.onTrip && _progress == 0,
  );

  @override
  bool next() {
    switch (_stage) {
      case RideStage.driverOnTheWay:
        _stage = RideStage.onTrip;
        _arriveAt = DateTime.now().add(const Duration(minutes: 18));
      case RideStage.onTrip when _progress < .75:
        _progress += .25;
      case RideStage.onTrip:
        _stage = RideStage.arrived;
      case RideStage.arrived:
        return false;
    }
    return true;
  }

  @override
  void reset() {
    _stage = RideStage.driverOnTheWay;
    _progress = 0;
    _pickupAt = DateTime.now().add(const Duration(minutes: 4));
    _arriveAt = _pickupAt.add(const Duration(minutes: 18));
  }
}
