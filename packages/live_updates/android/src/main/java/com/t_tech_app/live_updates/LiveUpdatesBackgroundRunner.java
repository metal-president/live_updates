package com.t_tech_app.live_updates;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import androidx.annotation.Nullable;
import io.flutter.FlutterInjector;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.embedding.engine.dart.DartExecutor;
import io.flutter.embedding.engine.loader.FlutterLoader;
import io.flutter.view.FlutterCallbackInformation;

/**
 * Runs the Dart background action handler in a headless engine for presses
 * that no Dart listener of the app takes (all of them while the app is in the
 * background).
 */
final class LiveUpdatesBackgroundRunner {
  private static final String TAG = "live_updates";
  /** Broadcast receivers get about 10 s with goAsync(); stay below that. */
  private static final long TIMEOUT_MS = 9_000;

  @Nullable private static FlutterEngine engine;

  /** True while plugins attach to the headless engine (its constructor attaches them). */
  static boolean registeringPlugins;
  /** Receivers waiting for a run, with the take count that covers each press. */
  private static final RunWaiters<BroadcastReceiver.PendingResult> pending =
      new RunWaiters<>(BroadcastReceiver.PendingResult::finish);
  /** Runs started in a row for presses that arrived as a run finished. */
  private static int restarts;
  private static final int MAX_RESTARTS = 3;
  private static final Handler main = new Handler(Looper.getMainLooper());
  private static final Runnable timeout = LiveUpdatesBackgroundRunner::timedOut;

  private LiveUpdatesBackgroundRunner() {}

  @Nullable private static Context appContext;
  private static long dispatcher;

  /** Starts the engine (once) on the main thread; [result] is finished when done. */
  static void run(Context context, long dispatcherHandle, @Nullable BroadcastReceiver.PendingResult result) {
    final Context app = context.getApplicationContext();
    main.post(
        () -> {
          // The next take covers this press.
          if (result != null) pending.add(result, LiveUpdatesBridge.takeCount + 1);
          if (engine != null) return; // Already running: it drains the queue.
          appContext = app;
          dispatcher = dispatcherHandle;
          startEngine();
        });
  }

  /** On the main thread, with no engine running. */
  private static void startEngine() {
    Context app = appContext;
    if (app == null) return;
    // Start the deadline first: initialization can take a while.
    main.removeCallbacks(timeout);
    main.postDelayed(timeout, TIMEOUT_MS);
    try {
      // Loads the Flutter native library, needed for the callback lookup.
      FlutterLoader loader = FlutterInjector.instance().flutterLoader();
      loader.startInitialization(app);
      loader.ensureInitializationComplete(app, null);
      FlutterCallbackInformation info =
          FlutterCallbackInformation.lookupCallbackInformation(dispatcher);
      if (info == null) {
        Log.w(TAG, "Background action handler is not available; was the app updated?");
        stop(false, false);
        return;
      }
      registeringPlugins = true;
      try {
        engine = new FlutterEngine(app);
      } finally {
        registeringPlugins = false;
      }
      engine
          .getDartExecutor()
          .executeDartCallback(
              new DartExecutor.DartCallback(app.getAssets(), loader.findAppBundlePath(), info));
    } catch (Throwable e) {
      Log.e(TAG, "Could not start the background action handler", e);
      stop(false, false);
    }
  }

  /** Called from Dart when the handler finished. */
  static void finish() {
    main.post(() -> stop(true, false));
  }

  private static void timedOut() {
    stop(false, true);
  }

  /**
   * Shuts the engine down and finishes the receivers whose presses were taken. Presses the handler
   * did not finish are queued again. When the handler {@code finished}, presses still queued get a
   * new run, while their receivers keep waiting; after a timeout only presses the handler never
   * took do (one it did not finish in time would likely time out again at once, so it waits for
   * the next run), and none when the engine could not start.
   */
  private static void stop(boolean finished, boolean timedOut) {
    main.removeCallbacks(timeout);
    FlutterEngine e = engine;
    engine = null;
    if (e != null) e.destroy();
    LiveUpdatesBridge.requeueActionsInFlight();
    boolean restart =
        restarts < MAX_RESTARTS
            && (finished
                ? LiveUpdatesBridge.hasQueuedBackgroundActions()
                : timedOut && LiveUpdatesBridge.hasUntakenBackgroundActions());
    pending.finishCovered(restart ? LiveUpdatesBridge.takeCount : Integer.MAX_VALUE);
    if (restart) {
      restarts++;
      startEngine();
      if (engine != null) return;
    }
    restarts = 0;
    pending.finishAll();
  }
}
