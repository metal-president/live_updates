package com.t_tech_app.live_updates;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;
import static org.robolectric.Shadows.shadowOf;

import android.app.AlarmManager;
import android.app.Application;
import android.app.KeyguardManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.os.Build;
import android.os.Looper;
import android.service.notification.StatusBarNotification;
import java.io.File;
import java.time.Duration;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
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
import org.robolectric.shadows.ShadowSystemClock;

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
  private static final String GONE = "{\"title\":\"C\"}";
  private static final String OTHER =
      "{\"title\":\"C\",\"actions\":[{\"id\":\"b\",\"title\":\"B\"}]}";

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

  /** Nothing is shown for a key that the user dismissed, but a screen can still show the button. */
  @Test
  public void theUserDismissedIt() throws Exception {
    for (String call : new String[] {"startOrUpdate", "update", "end"}) {
      LiveUpdatesBridge.endAll(true);
      PendingIntent old = drawn();
      new LiveUpdatesDismissReceiver()
          .onReceive(app, shadowOf(shown().deleteIntent).getSavedIntent());
      switch (call) {
        case "startOrUpdate":
          assertNull(LiveUpdatesBridge.startOrUpdate(KEY, LOCKED));
          break;
        case "update":
          assertThrows(IllegalStateException.class, () -> LiveUpdatesBridge.update(KEY, LOCKED));
          break;
        default:
          LiveUpdatesBridge.end(KEY, LOCKED, 0);
      }
      assertStopped(call, old);
    }
  }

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

  /**
   * A push that could not be shown still counts for the order: one sent before it, which comes
   * later, does not bring the button without the unlock back.
   */
  @Test
  public void anOlderPushAfterOneThatCouldNotBeShown() throws Exception {
    push("start", PLAIN, 100L);
    PendingIntent old = shown().actions[0].actionIntent;
    refused(() -> push("update", LOCKED, 200L));
    assertStopped(old);
    push("update", PLAIN, 150L);
    push("start", PLAIN, 150L);
    assertStopped(old);
    assertStopped(shown().actions[0].actionIntent);
    // The same push again is shown.
    push("update", LOCKED, 200L);
    assertAsks(shown());
  }

  @Test
  public void anOlderPushAfterAnEndThatCouldNotBeShown() throws Exception {
    push("start", PLAIN, 100L);
    PendingIntent old = shown().actions[0].actionIntent;
    refused(() -> push("end", LOCKED, 200L));
    assertStopped(old);
    push("update", PLAIN, 150L);
    push("start", PLAIN, 150L);
    assertStopped(shown().actions[0].actionIntent);
    // The same push again ends it.
    push("end", LOCKED, 200L);
    assertEquals("ended", LiveUpdatesBridge.stateOf(KEY));
    assertFinal(shown());
  }

  @Test
  public void theProcessEndsBeforeAPushedEndIsShown() throws Exception {
    push("start", PLAIN, 100L);
    PendingIntent old = shown().actions[0].actionIntent;
    Screen.beforePost =
        () -> {
          throw new ThreadDeath();
        };
    assertThrows(ThreadDeath.class, () -> push("end", LOCKED, 200L));
    Screen.beforePost = null;
    assertStopped(old);
    restart();
    // Longer than an end in this process counts, which a real restart forgets.
    ShadowSystemClock.advanceBy(Duration.ofMinutes(1));
    LiveUpdatesBridge.engineAttached(app, 1, false);
    push("start", PLAIN, 150L);
    assertStopped(shown().actions[0].actionIntent);
    push("end", LOCKED, 200L);
    assertFinal(shown());
  }

  private static void assertFinal(Notification notification) {
    assertEquals("B", notification.extras.getString(Notification.EXTRA_TITLE));
    assertEquals(0, notification.flags & Notification.FLAG_ONGOING_EVENT);
    assertNull(notification.actions);
  }

  /** The update has ended, and its notification may still be on the screen. */
  @Test
  public void aPushUpdatesItAfterItsEnd() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.end(KEY, null, 0);
    push("update", LOCKED, null);
    assertNull(shown());
    assertStopped(old);
  }

  @Test
  public void aPushEndsItAfterItsEnd() throws Exception {
    PendingIntent old = drawn();
    LiveUpdatesBridge.end(KEY, null, 0);
    push("end", LOCKED, null);
    assertNull(shown());
    assertStopped(old);
  }

  @Test
  public void theProcessEndsBeforeAPushIsShown() throws Exception {
    push("start", PLAIN, 100L);
    PendingIntent old = shown().actions[0].actionIntent;
    boolean[] onDisk = {false};
    Screen.beforePost =
        () -> {
          // Written, not only kept in memory: the process can end right here.
          onDisk[0] = timeOnDisk(200);
          throw new ThreadDeath();
        };
    assertThrows(ThreadDeath.class, () -> push("update", LOCKED, 200L));
    Screen.beforePost = null;
    assertTrue(onDisk[0]);
    restart();
    LiveUpdatesBridge.engineAttached(app, 1, false);
    push("update", PLAIN, 150L);
    assertStopped(old);
    assertStopped(shown().actions[0].actionIntent);
    push("update", LOCKED, 200L);
    assertAsks(shown());
  }

  /** Nothing is shown then, until the same start comes again. */
  @Test
  public void anOlderStartAfterOneThatCouldNotBeShownIsDropped() throws Exception {
    refused(() -> push("start", LOCKED, 200L));
    push("start", PLAIN, 100L);
    assertNull(shown());
    push("start", LOCKED, 200L);
    assertAsks(shown());
  }

  /** The start that it waits for could not be shown: it waits for the next one. */
  @Test
  public void anUpdateThatCameBeforeItsStartWaitsWhileTheStartFails() throws Exception {
    push("update", LOCKED, 200L);
    refused(() -> push("start", PLAIN, 100L));
    shadowOf(manager).setNotificationsEnabled(false);
    push("start", PLAIN, 100L);
    assertNull(shown());
    shadowOf(manager).setNotificationsEnabled(true);
    push("start", PLAIN, 100L);
    assertAsks(shown());
    assertEquals("B", shown().extras.getString(Notification.EXTRA_TITLE));
    assertNull(LiveUpdatesStore.content(app, LiveUpdatesStore.EARLY_UPDATES));
    push("update", PLAIN, 150L);
    assertAsks(shown());
  }

  /** The start's button asks also when the update that waits opens the app with it. */
  @Test
  public void anUpdateThatCameBeforeItsStartOpensTheApp() throws Exception {
    push(
        "update",
        "{\"title\":\"B\",\"actions\":[{\"id\":\"a\",\"title\":\"A\",\"opensApp\":true}]}",
        200L);
    push("start", PLAIN, 100L);
    assertAsks(Screen.posted.get(0));
  }

  @Test
  public void anOlderEndLeavesAnUpdateThatCameBeforeItsStart() throws Exception {
    push("update", LOCKED, 200L);
    push("end", PLAIN, 50L);
    push("start", PLAIN, 100L);
    assertAsks(shown());
  }

  @Test
  public void anUpdateThatCameBeforeItsStartCannotBeShown() throws Exception {
    push("update", LOCKED, 200L);
    int[] posts = {0};
    Screen.beforePost =
        () -> {
          if (posts[0]++ == 1) throw new IllegalArgumentException("refused");
        };
    assertThrows(IllegalArgumentException.class, () -> push("start", PLAIN, 100L));
    Screen.beforePost = null;
    assertAsks(shown());
    push("update", PLAIN, 150L);
    assertAsks(shown());
    push("update", LOCKED, 200L);
    assertEquals("B", shown().extras.getString(Notification.EXTRA_TITLE));
  }

  private interface Push {
    void run() throws Exception;
  }

  /** The system refuses to show what {@code push} brings. */
  private static void refused(Push push) {
    Screen.beforePost =
        () -> {
          throw new IllegalArgumentException("refused");
        };
    assertThrows(IllegalArgumentException.class, push::run);
    Screen.beforePost = null;
  }

  /** Also when nothing else is stored right after it, which would write it too. */
  @Test
  public void theTimeOfAPushIsOnDiskOnceItReturns() throws Exception {
    push("end", LOCKED, 200L);
    assertTrue(timeOnDisk(200));
    push("end", LOCKED, 201L);
    assertTrue(timeOnDisk(201));
  }

  /** Whether the file of the preferences holds {@code seconds} as the time of a push. */
  private boolean timeOnDisk(long seconds) {
    File[] files = new File(app.getDataDir(), "shared_prefs").listFiles();
    if (files == null) return false;
    for (File file : files) {
      try {
        String text = new String(java.nio.file.Files.readAllBytes(file.toPath()));
        if (text.contains("&quot;t&quot;:" + seconds + ",")) return true;
      } catch (java.io.IOException e) {
        throw new AssertionError(e);
      }
    }
    return false;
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
    // The update still counts for the order.
    push("update", PLAIN, now - 2);
    assertAsks(shown());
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

  /** Not even the time of the push. The order still counts until the process ends. */
  @Test
  public void theTimeOfAPushCannotBeStored() throws Exception {
    PendingIntent old = drawn();
    File folder = new File(app.getDataDir(), "shared_prefs");
    delete(folder);
    assertTrue(folder.createNewFile());
    try {
      push("update", LOCKED, 200L);
      assertStopped(old);
      assertAsks(shown());
      push("update", PLAIN, 150L);
      assertAsks(shown());
    } finally {
      assertTrue(folder.delete());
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

  // Older content that is applied last brings its button back: the documentation tells when
  // (remote-updates.md). As before 0.8.2.

  @Test
  public void anOlderPushWithoutATimestampBringsItBack() throws Exception {
    push("start", LOCKED, null);
    push("update", PLAIN, null);
    assertWorks(shown().actions[0].actionIntent);
    // Also when only one of the two has none.
    push("update", LOCKED, 200L);
    push("update", PLAIN, null);
    assertWorks(shown().actions[0].actionIntent);
  }

  @Test
  public void anOlderPushOfTheSameSecondBringsItBack() throws Exception {
    push("start", LOCKED, 200L);
    push("update", PLAIN, 200L);
    assertWorks(shown().actions[0].actionIntent);
  }

  /** Newer than the push applied last, but made before the app changed it. */
  @Test
  public void anOlderPushAfterAChangeOfTheAppBringsItBack() throws Exception {
    push("start", PLAIN, 100L);
    LiveUpdatesBridge.update(KEY, LOCKED);
    push("update", PLAIN, 150L);
    assertWorks(shown().actions[0].actionIntent);
  }

  @Test
  public void aScheduleFromBeforeTheChangeBringsItBack() throws Exception {
    LiveUpdatesBridge.schedule(KEY, PLAIN, System.currentTimeMillis() + 60_000, true, 0);
    LiveUpdatesBridge.startOrUpdate(KEY, LOCKED);
    AlarmManager alarms = (AlarmManager) app.getSystemService(Context.ALARM_SERVICE);
    PendingIntent alarm = shadowOf(alarms).peekNextScheduledAlarm().operation;
    scheduleIsDue(KEY);
    new LiveUpdatesScheduleReceiver().onReceive(app, shadowOf(alarm).getSavedIntent());
    assertWorks(shown().actions[0].actionIntent);
  }

  @Test
  public void anUpdateThatCameTooLongBeforeItsStartIsForgotten() throws Exception {
    push("update", LOCKED, 200L);
    JSONObject all = new JSONObject(LiveUpdatesStore.content(app, LiveUpdatesStore.EARLY_UPDATES));
    JSONObject kept = all.getJSONObject(KEY);
    kept.put("s", kept.getLong("s") - LiveUpdatesBridge.EARLY_UPDATE_KEEP_MS - 1);
    LiveUpdatesStore.putContent(app, LiveUpdatesStore.EARLY_UPDATES, all.toString());
    push("start", PLAIN, 100L);
    assertWorks(shown().actions[0].actionIntent);
  }

  @Test
  public void anUpdateIsForgottenWhenManyOthersComeBeforeTheirStart() throws Exception {
    push("update", LOCKED, 200L);
    for (int i = 0; i < LiveUpdatesBridge.MAX_EARLY_UPDATES; i++) {
      LiveUpdatesBridge.handleRemotePayload(
          new JSONObject()
              .put("live_updates_event", "update")
              .put("live_updates_id", "other" + i)
              .put("live_updates_content", PLAIN)
              .put("live_updates_timestamp", 200)
              .toString());
    }
    push("start", PLAIN, 100L);
    assertWorks(shown().actions[0].actionIntent);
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

  /**
   * Content that asks for the unlock came in between, and what is applied last does not have the
   * button at all.
   */
  @Test
  public void aButtonThatIsGoneStaysStopped() throws Exception {
    String opens = "{\"title\":\"B\",\"actions\":[{\"id\":\"a\",\"title\":\"A\",\"opensApp\":true}]}";
    String shared =
        "{\"title\":\"B\",\"actions\":[{\"id\":\"a\",\"title\":\"A\"},"
            + "{\"id\":\"a\",\"title\":\"C\",\"requiresUnlock\":true}]}";
    long sent = 100;
    for (String second : new String[] {LOCKED, opens, shared}) {
      for (String how : new String[] {"app", "push", "restart", "end", "pushed end"}) {
        LiveUpdatesBridge.endAll(true);
        PendingIntent old = drawn();
        if (how.startsWith("push")) {
          push("update", second, sent++);
        } else {
          LiveUpdatesBridge.update(KEY, second);
        }
        if (how.equals("restart")) {
          restart();
          setUp();
        }
        switch (how) {
          case "push":
            push("update", GONE, sent++);
            break;
          case "pushed end":
            push("end", GONE, sent++);
            break;
          case "end":
            LiveUpdatesBridge.end(KEY, GONE, 60);
            break;
          default:
            LiveUpdatesBridge.update(KEY, GONE);
        }
        assertNull(how, shown().actions);
        assertStopped(how + " " + second, old);
      }
      // The same when another button takes its place.
      LiveUpdatesBridge.endAll(true);
      PendingIntent old = drawn();
      LiveUpdatesBridge.update(KEY, second);
      LiveUpdatesBridge.update(KEY, OTHER);
      assertEquals(1, shown().actions.length);
      assertStopped(second, old);
    }
  }

  /**
   * No content since it was drawn asks for the unlock for it: the press counts as the button was
   * drawn, as on a screen that shows the new content a moment later.
   */
  @Test
  public void aButtonThatIsGoneWorksWhenNothingAskedForTheUnlockSince() throws Exception {
    shadowOf((KeyguardManager) app.getSystemService(Context.KEYGUARD_SERVICE))
        .setIsDeviceLocked(true);
    PendingIntent old = drawn();
    LiveUpdatesBridge.update(KEY, GONE);
    assertNull(shown().actions);
    assertEquals(1, presses(old));

    // Nor does it matter what the content before it said.
    LiveUpdatesBridge.update(KEY, LOCKED);
    assertStopped(old);
    LiveUpdatesBridge.update(KEY, PLAIN);
    PendingIntent later = shown().actions[0].actionIntent;
    LiveUpdatesBridge.update(KEY, GONE);
    assertEquals(1, presses(later));
    // Nor that the live update ended.
    LiveUpdatesBridge.end(KEY, null, 0);
    assertNull(shown());
    assertEquals(1, presses(later));
  }

  @Test
  public void aButtonThatIsGoneStillAsksForTheUnlockItWasDrawnWith() throws Exception {
    String opens = "{\"title\":\"B\",\"actions\":[{\"id\":\"a\",\"title\":\"A\",\"opensApp\":true}]}";
    for (String content : new String[] {LOCKED, opens}) {
      LiveUpdatesBridge.startOrUpdate(KEY, content);
      Notification.Action old = shown().actions[0];
      LiveUpdatesBridge.update(KEY, content);
      LiveUpdatesBridge.update(KEY, GONE);
      assertWorks(old.actionIntent);
      // The system starts an activity only after the unlock.
      assertTrue(
          shadowOf(old.actionIntent).isActivityIntent()
              || (android.os.Build.VERSION.SDK_INT >= 31 && old.isAuthenticationRequired()));
    }
  }

  /** The change to the ended content at endAt is no new content: it stops no button. */
  @Test
  public void theEndedContentAtEndAtStopsNoButton() throws Exception {
    shadowOf((KeyguardManager) app.getSystemService(Context.KEYGUARD_SERVICE))
        .setIsDeviceLocked(true);
    String ends =
        ",\"endAt\":"
            + (System.currentTimeMillis() + 60_000) / 1000
            + ",\"endedContent\":{\"title\":\"E\"}}";
    for (String content : new String[] {PLAIN, LOCKED}) {
      LiveUpdatesBridge.startOrUpdate(KEY, content.substring(0, content.length() - 1) + ends);
      Notification.Action old = shown().actions[0];
      JSONObject all = new JSONObject(LiveUpdatesStore.content(app, "ends"));
      all.getJSONObject(KEY).put("at", System.currentTimeMillis() - 1);
      LiveUpdatesStore.putContent(app, "ends", all.toString());
      AlarmManager alarms = (AlarmManager) app.getSystemService(Context.ALARM_SERVICE);
      PendingIntent alarm = shadowOf(alarms).peekNextScheduledAlarm().operation;
      new LiveUpdatesScheduleReceiver().onReceive(app, shadowOf(alarm).getSavedIntent());
      assertEquals("E", shown().extras.getString(Notification.EXTRA_TITLE));
      assertNull(shown().actions);
      if (content.equals(PLAIN)) {
        assertEquals(1, presses(old.actionIntent));
      } else {
        // It asks as it was drawn: the system starts an activity only after the unlock.
        assertWorks(old.actionIntent);
        assertTrue(
            shadowOf(old.actionIntent).isActivityIntent()
                || (android.os.Build.VERSION.SDK_INT >= 31 && old.isAuthenticationRequired()));
      }
      // Content that asks for the unlock stops it after the end too.
      LiveUpdatesBridge.update(KEY, LOCKED);
      if (content.equals(PLAIN)) assertStopped(old.actionIntent);
      LiveUpdatesBridge.endAll(true);
    }
  }

  /** What is shown is the newer message without the button, so the one that asks is not applied. */
  @Test
  public void aMessageThatIsNeverAppliedStopsNoButton() throws Exception {
    push("start", PLAIN, 100L);
    PendingIntent old = shown().actions[0].actionIntent;
    push("update", GONE, 200L);
    push("update", LOCKED, 150L);
    assertNull(shown().actions);
    assertEquals(1, presses(old));
    LiveUpdatesBridge.endAll(true);

    // Both updates wait for their start. Only the newer one is kept.
    push("update", LOCKED, 1150L);
    push("update", GONE, 1200L);
    Screen.posted.clear();
    push("start", PLAIN, 1100L);
    assertEquals("a", actionsOf(Screen.posted.get(0)));
    assertNull(shown().actions);
    assertEquals(1, presses(Screen.posted.get(0).actions[0].actionIntent));
  }

  private static String actionsOf(Notification n) {
    return n.actions == null ? "" : String.valueOf(n.actions[0].title).toLowerCase(Locale.ROOT);
  }

  /** How many presses arrive from a press of {@code button}. */
  private int presses(PendingIntent button) throws Exception {
    button.send();
    // Only here, whether or not Robolectric delivers it to the receiver in the manifest too.
    shadowOf(Looper.getMainLooper()).idle();
    LiveUpdatesBridge.takeQueuedActions();
    new LiveUpdatesActionReceiver().onReceive(app, shadowOf(button).getSavedIntent());
    return LiveUpdatesBridge.takeQueuedActions().length;
  }
}
