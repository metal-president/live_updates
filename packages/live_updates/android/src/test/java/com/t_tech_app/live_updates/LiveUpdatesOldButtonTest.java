package com.t_tech_app.live_updates;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;
import static org.robolectric.Shadows.shadowOf;

import android.app.AlarmManager;
import android.app.Application;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.os.Build;
import android.service.notification.StatusBarNotification;
import java.io.File;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.Implementation;
import org.robolectric.annotation.Implements;
import org.robolectric.shadows.ShadowAlarmManager;
import org.robolectric.shadows.ShadowNotificationManager;

/**
 * The screen can still show a button without the unlock after content arrived that needs the unlock
 * for it. That button does nothing then, on every way that content can arrive. One test for each.
 */
@RunWith(RobolectricTestRunner.class)
@Config(
    sdk = {24, 30, 31, 36},
    shadows = LiveUpdatesOldButtonTest.Screen.class)
public class LiveUpdatesOldButtonTest {
  private static final String KEY = "order";
  private static final String PLAIN = "{\"title\":\"A\",\"actions\":[{\"id\":\"a\",\"title\":\"A\"}]}";
  private static final String LOCKED = locked("");

  /** Content that needs the unlock for the button, with {@code more} keys. */
  private static String locked(String more) {
    return "{\"title\":\"B\",\"actions\":[{\"id\":\"a\",\"title\":\"A\",\"requiresUnlock\":true}]"
        + more
        + "}";
  }

  /** The notifications in the order they come to the system. */
  @Implements(NotificationManager.class)
  public static class Screen extends ShadowNotificationManager {
    static final List<Notification> posted = new ArrayList<>();
    static Runnable beforePost;

    @Implementation
    @Override
    protected void notify(String tag, int id, Notification notification) {
      if (beforePost != null) beforePost.run();
      posted.add(notification);
      super.notify(tag, id, notification);
    }
  }

  private final Application app = RuntimeEnvironment.getApplication();
  private NotificationManager manager;

  @Before
  public void setUp() {
    app.getApplicationInfo().icon = android.R.drawable.ic_dialog_info;
    android.content.pm.ResolveInfo info = new android.content.pm.ResolveInfo();
    info.activityInfo = new ActivityInfo();
    info.activityInfo.packageName = app.getPackageName();
    info.activityInfo.name = "MainActivity";
    shadowOf(app.getPackageManager())
        .addResolveInfoForIntent(
            new Intent(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .setPackage(app.getPackageName()),
            info);
    manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
    ShadowAlarmManager.setCanScheduleExactAlarms(true);
    Screen.beforePost = null;
    Screen.posted.clear();
    LiveUpdatesBridge.engineAttached(app, 1, false);
    LiveUpdatesBridge.forgetKeptForTests();
    LiveUpdatesBridge.forgetPostsInProcess(KEY);
  }

  @After
  public void tearDown() throws Exception {
    Screen.beforePost = null;
    LiveUpdatesBridge.context = app;
    LiveUpdatesBridge.cancelAllScheduled();
    LiveUpdatesBridge.endAll(true);
    LiveUpdatesBridge.engineDetached(1);
    ShadowAlarmManager.reset();
  }

  /** Shows the button without the unlock and returns it as the screen has it. */
  private PendingIntent drawn() throws Exception {
    LiveUpdatesBridge.startOrUpdate(KEY, PLAIN);
    PendingIntent button = shown().actions[0].actionIntent;
    assertTrue(shadowOf(button).isBroadcastIntent());
    assertWorks(button);
    return button;
  }

  private Notification shown() {
    for (StatusBarNotification n : manager.getActiveNotifications()) {
      if ((LiveUpdatesBridge.TAG_PREFIX + KEY).equals(n.getTag())) return n.getNotification();
    }
    return null;
  }

  private static void assertWorks(PendingIntent button) throws Exception {
    button.send();
  }

  private static void assertStopped(PendingIntent button) {
    assertStopped("", button);
  }

  private static void assertStopped(String when, PendingIntent button) {
    assertThrows(when, PendingIntent.CanceledException.class, button::send);
  }

  private static void push(String event, String content, Long sent) throws Exception {
    JSONObject data =
        new JSONObject()
            .put("live_updates_event", event)
            .put("live_updates_id", KEY)
            .put("live_updates_content", content);
    if (sent != null) data.put("live_updates_timestamp", sent);
    LiveUpdatesBridge.handleRemotePayload(data.toString());
  }

  /** The memory of the process is gone, and the screen stays. */
  private void restart() {
    LiveUpdatesBridge.forgetPostsInProcess(KEY);
    LiveUpdatesBridge.forgetKeptForTests();
    LiveUpdatesBridge.engineDetached(1);
    LiveUpdatesBridge.context = null;
  }

  private void scheduleIsDue(String key) throws Exception {
    JSONObject all = new JSONObject(LiveUpdatesStore.content(app, "schedules"));
    all.getJSONObject(key).put("at", System.currentTimeMillis() - 1);
    LiveUpdatesStore.putContent(app, "schedules", all.toString());
  }

  // What the app shows and changes.

  @Test
  public void theAppUpdatesIt() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.update(KEY, LOCKED);
    assertStopped(old);
  }

  @Test
  public void theAppShowsItAgain() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.startOrUpdate(KEY, LOCKED);
    assertStopped(old);
  }

  // Pushes.

  @Test
  public void aPushUpdatesIt() throws Exception {
    PendingIntent old = drawn();
    push("update", LOCKED, null);
    assertStopped(old);
  }

  @Test
  public void aPushStartsItAgain() throws Exception {
    PendingIntent old = drawn();
    push("start", LOCKED, null);
    assertStopped(old);
  }

  @Test
  public void aPushedUpdateCameBeforeItsStart() throws Exception {
    long now = System.currentTimeMillis() / 1000;
    push("update", LOCKED, now);
    assertNull(shown());
    push("start", PLAIN, now - 5);
    // The update that waited is shown right after the start, whose button asks already.
    assertEquals(2, Screen.posted.size());
    for (Notification n : Screen.posted) assertAsks(n);
  }

  @Test
  public void theProcessEndsBeforeAnUpdateThatCameBeforeItsStart() throws Exception {
    long now = System.currentTimeMillis() / 1000;
    push("update", LOCKED, now);
    Screen.beforePost =
        () -> {
          if (Screen.posted.size() == 1) throw new ThreadDeath();
        };
    assertThrows(ThreadDeath.class, () -> push("start", PLAIN, now - 5));
    assertEquals("A", shown().extras.getString(Notification.EXTRA_TITLE));
    assertAsks(shown());
  }

  @Test
  public void theChannelOfAnUpdateThatCameBeforeItsStartIsOff() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.end(KEY, null, 0);
    LiveUpdatesBridge.endAll(true);
    Screen.posted.clear();
    long now = System.currentTimeMillis() / 1000;
    allow(true);
    push("update", locked(",\"channelId\":\"other\""), now);
    if (Build.VERSION.SDK_INT >= 26) allow(false);
    push("start", PLAIN, now - 5);
    assertEquals("A", Screen.posted.get(0).extras.getString(Notification.EXTRA_TITLE));
    if (Build.VERSION.SDK_INT >= 26) assertEquals(1, Screen.posted.size());
    assertAsks(shown());
    assertStopped(old);
  }

  /** The first button comes with the unlock: the system asks, or it starts the activity. */
  private static void assertAsks(Notification notification) {
    Notification.Action button = notification.actions[0];
    if (Build.VERSION.SDK_INT >= 31) assertTrue(button.isAuthenticationRequired());
    else assertTrue(shadowOf(button.actionIntent).isActivityIntent());
  }

  // Schedules.

  @Test
  public void aScheduleShowsIt() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.schedule(KEY, LOCKED, System.currentTimeMillis() + 60_000, true, 0);
    assertWorks(old);
    AlarmManager alarms = (AlarmManager) app.getSystemService(Context.ALARM_SERVICE);
    PendingIntent alarm = shadowOf(alarms).peekNextScheduledAlarm().operation;
    scheduleIsDue(KEY);
    new LiveUpdatesScheduleReceiver().onReceive(app, shadowOf(alarm).getSavedIntent());
    assertStopped(old);
  }

  @Test
  public void aScheduleForATimeThatPassedShowsIt() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.schedule(KEY, LOCKED, System.currentTimeMillis() - 1, true, 0);
    assertStopped(old);
  }

  @Test
  public void aScheduleMovedToATimeThatPassedShowsIt() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.schedule(KEY, LOCKED, System.currentTimeMillis() + 60_000, true, 0);
    LiveUpdatesBridge.reschedule(KEY, null, System.currentTimeMillis() - 1);
    assertStopped(old);
  }

  // After a restart of the process.

  @Test
  public void anOverdueScheduleShowsItAfterARestart() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.schedule(KEY, LOCKED, System.currentTimeMillis() + 60_000, true, 0);
    scheduleIsDue(KEY);
    restart();
    new LiveUpdatesScheduleReceiver().onReceive(app, new Intent(Intent.ACTION_BOOT_COMPLETED));
    assertStopped(old);
  }

  @Test
  public void itChangesAfterARestart() throws Exception {
    PendingIntent old = drawn();
    restart();
    LiveUpdatesBridge.engineAttached(app, 1, false);
    LiveUpdatesBridge.update(KEY, LOCKED);
    assertStopped(old);
  }

  @Test
  public void aRestartAfterTheChangeKeepsItStopped() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.update(KEY, LOCKED);
    restart();
    assertStopped(old);
  }

  // The end.

  @Test
  public void theAppEndsIt() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.end(KEY, LOCKED, -1);
    assertNull(shown().actions);
    assertStopped(old);
  }

  @Test
  public void theAppEndsAndRemovesIt() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.end(KEY, LOCKED, 0);
    assertNull(shown());
    assertStopped(old);
  }

  @Test
  public void aPushEndsIt() throws Exception {
    PendingIntent old = drawn();
    push("end", LOCKED, null);
    assertStopped(old);
  }

  @Test
  public void itNoLongerRuns() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.end(KEY, null, 0);
    // The system can take a moment to remove it from the screen.
    assertThrows(
        LiveUpdatesBridge.NotRunningException.class, () -> LiveUpdatesBridge.update(KEY, LOCKED));
    assertStopped(old);
  }

  // Content whose time is over when it arrives.

  @Test
  public void itsEndHasPassed() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.update(KEY, locked(",\"endAt\":1000"));
    assertStopped(old);
  }

  @Test
  public void itsEndHasPassedWithEndedContent() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.update(KEY, locked(",\"endAt\":1000,\"endedContent\":{\"title\":\"E\"}"));
    assertNull(shown().actions);
    assertStopped(old);
  }

  @Test
  public void itsEndHasPassedAndRemovesIt() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.update(KEY, locked(",\"endAt\":1000,\"removeAtEnd\":true"));
    assertNull(shown());
    assertStopped(old);
  }

  @Test
  public void itsLongestTimeHasPassed() throws Exception {
    PendingIntent old = drawn();
    Thread.sleep(3);
    LiveUpdatesBridge.update(KEY, locked(",\"maxDurationMillis\":1"));
    assertNull(shown());
    assertStopped(old);
  }

  // Content that cannot be shown.

  /** Every way for content to arrive, with nothing shown for it. */
  private void assertStoppedOnEveryWay(String content) throws Exception {
    for (String way :
        new String[] {"update", "show", "schedule", "push update", "push start", "push end"}) {
      manager.cancelAll();
      allow(true);
      PendingIntent old = drawn();
      allow(false);
      int before = Screen.posted.size();
      switch (way) {
        case "update":
          assertThrows(
              LiveUpdatesBridge.NotShowableException.class,
              () -> LiveUpdatesBridge.update(KEY, content));
          break;
        case "show":
          assertThrows(
              LiveUpdatesBridge.NotShowableException.class,
              () -> LiveUpdatesBridge.startOrUpdate(KEY, content));
          break;
        case "schedule":
          assertThrows(
              LiveUpdatesBridge.NotShowableException.class,
              () ->
                  LiveUpdatesBridge.schedule(
                      KEY, content, System.currentTimeMillis() - 1, true, 0));
          break;
        default:
          push(way.substring("push ".length()), content, null);
      }
      if (way.equals("push start")) assertEquals(way, before, Screen.posted.size());
      assertStopped(way, old);
      LiveUpdatesBridge.end(KEY, null, 0);
    }
  }

  private void allow(boolean value) {
    if (Build.VERSION.SDK_INT >= 26) {
      NotificationChannel other = manager.getNotificationChannel("other");
      if (other == null) {
        other = new NotificationChannel("other", "Other", NotificationManager.IMPORTANCE_LOW);
        manager.createNotificationChannel(other);
      }
      manager
          .getNotificationChannel("other")
          .setImportance(
              value ? NotificationManager.IMPORTANCE_LOW : NotificationManager.IMPORTANCE_NONE);
    } else {
      shadowOf(manager).setNotificationsEnabled(value);
    }
  }

  /** The old one stays on the screen when only the channel of the new content is off. */
  @Test
  public void itsChannelIsOff() throws Exception {
    assertStoppedOnEveryWay(locked(",\"channelId\":\"other\""));
  }

  @Test
  public void theSystemRefusesIt() throws Exception {
    PendingIntent old = drawn();
    Screen.beforePost =
        () -> {
          throw new IllegalArgumentException("refused");
        };
    assertThrows(
        IllegalArgumentException.class, () -> LiveUpdatesBridge.update(KEY, LOCKED));
    assertStopped(old);
  }

  // The order: nothing of the new content is shown while the old button still works.

  @Test
  public void theOldButtonStopsBeforeTheNewContentIsShown() throws Exception {
    PendingIntent old = drawn();
    boolean[] checked = {false};
    Screen.beforePost =
        () -> {
          assertStopped(old);
          checked[0] = true;
        };
    LiveUpdatesBridge.update(KEY, LOCKED);
    assertTrue(checked[0]);
  }

  /** Right after the old button stopped, before the new content is shown. */
  @Test
  public void theProcessEndsInBetween() throws Exception {
    PendingIntent old = drawn();
    Screen.beforePost =
        () -> {
          throw new ThreadDeath();
        };
    assertThrows(ThreadDeath.class, () -> LiveUpdatesBridge.update(KEY, LOCKED));
    Screen.beforePost = null;
    restart();
    // The screen still shows the old one, which does nothing.
    assertEquals("A", shown().extras.getString(Notification.EXTRA_TITLE));
    assertStopped(old);
  }

  /** The app can store nothing. The system holds what stopped. */
  @Test
  public void nothingCanBeStored() throws Exception {
    PendingIntent old = drawn();
    File[] folders = {
      new File(app.getNoBackupFilesDir(), "live_updates_data"),
      new File(app.getDataDir(), "shared_prefs"),
    };
    for (File folder : folders) {
      delete(folder);
      // A file in place of the folder: writing into it fails.
      assertTrue(folder.createNewFile());
    }
    try {
      assertFalse(LiveUpdatesStore.prefs(app).edit().putString("probe", "x").commit());
      LiveUpdatesBridge.update(KEY, LOCKED);
      assertTrue(folders[0].isFile());
    } finally {
      for (File folder : folders) assertTrue(folder.delete());
    }
    restart();
    assertStopped(old);
  }

  private static void delete(File file) {
    File[] files = file.listFiles();
    if (files != null) for (File f : files) delete(f);
    file.delete();
  }

  // What does not stop it.

  @Test
  public void anOlderPushChangesNothing() throws Exception {
    long now = System.currentTimeMillis() / 1000;
    push("start", PLAIN, now);
    PendingIntent button = shown().actions[0].actionIntent;
    push("update", LOCKED, now - 5);
    assertWorks(button);
  }

  @Test
  public void aButtonWithoutTheUnlockWorksAgainInNewContent() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.update(KEY, LOCKED);
    LiveUpdatesBridge.update(KEY, PLAIN);
    PendingIntent now = shown().actions[0].actionIntent;
    assertWorks(now);
    assertStopped(old);
  }
}
