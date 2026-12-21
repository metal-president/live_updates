import 'package:live_updates/live_updates.dart';

import 'recipe.dart';

/// Stages of a delivery, in order.
enum DeliveryStage { ordered, preparing, onTheWay, delivered }

const _stageLabels = ['Ordered', 'Preparing', 'On the way', 'Delivered'];

/// Delivery tracking: the stages of the order (iOS stepper layout, Android
/// 16+ progress segments) and a countdown to the estimated arrival (in the
/// Dynamic Island and on Android; the stepper layout on the iOS Lock Screen
/// shows the stages only).
///
/// The countdown is counted by the system, so only a new stage or a new
/// [eta] needs an update. [endAt] switches the update to "Should have
/// arrived" at the estimated time, even if the app is not running (on
/// Android on time only with exact alarms, see
/// [LiveUpdates.canScheduleExactly]); post the delivered stage when the
/// order really arrives. Android would otherwise remove the notification
/// when its countdown ends, so that is turned off here
/// ([AndroidLiveUpdateOptions.removeAtCountdownEnd]).
LiveUpdateContent deliveryContent({
  required String orderNumber,
  required DeliveryStage stage,
  required DateTime eta,
}) {
  final delivered = stage == DeliveryStage.delivered;
  return LiveUpdateContent(
    title: 'Order $orderNumber',
    body: switch (stage) {
      DeliveryStage.ordered => 'Waiting for the shop',
      DeliveryStage.preparing => 'Your order is being prepared',
      DeliveryStage.onTheWay => 'Arriving at ${hhmm(eta)}',
      DeliveryStage.delivered => 'Delivered',
    },
    icon: const LiveUpdateIcon.symbol('shippingbox.fill'),
    route: '/orders/$orderNumber',
    steps: LiveUpdateSteps(_stageLabels, current: stage.index),
    timer: delivered ? null : LiveUpdateTimer.countdown(eta),
    endAt: delivered ? null : eta,
    endedContent: delivered
        ? null
        : LiveUpdateEndedContent(
            title: 'Order $orderNumber',
            body: 'Should have arrived',
            icon: const LiveUpdateIcon.symbol('checkmark.circle.fill'),
          ),
    // Only the change the user must notice makes a sound.
    alert: delivered
        ? const LiveUpdateAlert(title: 'Your order is here')
        : null,
    ios: IosLiveUpdateOptions(
      layout: IosLiveUpdateLayout.stepper,
      compactTrailing: delivered
          ? IosIslandContent.body
          : IosIslandContent.timer,
    ),
    android: const AndroidLiveUpdateOptions(
      smallIcon: LiveUpdateIcon.native('ic_stat_parcel'),
      removeAtCountdownEnd: false,
    ),
  );
}

/// Simulates an order going through the stages.
class DeliveryRecipe extends Recipe {
  var _stage = DeliveryStage.ordered;
  late DateTime _eta = _newEta();

  static DateTime _newEta() => DateTime.now().add(const Duration(minutes: 25));

  @override
  String get name => 'Delivery';

  @override
  String get description =>
      'Stages (stepper layout), with a countdown in the Dynamic Island and '
      'on Android. Next: the next stage';

  @override
  LiveUpdateContent content() =>
      deliveryContent(orderNumber: '#1234', stage: _stage, eta: _eta);

  @override
  bool next() {
    if (_stage == DeliveryStage.delivered) return false;
    _stage = DeliveryStage.values[_stage.index + 1];
    // The courier is closer: a new estimate.
    if (_stage == DeliveryStage.onTheWay) {
      _eta = DateTime.now().add(const Duration(minutes: 12));
    }
    return true;
  }

  @override
  void reset() {
    _stage = DeliveryStage.ordered;
    _eta = _newEta();
  }
}
