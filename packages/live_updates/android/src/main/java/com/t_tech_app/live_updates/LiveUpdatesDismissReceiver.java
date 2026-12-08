package com.t_tech_app.live_updates;

import android.app.PendingIntent;
import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import androidx.annotation.Keep;

/** Reports live updates the user swiped away. */
@Keep
public final class LiveUpdatesDismissReceiver extends BroadcastReceiver {
  private static final String EXTRA_ID = "com.ttechapp.live_updates.ID";
  private static final String EXTRA_DEADLINE = "com.ttechapp.live_updates.DEADLINE";
  private static final String EXTRA_TOKEN = "com.ttechapp.live_updates.REMOVAL_TOKEN";
  /** Timeouts may fire a little early or late. */
  static final long DEADLINE_SLACK_MS = 2_000;

  /**
   * {@code deadline}: when the notification times out (epoch ms), or 0. {@code token}: tells this
   * update {@code id} from one shown after it ended, after a remote start or at its timeout (see
   * {@link LiveUpdatesBridge#removed}).
   */
  static PendingIntent intent(Context c, String id, long deadline, String token) {
    Intent intent =
        new Intent(c, LiveUpdatesDismissReceiver.class)
            .setAction("com.ttechapp.live_updates.DISMISSED")
            .putExtra(EXTRA_ID, id)
            .putExtra(EXTRA_DEADLINE, deadline)
            .putExtra(EXTRA_TOKEN, token);
    intent.setData(LiveUpdatesBridge.intentUri("dismiss", id, ""));
    return PendingIntent.getBroadcast(
        c, 0, intent, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
  }

  @Override
  public void onReceive(Context context, Intent intent) {
    String id = intent.getStringExtra(EXTRA_ID);
    if (id == null) return;
    long deadline = intent.getLongExtra(EXTRA_DEADLINE, 0);
    // Removed by AndroidLiveUpdateOptions.timeoutAfter (not by the user: the key can be started
    // again), else swiped away.
    boolean timeout = deadline > 0 && System.currentTimeMillis() >= deadline - DEADLINE_SLACK_MS;
    LiveUpdatesBridge.removed(
        context.getApplicationContext(), id, intent.getStringExtra(EXTRA_TOKEN), timeout);
  }
}
