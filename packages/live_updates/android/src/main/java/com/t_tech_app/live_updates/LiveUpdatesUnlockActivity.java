package com.t_tech_app.live_updates;

import android.app.Activity;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import androidx.annotation.Keep;
import androidx.annotation.Nullable;

/**
 * Handles presses of buttons with {@code requiresUnlock} below Android 12, where a notification
 * action cannot ask for an unlock itself: the system asks for it before it starts an activity.
 *
 * <p>It shows nothing (and must finish in {@code onCreate} for its theme): it hands the press to
 * {@link LiveUpdatesActionReceiver}, which keeps the process running for the background handler.
 */
@Keep
public final class LiveUpdatesUnlockActivity extends Activity {
  static PendingIntent intent(Context c, String updateId, String actionId) {
    Intent intent =
        new Intent(c, LiveUpdatesUnlockActivity.class)
            // A task for every press: one for a task that is still there would only bring that to
            // the front, and the press would be lost. No user action: the user does not leave the
            // app if it is shown (it could go to picture-in-picture otherwise).
            .addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK
                    | Intent.FLAG_ACTIVITY_MULTIPLE_TASK
                    | Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS
                    | Intent.FLAG_ACTIVITY_NO_ANIMATION
                    | Intent.FLAG_ACTIVITY_NO_USER_ACTION)
            .putExtra(LiveUpdatesBridge.EXTRA_UPDATE_ID, updateId)
            .putExtra(LiveUpdatesBridge.EXTRA_ACTION_ID, actionId)
            .putExtra(LiveUpdatesBridge.EXTRA_TOKEN, LiveUpdatesBridge.intentToken(c))
            .setData(LiveUpdatesBridge.intentUri("action", updateId, actionId));
    return PendingIntent.getActivity(
        c, 0, intent, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
  }

  @Override
  protected void onCreate(@Nullable Bundle state) {
    super.onCreate(state);
    LiveUpdatesBridge.unlockActivityCreated();
    // With a saved state, the press was handed over before.
    if (state == null) LiveUpdatesActionReceiver.forward(this, getIntent());
    finish();
  }

  @Override
  protected void onDestroy() {
    super.onDestroy();
    LiveUpdatesBridge.unlockActivityDestroyed();
  }
}
