package com.t_tech_app.live_updates;

import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import androidx.annotation.Keep;

/** Delivers notification button presses that do not open the app. */
@Keep
public final class LiveUpdatesActionReceiver extends BroadcastReceiver {
  /**
   * Set by {@link #forward}: whether the app itself (not only {@link LiveUpdatesUnlockActivity})
   * was shown when the button was pressed.
   */
  private static final String EXTRA_APP_SHOWN = "com.ttechapp.live_updates.APP_SHOWN";

  static PendingIntent intent(Context c, String updateId, String actionId) {
    return PendingIntent.getBroadcast(
        c,
        0,
        press(c, updateId, actionId),
        PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
  }

  private static Intent press(Context c, String updateId, String actionId) {
    return new Intent(c, LiveUpdatesActionReceiver.class)
        .setAction("com.ttechapp.live_updates.ACTION")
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
        press(c, updateId, actionId)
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
}
