package com.t_tech_app.live_updates;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;
import static org.robolectric.Shadows.shadowOf;

import android.app.Application;
import android.app.Notification;
import android.app.NotificationManager;
import android.content.Context;
import android.content.Intent;
import android.os.Looper;
import android.service.notification.StatusBarNotification;
import java.time.Duration;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/** Results of calls on updates that ended or that the user dismissed, endAll and remove(key). */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 36)
public class LiveUpdatesCallsTest {
  private final Application app = RuntimeEnvironment.getApplication();
  private final List<String> events = new ArrayList<>();
  private NotificationManager manager;

  @Before
  public void setUp() {
    app.getApplicationInfo().icon = android.R.drawable.ic_dialog_info;
    android.content.pm.ResolveInfo info = new android.content.pm.ResolveInfo();
    info.activityInfo = new android.content.pm.ActivityInfo();
    info.activityInfo.packageName = app.getPackageName();
    info.activityInfo.name = "MainActivity";
    shadowOf(app.getPackageManager())
        .addResolveInfoForIntent(
            new Intent(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .setPackage(app.getPackageName()),
            info);
    manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
    LiveUpdatesBridge.engineAttached(app);
    LiveUpdatesBridge.forgetKeptForTests();
    LiveUpdatesBridge.observeEvents(events::add, 1);
  }

  @After
  public void tearDown() {
    LiveUpdatesBridge.engineDetached(1);
  }

  private static String titled(String title) {
    return "{\"title\":\"" + title + "\"}";
  }

  private Notification shown(String id) {
    for (StatusBarNotification n : manager.getActiveNotifications()) {
      if ((LiveUpdatesBridge.TAG_PREFIX + id).equals(n.getTag())) return n.getNotification();
    }
    return null;
  }

  /** The events of {@code id} only: endAll also ends updates that earlier tests left known. */
  private List<String> eventsOf(String id) {
    List<String> out = new ArrayList<>();
    for (String e : events) if (e.endsWith(":" + id)) out.add(e);
    return out;
  }

  /** The user swipes {@code id} away. */
  private void swipe(String id) {
    Intent delete = shadowOf(shown(id).deleteIntent).getSavedIntent();
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
  }

  /** The system no longer lists {@code id}, for example with notifications turned off. */
  private void unlist(String id) {
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
  }

  @Test
  public void startOrUpdateOfADismissedKeyReturnsNull() throws Exception {
    assertEquals("c-swiped", LiveUpdatesBridge.startOrUpdate("c-swiped", titled("A")));
    swipe("c-swiped");
    assertNull(LiveUpdatesBridge.startOrUpdate("c-swiped", titled("B")));
    assertNull(shown("c-swiped"));
    assertEquals(Arrays.asList("started:c-swiped", "dismissed:c-swiped"), eventsOf("c-swiped"));
  }

  @Test
  public void updatesOfUpdatesThatAreNoLongerRunningFailWithEnded() throws Exception {
    // Ended, with its ended notification still shown.
    String ended = LiveUpdatesBridge.start(titled("A"));
    LiveUpdatesBridge.end(ended, null, -1);
    Throwable t =
        assertThrows(IllegalStateException.class, () -> LiveUpdatesBridge.update(ended, titled("B")));
    assertEquals("ended", LiveUpdatesBridge.failureReason(t));
    // Swiped away by the user.
    LiveUpdatesBridge.startOrUpdate("c-gone", titled("A"));
    swipe("c-gone");
    t = assertThrows(
        IllegalStateException.class, () -> LiveUpdatesBridge.update("c-gone", titled("B")));
    assertEquals("ended", LiveUpdatesBridge.failureReason(t));
    // Removed, and no longer known.
    String removed = LiveUpdatesBridge.start(titled("A"));
    LiveUpdatesBridge.end(removed, null, 0);
    t = assertThrows(
        IllegalStateException.class, () -> LiveUpdatesBridge.update(removed, titled("B")));
    assertEquals("ended", LiveUpdatesBridge.failureReason(t));
    // Other failures keep their reason.
    assertEquals("other", LiveUpdatesBridge.failureReason(new RuntimeException("x")));
  }

  @Test
  public void endAllKeepsDismissedKeysUnlessAskedToForgetThem() throws Exception {
    LiveUpdatesBridge.startOrUpdate("c-all", titled("A"));
    swipe("c-all");
    // For example at launch, to clean up what the last run left.
    LiveUpdatesBridge.endAll(false);
    assertEquals("dismissed", LiveUpdatesBridge.stateOf("c-all"));
    assertNull(LiveUpdatesBridge.startOrUpdate("c-all", titled("B")));
    assertNull(shown("c-all"));
    // For example when the user logs out.
    LiveUpdatesBridge.endAll(true);
    assertNull(LiveUpdatesBridge.stateOf("c-all"));
    assertEquals("c-all", LiveUpdatesBridge.startOrUpdate("c-all", titled("C")));
    assertEquals("C", shown("c-all").extras.getString(Notification.EXTRA_TITLE));
    assertEquals(
        Arrays.asList("started:c-all", "dismissed:c-all", "started:c-all"), eventsOf("c-all"));
  }

  @Test
  public void endAllDoesNotListEndedNotificationsTheSystemStillShows() throws Exception {
    LiveUpdatesBridge.startOrUpdate("c-kept", titled("A"));
    LiveUpdatesBridge.end("c-kept", null, -1);
    Notification ended = shown("c-kept");
    // Ended a while ago.
    shadowOf(Looper.getMainLooper()).idleFor(Duration.ofSeconds(5));
    LiveUpdatesBridge.endAll(false);
    // The system lists the removed notification for a moment more.
    manager.notify(LiveUpdatesBridge.TAG_PREFIX + "c-kept", LiveUpdatesBridge.NOTIFICATION_ID, ended);
    assertFalse(Arrays.asList(LiveUpdatesBridge.activeIdsIncludingEnded()).contains("c-kept"));
    assertNull(LiveUpdatesBridge.stateOf("c-kept"));
  }

  @Test
  public void removeEndsAKnownUpdateThatIsNotListed() throws Exception {
    LiveUpdatesBridge.startOrUpdate("c-hidden", titled("A"));
    unlist("c-hidden");
    LiveUpdatesBridge.forgetPostsInProcess("c-hidden");
    LiveUpdatesBridge.remove("c-hidden");
    assertEquals(Arrays.asList("started:c-hidden", "ended:c-hidden"), eventsOf("c-hidden"));
    // The key starts (and is reported) again.
    LiveUpdatesBridge.startOrUpdate("c-hidden", titled("B"));
    assertEquals("started:c-hidden", events.get(events.size() - 1));
  }

  @Test
  public void removeTakesAwayTheEndedNotification() throws Exception {
    LiveUpdatesBridge.startOrUpdate("c-done", titled("A"));
    LiveUpdatesBridge.end("c-done", titled("Delivered"), -1);
    LiveUpdatesBridge.remove("c-done");
    assertNull(shown("c-done"));
    assertNull(LiveUpdatesBridge.stateOf("c-done"));
    // Reported ended once.
    assertEquals(Arrays.asList("started:c-done", "ended:c-done"), eventsOf("c-done"));
  }

  @Test
  public void removeKeepsADismissal() throws Exception {
    LiveUpdatesBridge.startOrUpdate("c-no", titled("A"));
    swipe("c-no");
    LiveUpdatesBridge.remove("c-no");
    assertEquals("dismissed", LiveUpdatesBridge.stateOf("c-no"));
    assertNull(LiveUpdatesBridge.startOrUpdate("c-no", titled("B")));
    assertEquals(Arrays.asList("started:c-no", "dismissed:c-no"), eventsOf("c-no"));
  }

  @Test
  public void removeLeavesUpdatesStartedWithoutAKey() throws Exception {
    String id = LiveUpdatesBridge.start(titled("A"));
    LiveUpdatesBridge.remove(id);
    assertEquals("active", LiveUpdatesBridge.stateOf(id));
  }

  @Test
  public void anEndedUpdateKeepsItsKeyBeforeTheSystemListsIt() throws Exception {
    LiveUpdatesBridge.startOrUpdate("c-quick", titled("A"));
    LiveUpdatesBridge.end("c-quick", null, -1);
    // Started and ended a moment ago: the system lists neither the update nor its ended
    // notification yet.
    unlist("c-quick");
    assertEquals("c-quick", LiveUpdatesBridge.keyForId("c-quick"));
    // Final content right after the end keeps the key.
    LiveUpdatesBridge.end("c-quick", titled("Delivered"), -1);
    assertEquals("Delivered", shown("c-quick").extras.getString(Notification.EXTRA_TITLE));
    assertTrue(shown("c-quick").extras.getBoolean("com.ttechapp.live_updates.KEYED"));
    // Removed: no longer a key.
    LiveUpdatesBridge.end("c-quick", null, 0);
    LiveUpdatesBridge.forgetPostsInProcess("c-quick");
    assertNull(LiveUpdatesBridge.keyForId("c-quick"));
  }
}
