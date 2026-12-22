import 'dart:ui' show CallbackHandle, DartPluginRegistrant, PluginUtilities;

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;

import 'log_id.dart';
import 'models.dart';
import 'platform/live_updates_platform.dart';

/// Handles a button press made while the app is in the background or not
/// running (see `LiveUpdates.setBackgroundActionHandler`).
typedef LiveUpdateActionHandler = Future<void> Function(
  LiveUpdateActionEvent event,
);

/// Registers [handler] for presses that no Dart listener of the app takes
/// (all of them while the app is in the background).
Future<void> registerBackgroundActionHandler(
  LiveUpdateActionHandler handler,
) async {
  final callback = PluginUtilities.getCallbackHandle(handler);
  if (callback == null) {
    throw ArgumentError.value(
      handler,
      'handler',
      'Must be a top-level or static function annotated with '
          "@pragma('vm:entry-point')",
    );
  }
  final dispatcher = PluginUtilities.getCallbackHandle(
    liveUpdatesBackgroundMain,
  )!;
  await LiveUpdatesPlatform.instance.setBackgroundActionHandler(
    dispatcher.toRawHandle(),
    callback.toRawHandle(),
  );
}

/// Entry point of the headless engine the plugin starts for background
/// button presses. Runs the registered handler for every queued press, then
/// tells the platform it is done so the engine can be shut down.
@pragma('vm:entry-point')
Future<void> liveUpdatesBackgroundMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  await runBackgroundActions(
    LiveUpdatesPlatform.instance,
    (raw) => PluginUtilities.getCallbackFromHandle(
      CallbackHandle.fromRawHandle(raw),
    ),
  );
}

/// Whether this isolate is running the background action handler
/// ([runBackgroundActions]).
bool _inBackgroundRun = false;
bool _warnedAboutListening = false;

/// Reports in debug builds, once per run, that presses do not reach
/// `LiveUpdates.onAction` or `LiveUpdate.actions` inside the background
/// action handler: the plugin ignores those listeners there, so that the
/// handler's engine (such as code it shares with the app) does not take the
/// presses meant for the app.
void warnIfListeningInBackground() {
  assert(() {
    if (_inBackgroundRun && !_warnedAboutListening) {
      _warnedAboutListening = true;
      debugPrint(
        'live_updates: LiveUpdates.onAction and LiveUpdate.actions get no '
        'presses inside the background action handler, which gets each '
        'press as its argument.',
      );
    }
    return true;
  }());
}

/// Runs the handler that [resolve] finds for the stored handle on every
/// queued press, one at a time, until the queue is empty, then reports done.
/// Each press is reported handled once its handler returned (or threw): the
/// platform queues a press again when the run stops before that.
///
/// Without a handler (removed from the app, or not an entry point) the
/// queued presses are dropped: otherwise the platform would start an engine
/// for them again and again.
@visibleForTesting
Future<void> runBackgroundActions(
  LiveUpdatesPlatform platform,
  Function? Function(int raw) resolve,
) async {
  _inBackgroundRun = true;
  _warnedAboutListening = false;
  try {
    final raw = await platform.backgroundActionHandler();
    final handler = raw == null ? null : resolve(raw);
    if (handler is! LiveUpdateActionHandler) {
      final dropped = await platform.takeQueuedActions();
      debugPrint(
        'live_updates: no background action handler; '
        'dropped ${dropped.length} press(es)',
      );
      return;
    }
    // Presses that arrive while the handler runs are queued too: keep
    // taking until the queue is empty. One at a time, so a run that stops
    // (it took too long) loses none: the platform still has the rest.
    for (
      var event = await platform.takeQueuedAction();
      event != null;
      event = await platform.takeQueuedAction()
    ) {
      try {
        await handler(event);
      } on Object catch (error) {
        debugPrint(
          'live_updates: background action handler failed: ${logError(error)}',
        );
      }
      await platform.queuedActionHandled(event.id);
    }
  } on Object catch (error) {
    debugPrint('live_updates: background actions failed: ${logError(error)}');
  } finally {
    _inBackgroundRun = false;
    await platform.backgroundActionsDone();
  }
}
