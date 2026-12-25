package com.t_tech_app.live_updates;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;
import static org.robolectric.Shadows.shadowOf;

import android.app.Activity;
import android.app.ActivityManager;
import android.app.Application;
import android.app.Notification;
import android.app.NotificationManager;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.content.pm.ActivityInfo;
import android.service.notification.StatusBarNotification;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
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
