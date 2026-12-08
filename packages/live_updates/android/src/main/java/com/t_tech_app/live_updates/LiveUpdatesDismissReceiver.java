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
  private static final String EXTRA_END_ALL_COUNT = "com.ttechapp.live_updates.END_ALL_COUNT";
  /** Timeouts may fire a little early or late. */
  private static final long DEADLINE_SLACK_MS = 2_000;

  /** {@code deadline}: when the notification times out (epoch ms), or 0. */
  static PendingIntent intent(Context c, String id, long deadline) {
    Intent intent =
        new Intent(c, LiveUpdatesDismissReceiver.class)
            .setAction("com.ttechapp.live_updates.DISMISSED")
            .putExtra(EXTRA_ID, id)
            .putExtra(EXTRA_DEADLINE, deadline)
            .putExtra(EXTRA_END_ALL_COUNT, LiveUpdatesBridge.endAllCount(c));
    intent.setData(LiveUpdatesBridge.intentUri("dismiss", id, ""));
    return PendingIntent.getBroadcast(
        c, 0, intent, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
  }

  @Override
  public void onReceive(Context context, Intent intent) {
    String id = intent.getStringExtra(EXTRA_ID);
    if (id == null) return;
    Context app = context.getApplicationContext();
    // Without the count (posted by an earlier version) it was posted before any counted endAll.
    long endAllCount = intent.getLongExtra(EXTRA_END_ALL_COUNT, 0);
    // Removed before an endAll that ran since: endAll ended it and forgot it.
    if (LiveUpdatesBridge.removedBeforeEndAll(app, endAllCount)) return;
    long deadline = intent.getLongExtra(EXTRA_DEADLINE, 0);
    if (deadline > 0 && System.currentTimeMillis() >= deadline - DEADLINE_SLACK_MS) {
      // Removed by AndroidLiveUpdateOptions.timeoutAfter, not by the user:
      // the key can be started again.
      LiveUpdatesBridge.timedOut(app, id);
      return;
    }
    if (LiveUpdatesBridge.markDismissed(app, id, endAllCount)) {
      LiveUpdatesBridge.emit("dismissed", id);
    }
  }
}
