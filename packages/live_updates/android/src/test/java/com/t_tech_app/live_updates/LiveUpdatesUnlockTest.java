package com.t_tech_app.live_updates;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;
import static org.robolectric.Shadows.shadowOf;

import android.app.Activity;
import android.app.ActivityManager;
import android.app.Application;
import android.app.KeyguardManager;
import android.app.Notification;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.service.notification.StatusBarNotification;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.android.controller.ActivityController;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowApplication;
import org.robolectric.shadows.ShadowLog;

/** Buttons with requiresUnlock below Android 12, which an activity of the plugin handles. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = {24, 28, 30})
public class LiveUpdatesUnlockTest {
  private static final String[] NO_IDS = new String[0];
  private static final String CONTENT =
      "{\"title\":\"A\",\"actions\":["
          + "{\"id\":\"cancel\",\"title\":\"Cancel\",\"requiresUnlock\":true},"
          + "{\"id\":\"call\",\"title\":\"Call\"},"
          + "{\"id\":\"open\",\"title\":\"Open\",\"requiresUnlock\":true,\"opensApp\":true}]}";

  private final Application app = RuntimeEnvironment.getApplication();
  private final List<String> got = new ArrayList<>();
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
    // The tests deliver the broadcasts themselves (receive), to choose when. Robolectric would
    // also deliver them to the receiver in the manifest, and every press would arrive twice.
    for (ShadowApplication.Wrapper w : shadowOf(app).getRegisteredReceivers()) {
      if (w.broadcastReceiver instanceof LiveUpdatesActionReceiver) {
        app.unregisterReceiver(w.broadcastReceiver);
      }
    }
    manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
    LiveUpdatesBridge.engineAttached(app, 1, false);
    LiveUpdatesBridge.forgetKeptForTests();
    LiveUpdatesBridge.takeQueuedActions();
    foreground(false);
  }

  @After
  public void tearDown() throws Exception {
    LiveUpdatesBridge.endAll(true);
    LiveUpdatesBridge.engineDetached(1);
    LiveUpdatesBridge.forgetActivitiesForTests();
  }

  /** What the system says of the process: also in the foreground for the plugin's activity. */
  private void foreground(boolean value) {
    ActivityManager.RunningAppProcessInfo process =
        new ActivityManager.RunningAppProcessInfo(app.getPackageName(), android.os.Process.myPid(), null);
    process.importance =
        value
            ? ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
            : ActivityManager.RunningAppProcessInfo.IMPORTANCE_SERVICE;
    shadowOf((ActivityManager) app.getSystemService(Context.ACTIVITY_SERVICE))
        .setProcesses(Collections.singletonList(process));
  }

  private void listen() {
    LiveUpdatesBridge.observeActions(p -> got.add(actionOf(p)), 1, null, NO_IDS);
  }

  private static String actionOf(String press) {
    try {
      return new JSONObject(press).optString("action");
    } catch (org.json.JSONException e) {
      throw new AssertionError(press, e);
    }
  }

  private static List<String> queued() {
    List<String> out = new ArrayList<>();
    for (String p : LiveUpdatesBridge.takeQueuedActions()) out.add(actionOf(p));
    return out;
  }

  private Notification.Action[] buttons() throws Exception {
    String id = LiveUpdatesBridge.start(CONTENT);
    for (StatusBarNotification n : manager.getActiveNotifications()) {
      if ((LiveUpdatesBridge.TAG_PREFIX + id).equals(n.getTag())) {
        return n.getNotification().actions;
      }
    }
    throw new AssertionError("not shown");
  }

  private Intent unlockIntent() throws Exception {
    return new Intent(shadowOf(buttons()[0].actionIntent).getSavedIntent());
  }

  /** The broadcasts for the receiver sent since the last call. */
  private List<Intent> broadcasts() {
    List<Intent> out = new ArrayList<>();
    for (Intent i : shadowOf(app).getBroadcastIntents()) {
      ComponentName to = i.getComponent();
      if (to != null && to.getClassName().equals(LiveUpdatesActionReceiver.class.getName())) {
        out.add(i);
      }
    }
    shadowOf(app).clearBroadcastIntents();
    return out;
  }

  private void receive(Intent broadcast) {
    new LiveUpdatesActionReceiver().onReceive(app, broadcast);
  }

  @Test
  public void onlyRequiresUnlockButtonsUseTheActivity() throws Exception {
    Notification.Action[] actions = buttons();
    // The system asks for the unlock before it starts an activity.
    assertTrue(shadowOf(actions[0].actionIntent).isActivityIntent());
    assertTrue(shadowOf(actions[1].actionIntent).isBroadcastIntent());
    Intent intent = unlockIntent();
    assertEquals(
        LiveUpdatesUnlockActivity.class.getName(), intent.getComponent().getClassName());
    // Each press starts it, also while the one of an earlier press is still there.
    int flags =
        Intent.FLAG_ACTIVITY_NEW_TASK
            | Intent.FLAG_ACTIVITY_MULTIPLE_TASK
            | Intent.FLAG_ACTIVITY_NO_USER_ACTION;
    assertEquals(flags, intent.getFlags() & flags);
    // A button that opens the app asks for the unlock already.
    Intent open = shadowOf(actions[2].actionIntent).getSavedIntent();
    assertNotEquals(LiveUpdatesUnlockActivity.class.getName(), open.getComponent().getClassName());
  }

  @Test
  @Config(sdk = {31, 36})
  public void fromAndroid12TheSystemAsksForTheUnlock() throws Exception {
    Notification.Action cancel = buttons()[0];
    assertTrue(shadowOf(cancel.actionIntent).isBroadcastIntent());
    assertTrue(cancel.isAuthenticationRequired());
  }

  /** Whether each button asks for the unlock, after a push with {@code flags} for each. */
  private List<Boolean> asksForUnlock(String... flags) throws Exception {
    List<Boolean> out = new ArrayList<>();
    for (String flag : flags) {
      String content =
          "{\"title\":\"A\",\"actions\":[{\"id\":\"a\",\"title\":\"A\"" + flag + "}]}";
      LiveUpdatesBridge.handleRemotePayload(
          new JSONObject()
              .put("live_updates_event", "start")
              .put("live_updates_id", "push")
              .put("live_updates_content", content)
              .toString());
      Notification.Action button = manager.getActiveNotifications()[0].getNotification().actions[0];
      if (android.os.Build.VERSION.SDK_INT >= 31) {
        out.add(button.isAuthenticationRequired());
      } else {
        out.add(shadowOf(button.actionIntent).isActivityIntent());
      }
    }
    return out;
  }

  @Test
  @Config(sdk = {24, 28, 30, 31, 36})
  public void aRequiresUnlockThatIsNotABooleanAsksForTheUnlock() throws Exception {
    for (String value :
        new String[] {
          "true", "\"true\"", "\"TRUE\"", "1", "0", "1.5", "\"1\"", "\"0\"", "\"yes\"", "\"no\"",
          "\"\"", "{}", "[]", "[false]",
          // Only a boolean turns it off: nothing that looks like one does.
          "\"false\"", "\"False\"", "\" false\"", "\"fal\u017fe\"",
        }) {
      assertEquals(value, Arrays.asList(true), asksForUnlock(",\"requiresUnlock\":" + value));
    }
  }

  @Test
  @Config(sdk = {24, 28, 30, 31, 36})
  public void onlyAMissingOrClearNoAsksForNoUnlock() throws Exception {
    assertEquals(
        Arrays.asList(false, false, false, false),
        asksForUnlock(
            "",
            ",\"requiresUnlock\":null",
            ",\"requiresUnlock\":false",
            ",\"opensApp\":false,\"requiresUnlock\":false"));
  }

  /** The app could not tell which of them was pressed. */
  @Test
  @Config(sdk = {24, 28, 30, 31, 36})
  public void buttonsWithTheSameIdAllAskForTheUnlockWhenOneDoes() throws Exception {
    // The last button of each comes with the unlock.
    for (String flag :
        new String[] {"\"requiresUnlock\":true", "\"opensApp\":1", "\"opensApp\":true"}) {
      LiveUpdatesBridge.handleRemotePayload(
          new JSONObject()
              .put("live_updates_event", "start")
              .put("live_updates_id", "push")
              .put(
                  "live_updates_content",
                  "{\"title\":\"T\",\"actions\":[{\"id\":\"a\",\"title\":\"A\"},"
                      + "{\"id\":\"b\",\"title\":\"B\"},{\"id\":\"a\",\"title\":\"C\","
                      + flag
                      + "}]}")
              .toString());
      Notification shown = manager.getActiveNotifications()[0].getNotification();
      List<Boolean> asks = new ArrayList<>();
      for (Notification.Action button : shown.actions) {
        asks.add(
            android.os.Build.VERSION.SDK_INT >= 31
                ? button.isAuthenticationRequired()
                : shadowOf(button.actionIntent).isActivityIntent());
      }
      // The system decides about one that opens the app, as before.
      boolean last = android.os.Build.VERSION.SDK_INT < 31 || !flag.endsWith("App\":true");
      assertEquals(flag, Arrays.asList(true, false, last), asks);
    }
    // A fourth one is not shown, but counts too.
    assertEquals(
        Arrays.asList(true),
        asksForUnlock(
            "},{\"id\":\"b\",\"title\":\"B\"},{\"id\":\"c\",\"title\":\"C\"},"
                + "{\"id\":\"a\",\"title\":\"D\",\"requiresUnlock\":true"));
  }

  /** It may stand for true, and opening the app asks for the unlock. */
  @Test
  @Config(sdk = {24, 28, 30, 31, 36})
  public void anOpensAppThatIsNotABooleanRunsInTheBackgroundAfterTheUnlock() throws Exception {
    for (String value : new String[] {"1", "0", "\"1\"", "\"yes\"", "\"false\"", "{}", "[true]"}) {
      for (String unlock : new String[] {"", ",\"requiresUnlock\":false"}) {
        String flags = ",\"opensApp\":" + value + unlock;
        assertEquals(flags, Arrays.asList(true), asksForUnlock(flags));
        assertFalse(flags, opensApp(flags));
      }
    }
    for (String value : new String[] {"true", "\"true\"", "\"TRUE\""}) {
      assertTrue(value, opensApp(",\"opensApp\":" + value));
    }
    for (String value : new String[] {"null", "false"}) {
      assertFalse(value, opensApp(",\"opensApp\":" + value));
    }
  }

  /** Whether a press of a button with {@code flags} opens the app itself. */
  private boolean opensApp(String flags) throws Exception {
    asksForUnlock(flags);
    org.robolectric.shadows.ShadowPendingIntent press =
        shadowOf(manager.getActiveNotifications()[0].getNotification().actions[0].actionIntent);
    ComponentName to = press.getSavedIntent().getComponent();
    return press.isActivityIntent()
        && !(to != null && to.getClassName().equals(LiveUpdatesUnlockActivity.class.getName()));
  }

  @Test
  @Config(sdk = {24, 30, 36})
  public void aButtonOfAnEarlierVersionDoesNothingOnALockedDevice() throws Exception {
    // Its requiresUnlock may be one that the earlier version could not read and took for false.
    Intent now = new Intent(shadowOf(buttons()[1].actionIntent).getSavedIntent());
    Intent earlier =
        new Intent(app, LiveUpdatesActionReceiver.class)
            .setAction("com.ttechapp.live_updates.ACTION")
            .putExtra(LiveUpdatesBridge.EXTRA_UPDATE_ID, "order")
            .putExtra(LiveUpdatesBridge.EXTRA_ACTION_ID, "call")
            .setData(now.getData());
    // Else the system would give a button that is still shown the intent of this version.
    assertFalse(now.filterEquals(earlier));
    KeyguardManager keyguard = (KeyguardManager) app.getSystemService(Context.KEYGUARD_SERVICE);
    shadowOf(keyguard).setIsDeviceLocked(true);
    ShadowLog.clear();
    receive(earlier);
    assertEquals(Collections.emptyList(), queued());
    assertEquals(1, ShadowLog.getLogsForTag("live_updates").size());
    assertFalse(ShadowLog.getLogsForTag("live_updates").get(0).msg.contains("call"));
    // One of this version was checked when it was shown.
    receive(now);
    assertEquals(Arrays.asList("call"), queued());
    shadowOf(keyguard).setIsDeviceLocked(false);
    receive(earlier);
    assertEquals(Arrays.asList("call"), queued());
  }

  /** The screen can still show the notification from before an update. */
  @Test
  @Config(sdk = {24, 28, 30, 31, 36})
  public void aButtonOfAnEarlierDrawingDoesNothingOnceItNeedsTheUnlock() throws Exception {
    String button = "{\"id\":\"a\",\"title\":\"A\"%s}";
    String content = "{\"title\":\"A\",\"actions\":[" + button + "]}";
    String plain = String.format(content, "");
    for (String flags :
        new String[] {
          ",\"requiresUnlock\":true",
          ",\"requiresUnlock\":1",
          ",\"opensApp\":true",
          ",\"opensApp\":1",
          "}," + String.format(button, ",\"requiresUnlock\":true").replaceAll("}$", ""),
        }) {
      String id = LiveUpdatesBridge.startOrUpdate("order", plain);
      PendingIntent drawn = button();
      // As long as nothing changes for it, it works.
      LiveUpdatesBridge.update(id, plain);
      broadcasts();
      drawn.send();
      assertEquals(flags, 1, broadcasts().size());
      LiveUpdatesBridge.update(id, String.format(content, flags));
      assertThrows(flags, PendingIntent.CanceledException.class, drawn::send);
      // Not only while this process remembers the content.
      LiveUpdatesBridge.update(id, "{\"title\":\"A\"}");
      assertThrows(flags, PendingIntent.CanceledException.class, drawn::send);
      LiveUpdatesBridge.end(id, null, 0);
      LiveUpdatesBridge.forgetPostsInProcess(id);
      assertThrows(flags, PendingIntent.CanceledException.class, drawn::send);
      // A new one without the unlock works again, and only that.
      LiveUpdatesBridge.startOrUpdate("order", plain);
      assertThrows(flags, PendingIntent.CanceledException.class, drawn::send);
      broadcasts();
      button().send();
      assertEquals(flags, 1, broadcasts().size());
      LiveUpdatesBridge.end(id, null, 0);
    }
  }

  /** Content can ask for the unlock and still draw no buttons. */
  @Test
  @Config(sdk = {24, 30, 31, 36})
  public void contentThatDrawsNoButtonsStillStopsThoseOfAnEarlierDrawing() throws Exception {
    String plain = "{\"title\":\"A\",\"actions\":[{\"id\":\"a\",\"title\":\"A\"}]}";
    String locked =
        "{\"title\":\"A\",\"actions\":[{\"id\":\"a\",\"title\":\"A\",\"requiresUnlock\":true}]";
    String[][] contents = {
      {"update", locked + ",\"endAt\":1000,\"endedContent\":{\"title\":\"E\"}}"},
      {"update", locked + ",\"endAt\":1000}"},
      {"update", locked + ",\"endAt\":1000,\"removeAtEnd\":true}"},
      {"start", locked + ",\"endAt\":1000,\"endedContent\":{\"title\":\"E\"}}"},
      {"end", locked + "}"},
    };
    for (String[] content : contents) {
      for (boolean remote : new boolean[] {true, false}) {
        String name = Arrays.toString(content) + remote;
        LiveUpdatesBridge.startOrUpdate("order", plain);
        PendingIntent drawn = button();
        if (remote) {
          LiveUpdatesBridge.handleRemotePayload(
              new JSONObject()
                  .put("live_updates_event", content[0])
                  .put("live_updates_id", "order")
                  .put("live_updates_content", content[1])
                  .toString());
        } else if (content[0].equals("end")) {
          LiveUpdatesBridge.end("order", content[1], -1);
        } else {
          LiveUpdatesBridge.startOrUpdate("order", content[1]);
        }
        assertThrows(name, PendingIntent.CanceledException.class, drawn::send);
        LiveUpdatesBridge.end("order", null, 0);
      }
    }
  }

  /** Content that is not applied changes nothing. */
  @Test
  public void aButtonStaysWhenTheNewContentIsNotApplied() throws Exception {
    LiveUpdatesBridge.startOrUpdate(
        "order", "{\"title\":\"A\",\"actions\":[{\"id\":\"a\",\"title\":\"A\"}]}");
    PendingIntent drawn = button();
    assertThrows(
        JSONException.class,
        () -> LiveUpdatesBridge.update("order", "{\"actions\":[{\"id\":\"a\",\"opensApp\":true}]"));
    LiveUpdatesBridge.startOrUpdate(
        "another",
        "{\"title\":\"B\",\"actions\":[{\"id\":\"a\",\"title\":\"A\",\"requiresUnlock\":true}]}");
    broadcasts();
    drawn.send();
    assertEquals(1, broadcasts().size());
  }

  /** Half of a surrogate pair becomes a "?" in an intent, which can be the id of another. */
  @Test
  public void aButtonStaysWhenOnlyAnIdThatIsNotValidTextNeedsTheUnlock() throws Exception {
    String button = "{\"id\":\"%s\",\"title\":\"A\"%s}";
    String plain = "{\"title\":\"A\",\"actions\":[" + String.format(button, "?", "") + "]}";
    LiveUpdatesBridge.startOrUpdate("order?", plain);
    PendingIntent drawn = button();
    String unlock = ",\"requiresUnlock\":true";
    LiveUpdatesBridge.startOrUpdate(
        "order\ud83d",
        "{\"title\":\"B\",\"actions\":[" + String.format(button, "?", unlock) + "]}");
    LiveUpdatesBridge.startOrUpdate(
        "order?",
        "{\"title\":\"A\",\"actions\":["
            + String.format(button, "?", "")
            + ","
            + String.format(button, "\\ud83d", unlock)
            + "]}");
    broadcasts();
    drawn.send();
    assertEquals(1, broadcasts().size());
  }

  /** The first button of the only notification. */
  private PendingIntent button() {
    return manager.getActiveNotifications()[0].getNotification().actions[0].actionIntent;
  }

  /** The system may still say that it is locked right after the unlock. */
  @Test
  @Config(sdk = {24, 30, 31, 36})
  public void aPressAfterTheUnlockCountsWhateverTheDeviceSays() throws Exception {
    Notification.Action button = buttons()[0];
    KeyguardManager keyguard = (KeyguardManager) app.getSystemService(Context.KEYGUARD_SERVICE);
    shadowOf(keyguard).setIsDeviceLocked(true);
    Intent press = new Intent(shadowOf(button.actionIntent).getSavedIntent());
    if (android.os.Build.VERSION.SDK_INT >= 31) {
      assertTrue(button.isAuthenticationRequired());
    } else {
      broadcasts();
      LiveUpdatesActionReceiver.forward(app, press);
      press = broadcasts().get(0);
    }
    // Not the one of a button without the unlock, which can be cancelled.
    assertEquals("com.ttechapp.live_updates.UNLOCKED_PRESS", press.getAction());
    receive(press);
    assertEquals(Arrays.asList("cancel"), queued());
  }

  @Test
  public void aForwardedPressWithoutTheTokenIsIgnored() throws Exception {
    Intent press = new Intent(shadowOf(buttons()[1].actionIntent).getSavedIntent());
    press.putExtra("com.ttechapp.live_updates.APP_SHOWN", true);
    receive(press);
    receive(new Intent(press).putExtra(LiveUpdatesBridge.EXTRA_TOKEN, "guessed"));
    assertEquals(Collections.emptyList(), queued());
  }

  @Test
  public void theActivityForwardsThePressAndFinishes() throws Exception {
    foreground(true);
    ActivityController<LiveUpdatesUnlockActivity> unlock =
        Robolectric.buildActivity(LiveUpdatesUnlockActivity.class, unlockIntent()).create();
    assertTrue(unlock.get().isFinishing());
    List<Intent> sent = broadcasts();
    assertEquals(1, sent.size());
    receive(sent.get(0));
    assertEquals(Arrays.asList("cancel"), queued());
    unlock.destroy();
  }

  @Test
  public void aPressWhileTheAppIsShownGoesToItsListenerOnce() throws Exception {
    ActivityController<Activity> main = Robolectric.buildActivity(Activity.class).setup();
    foreground(true);
    listen();
    Intent intent = unlockIntent();
    main.pause(); // As the plugin's activity starts above it.
    ActivityController<LiveUpdatesUnlockActivity> unlock =
        Robolectric.buildActivity(LiveUpdatesUnlockActivity.class, intent).create();
    receive(broadcasts().get(0));
    unlock.destroy();
    main.resume();
    shadowOf(android.os.Looper.getMainLooper()).idle();
    assertEquals(Arrays.asList("cancel"), got);
    assertTrue(queued().isEmpty());
    main.pause().stop().destroy();
  }

  @Test
  public void aPressWhileTheAppIsInTheBackgroundIsQueuedForTheHandler() throws Exception {
    ActivityController<Activity> main = Robolectric.buildActivity(Activity.class).setup();
    main.pause().stop();
    listen();
    Intent intent = unlockIntent();
    // The plugin's activity itself puts the process in the foreground, and is still there when
    // the receiver runs.
    foreground(true);
    ActivityController<LiveUpdatesUnlockActivity> unlock =
        Robolectric.buildActivity(LiveUpdatesUnlockActivity.class, intent).create();
    receive(broadcasts().get(0));
    assertTrue(got.isEmpty());
    // Also as the background handler takes its presses.
    assertEquals(Arrays.asList("cancel"), queued());
    unlock.destroy();
    foreground(false);
    shadowOf(android.os.Looper.getMainLooper()).idle();
    assertTrue(got.isEmpty());
    main.destroy();
  }

  @Test
  public void theReceiverUsesWhatTheActivitySaw() throws Exception {
    listen();
    Intent intent = unlockIntent();
    foreground(true);
    ActivityController<LiveUpdatesUnlockActivity> unlock =
        Robolectric.buildActivity(LiveUpdatesUnlockActivity.class, intent).create();
    // Destroyed, but the system still counts the process as in the foreground.
    unlock.destroy();
    receive(broadcasts().get(0));
    assertTrue(got.isEmpty());
    assertEquals(Arrays.asList("cancel"), queued());
  }

  @Test
  public void anAppThatStartsAgainAfterTheUnlockGetsThePress() throws Exception {
    // Behind the lock screen the app was stopped: it starts again after the plugin's activity was
    // created, and before the receiver runs.
    listen();
    Intent intent = unlockIntent();
    ActivityController<Activity> own =
        Robolectric.buildActivity(Activity.class).create().start().resume().pause().stop();
    foreground(true);
    ActivityController<LiveUpdatesUnlockActivity> unlock =
        Robolectric.buildActivity(LiveUpdatesUnlockActivity.class, intent).create();
    own.start().resume();
    org.robolectric.shadows.ShadowLooper.idleMainLooper();
    receive(broadcasts().get(0));
    assertEquals(Arrays.asList("cancel"), got);
    unlock.destroy();
    assertTrue(queued().isEmpty());
    own.pause().stop().destroy();
  }

  @Test
  public void anAppThatStartsAfterTheReceiverTakesThePressFromTheQueue() throws Exception {
    listen();
    Intent intent = unlockIntent();
    foreground(true);
    ActivityController<LiveUpdatesUnlockActivity> unlock =
        Robolectric.buildActivity(LiveUpdatesUnlockActivity.class, intent).create();
    receive(broadcasts().get(0));
    assertTrue(got.isEmpty());
    ActivityController<Activity> own =
        Robolectric.buildActivity(Activity.class).create().start().resume();
    org.robolectric.shadows.ShadowLooper.idleMainLooper();
    assertEquals(Arrays.asList("cancel"), got);
    unlock.destroy();
    own.pause().stop().destroy();
  }

  @Test
  public void anActivityShownBeforeThePluginWasThereCounts() throws Exception {
    // Flutter added to an existing app: its screen started before the engine did. The first the
    // plugin sees of it is the pause for its own activity.
    listen();
    Intent intent = unlockIntent();
    ActivityController<Activity> own = Robolectric.buildActivity(Activity.class).create().start().resume();
    LiveUpdatesBridge.forgetActivitiesForTests();
    own.pause();
    foreground(true);
    ActivityController<LiveUpdatesUnlockActivity> unlock =
        Robolectric.buildActivity(LiveUpdatesUnlockActivity.class, intent).create();
    receive(broadcasts().get(0));
    assertEquals(Arrays.asList("cancel"), got);
    unlock.destroy();
    own.stop().destroy();
    assertFalse(LiveUpdatesBridge.appShown());
  }

  @Test
  public void aPressThatStartsTheProcessIsQueuedForTheHandler() throws Exception {
    Intent intent = unlockIntent();
    LiveUpdatesBridge.engineDetached(1);
    foreground(true);
    ActivityController<LiveUpdatesUnlockActivity> unlock =
        Robolectric.buildActivity(LiveUpdatesUnlockActivity.class, intent).create();
    receive(broadcasts().get(0));
    unlock.destroy();
    assertEquals(Arrays.asList("cancel"), queued());
  }

  @Test
  public void anActivityCreatedAgainDoesNotForwardThePressAgain() throws Exception {
    ActivityController<LiveUpdatesUnlockActivity> unlock =
        Robolectric.buildActivity(LiveUpdatesUnlockActivity.class, unlockIntent())
            .create(new android.os.Bundle());
    assertTrue(unlock.get().isFinishing());
    assertTrue(broadcasts().isEmpty());
    unlock.destroy();
  }

  @Test
  public void intentsWithoutTheTokenAreIgnored() throws Exception {
    Intent intent = unlockIntent();
    assertNotNull(intent.getStringExtra(LiveUpdatesBridge.EXTRA_TOKEN));
    for (String token : new String[] {null, "guess"}) {
      Intent forged = new Intent(intent);
      forged.removeExtra(LiveUpdatesBridge.EXTRA_TOKEN);
      if (token != null) forged.putExtra(LiveUpdatesBridge.EXTRA_TOKEN, token);
      ActivityController<LiveUpdatesUnlockActivity> unlock =
          Robolectric.buildActivity(LiveUpdatesUnlockActivity.class, forged).create();
      assertTrue(unlock.get().isFinishing());
      assertTrue(broadcasts().isEmpty());
      unlock.destroy();
    }
  }
}
