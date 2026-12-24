package com.t_tech_app.live_updates;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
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
  /**
   * Broadcast receivers get about 10 s with goAsync(); stay below that. Each receiver is finished
   * within this time of its press: a run ends by then, and one started again for presses it never
   * took ends before the receivers of those presses run out of time.
   */
  private static final long TIMEOUT_MS = 9_000;

  /**
   * A run started again does not wait for a receiver with less time left than this (it is
   * finished at once; its press stays queued for the run).
   */
  private static final long MIN_RUN_MS = 2_000;

  @Nullable private static FlutterEngine engine;

  /** True while plugins attach to the headless engine (its constructor attaches them). */
  static boolean registeringPlugins;
  /** Receivers waiting for a run, with their presses and deadlines. */
  private static final RunWaiters<BroadcastReceiver.PendingResult> pending =
      new RunWaiters<>(BroadcastReceiver.PendingResult::finish);
  /**
   * Counts the runs, so that the end of a run that already stopped (it timed out just as its
   * handler finished) does not stop the next one.
   */
  private static final java.util.concurrent.atomic.AtomicInteger runs =
      new java.util.concurrent.atomic.AtomicInteger();

  /** Runs started in a row for presses that arrived as a run finished. */
  private static int restarts;
  private static final int MAX_RESTARTS = 3;
  private static final Handler main = new Handler(Looper.getMainLooper());
  private static final Runnable timeout = LiveUpdatesBackgroundRunner::timedOut;

  private LiveUpdatesBackgroundRunner() {}

  @Nullable private static Context appContext;
  private static long dispatcher;

  /**
   * Starts the engine (once) on the main thread; {@code result}, the receiver of the press {@code
   * press}, is finished when a run that took it ends (or when its time runs out).
   */
  static void run(
      Context context,
      long dispatcherHandle,
      @Nullable BroadcastReceiver.PendingResult result,
      @Nullable String press) {
    final Context app = context.getApplicationContext();
    // The receiver's time runs from now.
    final long deadline = SystemClock.uptimeMillis() + TIMEOUT_MS;
    main.post(
        () -> {
          if (result != null) pending.add(result, press == null ? "" : press, deadline);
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
    runs.incrementAndGet();
    // Start the deadline first: initialization can take a while.
    main.removeCallbacks(timeout);
    main.postDelayed(timeout, runMillis());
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
      LiveUpdatesBridge.logError(app, TAG, "Could not start the background action handler", e);
      stop(false, false);
    }
  }

  /**
   * How long the next run may take: {@link #TIMEOUT_MS}, and no longer than the receivers waiting
   * for it have left. Ones with too little time left are finished now.
   */
  private static long runMillis() {
    long now = SystemClock.uptimeMillis();
    pending.finishDueBy(now + MIN_RUN_MS);
    return Math.min(TIMEOUT_MS, pending.earliestDeadline() - now);
  }

  /**
   * Whether a run that stopped starts again, after {@code restarts} in a row: when the handler
   * {@code finished}, for presses still {@code queued}; after a timeout, only for presses no run
   * took ({@code untaken}); not when the engine could not start. A press the run took and did not
   * finish waits for a later run: one started now would no longer have the receiver of the press
   * keeping the app running, and a run the system stops still counts as one of the press's runs.
   */
  static boolean runsAgain(
      int restarts, boolean finished, boolean timedOut, boolean queued, boolean untaken) {
    if (restarts >= MAX_RESTARTS) return false;
    if (finished) return queued;
    return timedOut && untaken;
  }

  /** Called from Dart when the handler finished. */
  static void finish() {
    int run = runs.get();
    main.post(
        () -> {
          // Not when that run already stopped (and maybe another started).
          if (engine != null && run == runs.get()) stop(true, false);
        });
  }

  private static void timedOut() {
    stop(false, true);
  }

  /**
   * Shuts the engine down and finishes the receivers whose presses were taken. Presses the handler
   * did not finish are queued again. When the handler {@code finished}, presses still queued get a
   * new run; after a timeout only presses the handler never took do (one it did not finish in
   * time would likely time out again at once, so it waits for the next run), and none when the
   * engine could not start. The receivers of presses never taken wait for the new run.
   */
  private static void stop(boolean finished, boolean timedOut) {
    main.removeCallbacks(timeout);
    FlutterEngine e = engine;
    engine = null;
    if (e != null) e.destroy();
    LiveUpdatesBridge.requeueActionsInFlight();
    boolean restart =
        runsAgain(
            restarts,
            finished,
            timedOut,
            LiveUpdatesBridge.hasQueuedBackgroundActions(),
            LiveUpdatesBridge.hasUntakenBackgroundActions());
    if (restart) {
      // The other presses were taken: handled, or queued again for a later run.
      pending.finishExcept(LiveUpdatesBridge.untakenBackgroundActionIds());
      restarts++;
      startEngine();
      if (engine != null) return;
    }
    restarts = 0;
    pending.finishAll();
  }
}
