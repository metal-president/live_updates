package com.t_tech_app.live_updates;

import android.app.KeyguardManager;
import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.util.Log;
import androidx.annotation.Keep;

/** Delivers notification button presses that do not open the app. */
@Keep
public final class LiveUpdatesActionReceiver extends BroadcastReceiver {
  /**
   * Set by {@link #forward}: whether the app itself (not only {@link LiveUpdatesUnlockActivity})
   * was shown when the button was pressed.
   */
  private static final String EXTRA_APP_SHOWN = "com.ttechapp.live_updates.APP_SHOWN";

  /**
   * The action of the buttons of 0.8.2 and later, which ask for the unlock also when their {@code
   * requiresUnlock} cannot be read. A button that an earlier version showed may not. The system
   * takes them for different ones, so the update of a notification does not change that of a button
   * still shown.
   */
  private static final String ACTION = "com.ttechapp.live_updates.PRESS";

  /**
   * The same for a press that comes after the unlock: the system asks for it from Android 12 on,
   * and {@link LiveUpdatesUnlockActivity} forwards it before.
   */
  private static final String ACTION_UNLOCKED = "com.ttechapp.live_updates.UNLOCKED_PRESS";

  static PendingIntent intent(Context c, String updateId, String actionId, boolean unlocked) {
    return PendingIntent.getBroadcast(
        c,
        0,
        press(c, updateId, actionId, unlocked),
        PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
  }

  /**
   * Makes a button {@code actionId} without the unlock that the screen still shows do nothing. The
   * system holds this, so it stays after the end of the process and of the update, and when the
   * system leaves out the new notification because it comes too soon after others.
   */
  static void cancelWithoutUnlock(Context c, String updateId, String actionId) {
    PendingIntent shown =
        PendingIntent.getBroadcast(
            c,
            0,
            press(c, updateId, actionId, false),
            PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_NO_CREATE);
    if (shown != null) shown.cancel();
  }

  private static Intent press(Context c, String updateId, String actionId, boolean unlocked) {
    return new Intent(c, LiveUpdatesActionReceiver.class)
        .setAction(unlocked ? ACTION_UNLOCKED : ACTION)
        .putExtra(LiveUpdatesBridge.EXTRA_UPDATE_ID, updateId)
        .putExtra(LiveUpdatesBridge.EXTRA_ACTION_ID, actionId)
        .setData(LiveUpdatesBridge.intentUri("action", updateId, actionId));
  }

  /**
   * Hands over the press in {@code unlocked}, the intent of {@link LiveUpdatesUnlockActivity}.
   *
   * <p>Whether the app is shown is found out here, from its own activities: the receiver can run
   * while that activity is still there, and the process then counts as in the foreground also when
   * the app is not.
   */
  static void forward(Context c, Intent unlocked) {
    String updateId = unlocked.getStringExtra(LiveUpdatesBridge.EXTRA_UPDATE_ID);
    String actionId = unlocked.getStringExtra(LiveUpdatesBridge.EXTRA_ACTION_ID);
    String token = unlocked.getStringExtra(LiveUpdatesBridge.EXTRA_TOKEN);
    if (updateId == null || actionId == null || !LiveUpdatesBridge.isIntentToken(c, token)) return;
    c.sendBroadcast(
        press(c, updateId, actionId, true)
            .addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
            .putExtra(LiveUpdatesBridge.EXTRA_TOKEN, token)
            .putExtra(EXTRA_APP_SHOWN, LiveUpdatesBridge.appShown()));
  }

  @Override
  public void onReceive(Context context, Intent intent) {
    String updateId = intent.getStringExtra(LiveUpdatesBridge.EXTRA_UPDATE_ID);
    String actionId = intent.getStringExtra(LiveUpdatesBridge.EXTRA_ACTION_ID);
    if (updateId == null || actionId == null) return;
    Context app = context.getApplicationContext();
    if (!ACTION.equals(intent.getAction())
        && !ACTION_UNLOCKED.equals(intent.getAction())
        && isLocked(app)) {
      Log.w(
          "live_updates",
          "A button press was ignored: an earlier version of the app showed the button, which may"
              + " need the unlock, and the device is locked");
      return;
    }
    Boolean appShown = null;
    if (intent.hasExtra(EXTRA_APP_SHOWN)) {
      if (!LiveUpdatesBridge.isIntentToken(
          app, intent.getStringExtra(LiveUpdatesBridge.EXTRA_TOKEN))) {
        return;
      }
      // Or shown since: behind the lock screen, the app starts again after the unlock. If it starts
      // later than this, it takes the press from the queue when it resumes.
      appShown = intent.getBooleanExtra(EXTRA_APP_SHOWN, false) || LiveUpdatesBridge.appShown();
    }
    LiveUpdatesBridge.emitAction(app, updateId, actionId, goAsync(), appShown);
  }

  private static boolean isLocked(Context c) {
    KeyguardManager keyguard = (KeyguardManager) c.getSystemService(Context.KEYGUARD_SERVICE);
    return keyguard != null && keyguard.isDeviceLocked();
  }
}
