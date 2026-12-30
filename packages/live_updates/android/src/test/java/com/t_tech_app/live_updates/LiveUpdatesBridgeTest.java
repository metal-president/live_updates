package com.t_tech_app.live_updates;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertThrows;
import static org.junit.Assert.assertTrue;
import static org.robolectric.Shadows.shadowOf;

import android.app.Application;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageInfo;
import android.service.notification.StatusBarNotification;
import org.robolectric.RuntimeEnvironment;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.function.ThrowingRunnable;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = 36)
public class LiveUpdatesBridgeTest {
  /** No held presses (setActionFilter). */
  private static final String[] NO_IDS = new String[0];

  private final Application app = RuntimeEnvironment.getApplication();
  private NotificationManager manager;

  @Before
  public void setUp() {
    app.getApplicationInfo().icon = android.R.drawable.ic_dialog_info;
    // A launcher activity, so tap and open-app intents can be built.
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
  }

  @After
  public void tearDown() {
    // Static state must not leak into the next test.
    LiveUpdatesBridge.engineDetached(1);
    LiveUpdatesBridge.engineDetached(2);
  }

  private static boolean remote(String event, String id, String content) throws Exception {
    JSONObject data =
        new JSONObject().put("live_updates_event", event).put("live_updates_id", id);
    if (content != null) data.put("live_updates_content", content);
    return LiveUpdatesBridge.handleRemotePayload(data.toString());
  }

  private Notification shown(String id) {
    for (StatusBarNotification n : manager.getActiveNotifications()) {
      if ((LiveUpdatesBridge.TAG_PREFIX + id).equals(n.getTag())) return n.getNotification();
    }
    return null;
  }

  private static JSONObject json(String text) {
    try {
      return new JSONObject(text);
    } catch (org.json.JSONException e) {
      throw new AssertionError(text, e);
    }
  }

  /** {@code "<update>:<action>"} of a press as JSON. */
  private static String summary(String press) {
    JSONObject p = json(press);
    return p.optString("update") + ":" + p.optString("action");
  }

  private static List<String> summaries(String[] presses) {
    List<String> out = new ArrayList<>();
    for (String p : presses) out.add(summary(p));
    return out;
  }

  /** A press as Dart hands it back. */
  /** A press made a minute ago (presses older than a day are dropped). */
  private static String press(String update, String action) {
    return "{\"id\":\"" + update + action + "\",\"update\":\"" + update + "\",\"action\":\""
        + action + "\",\"at\":" + (System.currentTimeMillis() - 60_000) + ",\"openApp\":false}";
  }

  /** {@code "<update>|<key>|<route>"} of a tap as JSON. */
  private static String tapOf(String tap) {
    JSONObject t = json(tap);
    return t.optString("update") + "|" + t.optString("key", "-") + "|" + t.optString("route", "-");
  }

  private static List<String> tapsOf(List<String> taps) {
    List<String> out = new ArrayList<>();
    for (String t : taps) out.add(tapOf(t));
    return out;
  }

  private Intent tapIntentOf(String id) {
    return new Intent(shadowOf(shown(id).contentIntent).getSavedIntent());
  }

  @Test
  public void visibilityIsPrivateWithoutPublicVersionByDefault() throws Exception {
    Notification n = shown(LiveUpdatesBridge.start("{\"title\":\"Order\"}"));
    assertEquals(Notification.VISIBILITY_PRIVATE, n.visibility);
    assertEquals(null, n.publicVersion);
  }

  @Test
  public void publicContentBecomesThePublicVersion() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Order #1234\",\"body\":\"Gate code 4321\",\"progress\":0.4,"
                + "\"timerEnd\":1893456000,\"colorArgb\":4278190335,\"channelId\":\"rides\","
                + "\"shortCriticalText\":\"4321\","
                + "\"metrics\":[{\"label\":\"ETA\",\"type\":\"integer\",\"value\":5}],"
                + "\"steps\":{\"labels\":[\"A\",\"B\"],\"current\":1},"
                + "\"journey\":{\"from\":\"A\",\"to\":\"B\"},"
                + "\"actions\":[{\"id\":\"call\",\"title\":\"Call\"}],"
                + "\"publicContent\":{\"title\":\"Delivery\",\"body\":\"On the way\","
                + "\"keepProgress\":true,\"keepTimer\":true}}");
    Notification n = shown(id);
    assertEquals(Notification.VISIBILITY_PRIVATE, n.visibility);
    assertEquals(1, n.actions.length);
    Notification p = n.publicVersion;
    assertNotNull(p);
    assertEquals("Delivery", p.extras.getString(Notification.EXTRA_TITLE));
    assertEquals("On the way", p.extras.getCharSequence(Notification.EXTRA_TEXT).toString());
    assertEquals(null, p.actions);
    assertEquals(null, p.extras.getCharSequence(Notification.EXTRA_SUB_TEXT));
    assertEquals("rides", p.getChannelId());
    assertEquals(0xFF0000FF, p.color);
    assertTrue((p.flags & Notification.FLAG_ONGOING_EVENT) != 0);
    assertEquals(1893456000000L, p.when);
    assertTrue(p.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER));
    // The progress is kept (ProgressStyle on Android 16), the stages are not.
    assertEquals(
        "android.app.Notification$ProgressStyle", p.extras.getString(Notification.EXTRA_TEMPLATE));
    Notification.ProgressStyle style =
        (Notification.ProgressStyle) Notification.Builder.recoverBuilder(app, p).getStyle();
    assertEquals(40, style.getProgress());
    assertEquals(100, style.getProgressMax());
    assertTrue(style.getProgressPoints().isEmpty());
    assertNotNull(p.contentIntent);
  }

  @Test
  public void publicContentCanDropProgressAndTimer() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Order\",\"progress\":0.4,\"timerStart\":1893456000,"
                + "\"whenEpochMillis\":1893456000000,\"showChronometer\":true,"
                + "\"publicContent\":{\"title\":\"Delivery\","
                + "\"keepProgress\":false,\"keepTimer\":false}}");
    Notification p = shown(id).publicVersion;
    assertEquals("Delivery", p.extras.getString(Notification.EXTRA_TITLE));
    assertEquals(null, p.extras.getCharSequence(Notification.EXTRA_TEXT));
    assertEquals(null, p.extras.getString(Notification.EXTRA_TEMPLATE));
    assertEquals(0, p.extras.getInt(Notification.EXTRA_PROGRESS_MAX));
    assertFalse(p.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER));
    // The system's post time, not the timer or `when` of the full content.
    assertTrue(p.when < 1893456000000L);
  }

  @Test
  public void keepFlagsThatAreNotBooleansDropProgressAndTimer() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Order\",\"progress\":0.4,\"timerStart\":1893456000,"
                + "\"showChronometer\":true,"
                + "\"publicContent\":{\"title\":\"Delivery\","
                + "\"keepProgress\":0,\"keepTimer\":\"false\"}}");
    Notification p = shown(id).publicVersion;
    assertEquals(0, p.extras.getInt(Notification.EXTRA_PROGRESS_MAX));
    assertFalse(p.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER));
  }

  @Test
  public void secretVisibilityHidesTheNotification() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Order\",\"androidLockScreenVisibility\":\"secret\","
                + "\"publicContent\":{\"title\":\"Delivery\"}}");
    Notification n = shown(id);
    assertEquals(Notification.VISIBILITY_SECRET, n.visibility);
    assertEquals(null, n.publicVersion);
  }

  @Test
  public void anUnknownVisibilityHidesTheNotification() throws Exception {
    for (String value :
        new String[] {
          "\"Secret\"", "\"hidden\"", "\"\"", "true", "1", "{}", "\"Private\"", "\"PUBLIC\"",
          "\"pr\u0131vate\"", "[\"private\"]"
        }) {
      remote(
          "start",
          "v",
          "{\"title\":\"Order\",\"publicContent\":{\"title\":\"Delivery\"},"
              + "\"androidLockScreenVisibility\":" + value + "}");
      assertEquals(value, Notification.VISIBILITY_SECRET, shown("v").visibility);
      assertNull(value, shown("v").publicVersion);
    }
    // "public" would show the content: it counts as "private".
    for (String value : new String[] {"null", "\"private\"", "\"public\""}) {
      remote(
          "start",
          "v",
          "{\"title\":\"Order\",\"publicContent\":{\"title\":\"Delivery\"},"
              + "\"androidLockScreenVisibility\":" + value + "}");
      assertEquals(value, Notification.VISIBILITY_PRIVATE, shown("v").visibility);
      assertEquals(
          value,
          "Delivery",
          String.valueOf(
              shown("v").publicVersion.extras.getCharSequence(Notification.EXTRA_TITLE)));
    }
  }

  @Test
  public void malformedPublicContentShowsNothingOfTheFullContent() throws Exception {
    for (String value : new String[] {"\"x\"", "1", "true", "[]", "{}", "{\"body\":\"x\"}"}) {
      remote("start", "p", "{\"title\":\"Order\",\"body\":\"4321\",\"publicContent\":" + value + "}");
      assertEquals(value, Notification.VISIBILITY_PRIVATE, shown("p").visibility);
      assertNull(value, shown("p").publicVersion);
    }
  }

  @Test
  public void keepFlagsThatAreNotBooleansHideProgressAndTimer() throws Exception {
    for (String value : new String[] {"false", "0", "1", "\"false\"", "\"true\"", "{}"}) {
      remote(
          "start",
          "k",
          "{\"title\":\"Order\",\"progress\":0.4,\"timerEnd\":1893456000,"
              + "\"publicContent\":{\"title\":\"P\",\"keepProgress\":" + value + ","
              + "\"keepTimer\":" + value + "}}");
      Notification p = shown("k").publicVersion;
      assertNull(value, p.extras.getString(Notification.EXTRA_TEMPLATE));
      assertFalse(value, p.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER));
    }
  }

  @Test
  public void remotePayloadsUseThePublicContentKeys() throws Exception {
    remote(
        "start",
        "pub",
        "{\"title\":\"Order\",\"publicContent\":{\"title\":\"Delivery\"}}");
    assertEquals("Delivery", shown("pub").publicVersion.extras.getString(Notification.EXTRA_TITLE));
    remote("update", "pub", "{\"title\":\"Order\",\"androidLockScreenVisibility\":\"secret\"}");
    assertEquals(Notification.VISIBILITY_SECRET, shown("pub").visibility);
    // A publicContent without a title is ignored.
    remote("update", "pub", "{\"title\":\"Order\",\"publicContent\":{\"body\":\"x\"}}");
    assertEquals(Notification.VISIBILITY_PRIVATE, shown("pub").visibility);
    assertEquals(null, shown("pub").publicVersion);
  }

  @Test
  public void remotePayloadStartsUpdatesAndEnds() throws Exception {
    assertTrue(remote("start", "r1", "{\"title\":\"Order\",\"progress\":0.1}"));
    Notification n = shown("r1");
    assertNotNull(n);
    assertEquals("Order", n.extras.getString(Notification.EXTRA_TITLE));
    assertTrue(Arrays.asList(LiveUpdatesBridge.activeIds()).contains("r1"));

    assertTrue(remote("update", "r1", "{\"title\":\"Order\",\"body\":\"On the way\"}"));
    assertEquals("On the way", shown("r1").extras.getCharSequence(Notification.EXTRA_TEXT).toString());

    assertTrue(remote("end", "r1", null));
    // The content shown last stays as an ended notification.
    assertEndedLook(shown("r1"), "Order");
    assertFalse(Arrays.asList(LiveUpdatesBridge.activeIds()).contains("r1"));
    // An update for an ended update does not bring it back.
    assertTrue(remote("update", "r1", "{\"title\":\"Again\"}"));
    assertEndedLook(shown("r1"), "Order");
  }

  private static final long HOUR = 60 * 60 * 1000L;

  private static void assertEndedLook(Notification n, String title) {
    assertNotNull(n);
    assertEquals(title, n.extras.getString(Notification.EXTRA_TITLE));
    assertFalse((n.flags & Notification.FLAG_ONGOING_EVENT) != 0);
    assertTrue((n.flags & Notification.FLAG_AUTO_CANCEL) != 0);
    assertFalse(n.extras.getBoolean("android.requestPromotedOngoing"));
    assertEquals(null, n.deleteIntent);
  }

  @Test
  public void endKeepsTheLastContentForFourHoursByDefault() throws Exception {
    String id =
        LiveUpdatesBridge.startOrUpdate(
            "order-k",
            "{\"title\":\"Order\",\"body\":\"On the way\",\"progress\":0.5,\"route\":\"/o\","
                + "\"actions\":[{\"id\":\"call\",\"title\":\"Call\"}],"
                + "\"publicContent\":{\"title\":\"Delivery\"}}");
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    LiveUpdatesBridge.end(id, null, -1);
    Notification n = shown(id);
    assertEndedLook(n, "Order");
    assertEquals("On the way", n.extras.getCharSequence(Notification.EXTRA_TEXT).toString());
    assertEquals(null, n.actions);
    assertNotNull(n.contentIntent);
    assertEquals(4 * HOUR, n.getTimeoutAfter());
    assertEndedLook(n.publicVersion, "Delivery");
    // The ended notification keeps its key, as an ended iOS activity does.
    assertEquals("order-k", LiveUpdatesBridge.keyForId(id));
    // The start made before anything listened is kept for the first listener.
    assertEquals(Arrays.asList("started:" + id, "ended:" + id), events);
    assertFalse(Arrays.asList(LiveUpdatesBridge.activeIds()).contains(id));
    // The key starts a new update.
    LiveUpdatesBridge.startOrUpdate("order-k", "{\"title\":\"Again\"}");
    assertTrue((shown(id).flags & Notification.FLAG_ONGOING_EVENT) != 0);
  }

  @Test
  public void dismissAfterIsCappedAtFourHours() throws Exception {
    String a = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    LiveUpdatesBridge.end(a, null, 60);
    assertEquals(60_000, shown(a).getTimeoutAfter());
    String b = LiveUpdatesBridge.start("{\"title\":\"B\"}");
    LiveUpdatesBridge.end(b, "{\"title\":\"Done\"}", 24 * 3600);
    assertEquals(4 * HOUR, shown(b).getTimeoutAfter());
    String c = LiveUpdatesBridge.start("{\"title\":\"C\"}");
    LiveUpdatesBridge.end(c, "{\"title\":\"Done\"}", -1);
    assertEquals(4 * HOUR, shown(c).getTimeoutAfter());
  }

  @Test
  public void dismissAfterZeroRemovesItAtOnce() throws Exception {
    String a = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    LiveUpdatesBridge.end(a, null, 0);
    assertEquals(null, shown(a));
    String b = LiveUpdatesBridge.start("{\"title\":\"B\"}");
    LiveUpdatesBridge.end(b, "{\"title\":\"Done\"}", 0);
    assertEquals(null, shown(b));
    remote("start", "r9", "{\"title\":\"R\"}");
    JSONObject data =
        new JSONObject()
            .put("live_updates_event", "end")
            .put("live_updates_id", "r9")
            .put("live_updates_dismiss_after", 0);
    LiveUpdatesBridge.handleRemotePayload(data.toString());
    assertEquals(null, shown("r9"));
  }

  @Test
  public void endingAnEndedUpdateAgainLeavesItAsItIs() throws Exception {
    String a = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    LiveUpdatesBridge.end(a, null, 60);
    LiveUpdatesBridge.end(a, null, -1);
    assertEquals(60_000, shown(a).getTimeoutAfter());
    remote("start", "r10", "{\"title\":\"R\"}");
    remote("end", "r10", null);
    remote("end", "r10", null);
    assertEndedLook(shown("r10"), "R");
    // Zero still removes it.
    LiveUpdatesBridge.end(a, null, 0);
    assertEquals(null, shown(a));
  }

  @Test
  public void theEndedLookDropsTimersAndButtonsButKeepsProgress() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Order\",\"progress\":0.5,\"timerEnd\":1893456000,"
                + "\"actions\":[{\"id\":\"call\",\"title\":\"Call\"}]}");
    LiveUpdatesBridge.end(id, null, -1);
    Notification n = shown(id);
    assertEndedLook(n, "Order");
    assertFalse(n.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER));
    assertEquals(null, n.actions);
  }

  @Test
  public void afterARestartTheShownNotificationIsKept() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Order\",\"body\":\"On the way\",\"timerEnd\":1893456000,"
                + "\"actions\":[{\"id\":\"call\",\"title\":\"Call\"}],"
                + "\"publicContent\":{\"title\":\"Delivery\"}}");
    LiveUpdatesBridge.forgetPostsInProcess(id);
    LiveUpdatesBridge.end(id, null, -1);
    Notification n = shown(id);
    assertEndedLook(n, "Order");
    assertEquals("On the way", n.extras.getCharSequence(Notification.EXTRA_TEXT).toString());
    assertFalse(n.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER));
    assertEquals(null, n.actions);
    assertEquals(4 * HOUR, n.getTimeoutAfter());
    assertEndedLook(n.publicVersion, "Delivery");
    assertEquals(null, LiveUpdatesBridge.keyForId(id));
  }

  @Test
  public void finalContentDropsRunningTimersAndTimeMetrics() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"Order\"}");
    LiveUpdatesBridge.end(
        id,
        "{\"title\":\"Arrived\",\"timerEnd\":1893456000,\"criticalMetric\":1,"
            + "\"metrics\":[{\"label\":\"Stops\",\"type\":\"integer\",\"value\":3},"
            + "{\"label\":\"ETA\",\"type\":\"timer\",\"value\":1893456000000}]}",
        -1);
    assertFalse(shown(id).extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER));
    JSONObject ended =
        LiveUpdatesBridge.endedContent(
            new JSONObject(
                "{\"criticalMetric\":1,\"metrics\":[{\"type\":\"integer\",\"value\":3},"
                    + "{\"type\":\"stopwatch\",\"value\":1}]}"));
    assertEquals(1, ended.getJSONArray("metrics").length());
    assertFalse(ended.has("criticalMetric"));
    assertFalse(
        LiveUpdatesBridge.endedContent(
                new JSONObject("{\"metrics\":[{\"type\":\"timer\",\"value\":1}]}"))
            .has("metrics"));
  }

  @Test
  public void aNonFiniteDismissTimeUsesTheDefault() throws Exception {
    assertEquals(4 * HOUR, LiveUpdatesBridge.keepEndedMillis(Double.NaN));
    assertEquals(4 * HOUR, LiveUpdatesBridge.keepEndedMillis(Double.POSITIVE_INFINITY));
  }

  @Test
  public void aSecondEndRightAfterTheFirstKeepsTheFinalContent() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"Order\"}");
    LiveUpdatesBridge.end(id, "{\"title\":\"Delivered\"}", 300);
    LiveUpdatesBridge.end(id, null, -1);
    Notification n = shown(id);
    assertEquals("Delivered", n.extras.getString(Notification.EXTRA_TITLE));
    assertEquals(300_000, n.getTimeoutAfter());
  }

  @Test
  public void endedIsReportedOnceAndFinalContentDoesNotBringBackAGoneUpdate() throws Exception {
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    String id = LiveUpdatesBridge.start("{\"title\":\"Order\"}");
    LiveUpdatesBridge.end(id, null, 0);
    LiveUpdatesBridge.end(id, "{\"title\":\"Delivered\"}", -1);
    assertEquals(null, shown(id));
    assertEquals(Arrays.asList("started:" + id, "ended:" + id), events);
  }

  @Test
  public void finalContentReplacesAnEndedNotification() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"Order\"}");
    LiveUpdatesBridge.end(id, null, -1);
    LiveUpdatesBridge.forgetPostsInProcess(id);
    // A later end with final content, after the moment of the first end.
    LiveUpdatesBridge.end(id, "{\"title\":\"Delivered\"}", 60);
    assertEquals("Delivered", shown(id).extras.getString(Notification.EXTRA_TITLE));
  }

  @Test
  public void anUnreadableRemoteDismissTimeUsesTheDefault() throws Exception {
    remote("start", "r11", "{\"title\":\"R\"}");
    JSONObject data =
        new JSONObject()
            .put("live_updates_event", "end")
            .put("live_updates_id", "r11")
            .put("live_updates_dismiss_after", "");
    LiveUpdatesBridge.handleRemotePayload(data.toString());
    assertEquals(4 * HOUR, shown("r11").getTimeoutAfter());
  }

  @Test
  public void endAfterATimeoutReportsNothingAndShowsNothing() throws Exception {
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    String id = LiveUpdatesBridge.start("{\"title\":\"Order\",\"timeoutAfterMillis\":60000}");
    // The system removed it and the dismiss receiver reported the timeout.
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.timedOut(app, id);
    LiveUpdatesBridge.end(id, "{\"title\":\"Delivered\"}", -1);
    assertEquals(null, shown(id));
    assertEquals(Arrays.asList("started:" + id, "ended:" + id), events);
  }

  @Test
  public void endIsReportedForAKnownUpdateThatIsNotShown() throws Exception {
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    String id = LiveUpdatesBridge.start("{\"title\":\"Order\"}");
    // Not listed (for example with notifications blocked), and not posted a
    // moment ago.
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.forgetPostsInProcess(id);
    LiveUpdatesBridge.end(id, null, -1);
    assertEquals(Arrays.asList("started:" + id, "ended:" + id), events);
    // The key starts (and is reported) again.
    LiveUpdatesBridge.startOrUpdate(id, "{\"title\":\"Again\"}");
    assertEquals("started:" + id, events.get(events.size() - 1));
  }

  @Test
  public void finalContentDoesNotBringBackAnUpdateRemovedAMomentAgo() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"Order\"}");
    LiveUpdatesBridge.end(id, null, -1);
    LiveUpdatesBridge.end(id, null, 0);
    LiveUpdatesBridge.end(id, "{\"title\":\"Delivered\"}", -1);
    assertEquals(null, shown(id));
  }

  @Test
  public void endAllAlsoRemovesEndedUpdates() throws Exception {
    String a = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    String b = LiveUpdatesBridge.start("{\"title\":\"B\"}");
    LiveUpdatesBridge.end(a, null, -1);
    LiveUpdatesBridge.endAll(false);
    assertEquals(null, shown(a));
    assertEquals(null, shown(b));
  }

  /** The events of {@code id} only: endAll also ends updates that earlier tests left known. */
  private static List<String> eventsOf(List<String> events, String id) {
    List<String> out = new ArrayList<>();
    for (String e : events) if (e.endsWith(":" + id)) out.add(e);
    return out;
  }

  @Test
  public void endAllForgetsDismissedKeys() throws Exception {
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    String id = LiveUpdatesBridge.startOrUpdate("order-all", "{\"title\":\"A\"}");
    Intent delete = shadowOf(shown(id).deleteIntent).getSavedIntent();
    // The user swipes it away.
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    LiveUpdatesBridge.startOrUpdate(id, "{\"title\":\"B\"}");
    assertEquals(null, shown(id));
    // For example when the user logs out: the dismissal is forgotten and
    // nothing more is reported for it.
    LiveUpdatesBridge.endAll(true);
    assertEquals(null, LiveUpdatesBridge.stateOf(id));
    assertEquals(Arrays.asList("started:" + id, "dismissed:" + id), eventsOf(events, id));
    // After logging in again the key shows (and is reported) again.
    LiveUpdatesBridge.startOrUpdate(id, "{\"title\":\"C\"}");
    assertEquals("C", shown(id).extras.getString(Notification.EXTRA_TITLE));
    assertEquals("started:" + id, events.get(events.size() - 1));
  }

  @Test
  public void aSwipeReportedAfterEndAllDoesNotHideTheKey() throws Exception {
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    String id = LiveUpdatesBridge.startOrUpdate("order-late", "{\"title\":\"A\"}");
    Intent delete = shadowOf(shown(id).deleteIntent).getSavedIntent();
    // The user swipes it away, and endAll runs before the broadcast comes
    // (not posted a moment ago): endAll ends it as it ends any update it
    // reported started.
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.forgetPostsInProcess(id);
    LiveUpdatesBridge.endAll(false);
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    assertEquals(null, LiveUpdatesBridge.stateOf(id));
    assertEquals(Arrays.asList("started:" + id, "ended:" + id), eventsOf(events, id));
    LiveUpdatesBridge.startOrUpdate(id, "{\"title\":\"B\"}");
    assertEquals("B", shown(id).extras.getString(Notification.EXTRA_TITLE));
    assertEquals(
        Arrays.asList("started:" + id, "ended:" + id, "started:" + id), eventsOf(events, id));
    // A swipe of the update posted after endAll counts again.
    delete = shadowOf(shown(id).deleteIntent).getSavedIntent();
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    assertEquals("dismissed", LiveUpdatesBridge.stateOf(id));
    assertEquals("dismissed:" + id, events.get(events.size() - 1));
  }

  @Test
  public void aSwipeReportedAfterARemoteStartShowedTheKeyAgainIsIgnored() throws Exception {
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    remote("start", "r-again", "{\"title\":\"A\"}");
    // A copy: the system sends the intent as it is at the swipe.
    Intent delete = new Intent(shadowOf(shown("r-again").deleteIntent).getSavedIntent());
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + "r-again", LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.forgetPostsInProcess("r-again");
    // The server shows it again before the broadcast comes.
    remote("start", "r-again", "{\"title\":\"B\"}");
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    assertEquals("active", LiveUpdatesBridge.stateOf("r-again"));
    LiveUpdatesBridge.update("r-again", "{\"title\":\"C\"}");
    assertEquals("C", shown("r-again").extras.getString(Notification.EXTRA_TITLE));
    assertFalse(eventsOf(events, "r-again").contains("dismissed:r-again"));
  }

  @Test
  public void aSwipeReportedAfterAQuickRepostWins() throws Exception {
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    LiveUpdatesBridge.startOrUpdate("order-quick", "{\"title\":\"A\"}");
    Intent delete = new Intent(shadowOf(shown("order-quick").deleteIntent).getSavedIntent());
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + "order-quick", LiveUpdatesBridge.NOTIFICATION_ID);
    // Posted again a moment later (still counted as shown), before the broadcast comes.
    LiveUpdatesBridge.startOrUpdate("order-quick", "{\"title\":\"B\"}");
    assertNotNull(shown("order-quick"));
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    assertEquals("dismissed", LiveUpdatesBridge.stateOf("order-quick"));
    assertNull(shown("order-quick"));
    assertEquals("dismissed:order-quick", events.get(events.size() - 1));
    assertThrows(
        IllegalStateException.class,
        () -> LiveUpdatesBridge.update("order-quick", "{\"title\":\"C\"}"));
  }

  @Test
  public void aSwipeReportedAfterAQuickUpdateWins() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    Intent delete = new Intent(shadowOf(shown(id).deleteIntent).getSavedIntent());
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.update(id, "{\"title\":\"B\"}");
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    assertEquals("dismissed", LiveUpdatesBridge.stateOf(id));
    assertNull(shown(id));
  }

  @Test
  public void aTimeoutReportedAfterAQuickRepostIsIgnored() throws Exception {
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    // Removed at endAt, a second from now: within the receiver's slack of its timeout at once.
    long end = System.currentTimeMillis() + 1000;
    LiveUpdatesBridge.startOrUpdate(
        "order-to",
        "{\"title\":\"A\",\"endAt\":" + (end / 1000.0) + ",\"removeAtEnd\":true}");
    Intent delete = new Intent(shadowOf(shown("order-to").deleteIntent).getSavedIntent());
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + "order-to", LiveUpdatesBridge.NOTIFICATION_ID);
    // Posted again at the timeout, before the broadcast comes.
    LiveUpdatesBridge.startOrUpdate("order-to", "{\"title\":\"B\"}");
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    assertEquals("active", LiveUpdatesBridge.stateOf("order-to"));
    assertEquals("B", shown("order-to").extras.getString(Notification.EXTRA_TITLE));
    assertFalse(eventsOf(events, "order-to").contains("ended:order-to"));
  }

  @Test
  public void aSwipeReportedAfterEndAndANewStartOfTheKeyIsIgnored() throws Exception {
    LiveUpdatesBridge.startOrUpdate("order-new", "{\"title\":\"A\"}");
    Intent delete = new Intent(shadowOf(shown("order-new").deleteIntent).getSavedIntent());
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + "order-new", LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.end("order-new", null, 0);
    LiveUpdatesBridge.startOrUpdate("order-new", "{\"title\":\"B\"}");
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    assertEquals("active", LiveUpdatesBridge.stateOf("order-new"));
    assertEquals("B", shown("order-new").extras.getString(Notification.EXTRA_TITLE));
  }

  @Test
  public void aSwipeReportedAfterAQuickEndRemovesTheEndedNotification() throws Exception {
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    LiveUpdatesBridge.startOrUpdate("order-end", "{\"title\":\"A\"}");
    LiveUpdatesBridge.update("order-end", "{\"title\":\"B\"}");
    Intent delete = new Intent(shadowOf(shown("order-end").deleteIntent).getSavedIntent());
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + "order-end", LiveUpdatesBridge.NOTIFICATION_ID);
    // Ended a moment after the post, before the broadcast comes: counted as running, so the
    // content posted last comes back as an ended notification.
    LiveUpdatesBridge.end("order-end", null, -1);
    assertEquals("B", shown("order-end").extras.getString(Notification.EXTRA_TITLE));
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    assertNull(shown("order-end"));
    assertNull(LiveUpdatesBridge.stateOf("order-end"));
    assertEquals(
        Arrays.asList("started:order-end", "ended:order-end"), eventsOf(events, "order-end"));
    // The app ended it, so the key is not hidden.
    LiveUpdatesBridge.startOrUpdate("order-end", "{\"title\":\"C\"}");
    assertEquals("C", shown("order-end").extras.getString(Notification.EXTRA_TITLE));
  }

  @Test
  public void aSwipeReportedAfterAQuickEndWithFinalContentRemovesIt() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    Intent delete = new Intent(shadowOf(shown(id).deleteIntent).getSavedIntent());
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.end(id, "{\"title\":\"Done\"}", -1);
    // A second end with final content keeps what the first one remembered.
    LiveUpdatesBridge.end(id, "{\"title\":\"Done again\"}", -1);
    assertEquals("Done again", shown(id).extras.getString(Notification.EXTRA_TITLE));
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    assertNull(shown(id));
    // Final content does not bring it back afterwards.
    LiveUpdatesBridge.end(id, "{\"title\":\"Late\"}", -1);
    assertNull(shown(id));
  }

  @Test
  public void aSwipeReportedAfterAQuickEndKeepsANewStartOfTheKey() throws Exception {
    LiveUpdatesBridge.startOrUpdate("order-end-again", "{\"title\":\"A\"}");
    Intent delete = new Intent(shadowOf(shown("order-end-again").deleteIntent).getSavedIntent());
    manager.cancel(
        LiveUpdatesBridge.TAG_PREFIX + "order-end-again", LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.end("order-end-again", null, -1);
    LiveUpdatesBridge.startOrUpdate("order-end-again", "{\"title\":\"B\"}");
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    assertEquals("active", LiveUpdatesBridge.stateOf("order-end-again"));
    assertEquals("B", shown("order-end-again").extras.getString(Notification.EXTRA_TITLE));
  }

  @Test
  public void aRemovalReportedAfterAnEndOfAShownUpdateRemovesTheEndedNotification()
      throws Exception {
    // Listed when end() runs (not posted a moment ago): the removal can only have come between
    // the check and the ended notification, so it is gone too.
    String id = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    Intent delete = new Intent(shadowOf(shown(id).deleteIntent).getSavedIntent());
    LiveUpdatesBridge.forgetPostsInProcess(id);
    LiveUpdatesBridge.end(id, null, -1);
    assertNotNull(shown(id));
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    assertNull(shown(id));
  }

  @Test
  public void aTimeoutReportedAfterAQuickEndKeepsTheFinalContent() throws Exception {
    // Removed at endAt, a second from now: within the receiver's slack of its timeout at once.
    long end = System.currentTimeMillis() + 1000;
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"endAt\":" + (end / 1000.0) + ",\"removeAtEnd\":true}");
    Intent delete = new Intent(shadowOf(shown(id).deleteIntent).getSavedIntent());
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
    // Timed out just before the app ends it with final content.
    LiveUpdatesBridge.end(id, "{\"title\":\"Delivered\"}", -1);
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    assertEquals("Delivered", shown(id).extras.getString(Notification.EXTRA_TITLE));
  }

  @Test
  public void aSwipeReportedAfterAQuickRemoteEndRemovesTheEndedNotification() throws Exception {
    remote("start", "r-end-swipe", "{\"title\":\"A\"}");
    Intent delete = new Intent(shadowOf(shown("r-end-swipe").deleteIntent).getSavedIntent());
    manager.cancel(
        LiveUpdatesBridge.TAG_PREFIX + "r-end-swipe", LiveUpdatesBridge.NOTIFICATION_ID);
    remote("end", "r-end-swipe", null);
    assertNotNull(shown("r-end-swipe"));
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    assertNull(shown("r-end-swipe"));
  }

  @Test
  public void onlyTheNewestEndedUpdatesAreRemovedByALateSwipe() throws Exception {
    int count = LiveUpdatesBridge.MAX_ENDED_REMOVAL_TOKENS + 1;
    List<String> ids = new ArrayList<>();
    List<Intent> deletes = new ArrayList<>();
    for (int i = 0; i < count; i++) {
      String id = LiveUpdatesBridge.start("{\"title\":\"A\"}");
      ids.add(id);
      deletes.add(new Intent(shadowOf(shown(id).deleteIntent).getSavedIntent()));
      manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
      LiveUpdatesBridge.end(id, null, -1);
    }
    // The oldest is no longer remembered: its ended notification stays.
    new LiveUpdatesDismissReceiver().onReceive(app, deletes.get(0));
    assertNotNull(shown(ids.get(0)));
    new LiveUpdatesDismissReceiver().onReceive(app, deletes.get(count - 1));
    assertNull(shown(ids.get(count - 1)));
  }

  private interface Call {
    void run() throws Exception;
  }

  @Test
  public void changesFromAnotherThreadWaitForTheOneRunning() throws Exception {
    Intent delete =
        new Intent(app, LiveUpdatesDismissReceiver.class)
            .putExtra("com.ttechapp.live_updates.ID", "locked");
    java.util.Map<String, Call> calls = new java.util.LinkedHashMap<>();
    calls.put("start", () -> LiveUpdatesBridge.start("{\"title\":\"A\"}"));
    calls.put(
        "startOrUpdate", () -> LiveUpdatesBridge.startOrUpdate("locked", "{\"title\":\"A\"}"));
    calls.put("update", () -> LiveUpdatesBridge.update("locked", "{\"title\":\"A\"}"));
    calls.put("end", () -> LiveUpdatesBridge.end("locked", null, 0));
    calls.put("remove", () -> LiveUpdatesBridge.remove("locked"));
    calls.put("endAll", () -> LiveUpdatesBridge.endAll(false));
    calls.put("handleRemotePayload", () -> remote("end", "locked", null));
    long later = System.currentTimeMillis() + 3_600_000;
    calls.put("schedule", () -> LiveUpdatesBridge.schedule("locked", "{}", later, false, 0));
    calls.put("reschedule", () -> LiveUpdatesBridge.reschedule("locked", null, later));
    calls.put("cancelScheduled", () -> LiveUpdatesBridge.cancelScheduled("locked"));
    calls.put("cancelAllScheduled", LiveUpdatesBridge::cancelAllScheduled);
    calls.put("removal broadcast", () -> new LiveUpdatesDismissReceiver().onReceive(app, delete));
    calls.put("endAt alarm", () -> LiveUpdatesBridge.endAlarmFired(app, "locked", "", false));
    calls.put("schedule alarm", () -> LiveUpdatesScheduler.fire(app, "locked"));
    calls.put("end alarm", () -> LiveUpdatesScheduler.fireEnd(app, "locked"));
    calls.put("alarms set again", () -> LiveUpdatesScheduler.restoreAll(app));
    for (java.util.Map.Entry<String, Call> call : calls.entrySet()) {
      Thread thread =
          new Thread(
              () -> {
                try {
                  call.getValue().run();
                } catch (Exception e) {
                  // Only whether it waits matters here.
                }
              });
      Thread.State state;
      synchronized (LiveUpdatesBridge.stateLock) {
        thread.start();
        long deadline = System.currentTimeMillis() + 5_000;
        do {
          Thread.sleep(5);
          state = thread.getState();
        } while (state != Thread.State.BLOCKED
            && state != Thread.State.TERMINATED
            && System.currentTimeMillis() < deadline);
      }
      thread.join(5_000);
      assertEquals(call.getKey(), Thread.State.BLOCKED, state);
      assertFalse(call.getKey(), thread.isAlive());
    }
  }

  @Test
  public void aSwipeWithoutTokenFromAnEarlierVersionCounts() throws Exception {
    LiveUpdatesBridge.startOrUpdate("order-old", "{\"title\":\"A\"}");
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + "order-old", LiveUpdatesBridge.NOTIFICATION_ID);
    Intent delete =
        new Intent(app, LiveUpdatesDismissReceiver.class)
            .putExtra("com.ttechapp.live_updates.ID", "order-old");
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    assertEquals("dismissed", LiveUpdatesBridge.stateOf("order-old"));
  }

  @Test
  public void remoteEndReportsAKnownUpdateThatIsNotShown() throws Exception {
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    remote("start", "r-gone", "{\"title\":\"A\"}");
    // Removed by the system, for example when notifications were turned off.
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + "r-gone", LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.forgetPostsInProcess("r-gone");
    remote("end", "r-gone", null);
    assertEquals(Arrays.asList("started:r-gone", "ended:r-gone"), eventsOf(events, "r-gone"));
    // Reported once: endAll does not report it again.
    LiveUpdatesBridge.endAll(false);
    assertEquals(Arrays.asList("started:r-gone", "ended:r-gone"), eventsOf(events, "r-gone"));
  }

  @Test
  public void dismissedUpdatesStayDismissedUntilRestarted() throws Exception {
    remote("start", "r2", "{\"title\":\"A\"}");
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + "r2", LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.markDismissed(app, "r2");
    remote("update", "r2", "{\"title\":\"B\"}");
    assertEquals(null, shown("r2"));
    remote("start", "r2", "{\"title\":\"C\"}");
    assertEquals("C", shown("r2").extras.getString(Notification.EXTRA_TITLE));
  }

  @Test
  public void notLiveUpdatesPayloadsAreIgnored() throws Exception {
    assertFalse(LiveUpdatesBridge.handleRemotePayload("{\"other\":\"x\"}"));
    assertFalse(LiveUpdatesBridge.handleRemotePayload("{\"live_updates_id\":\"r3\"}"));
  }

  @Test
  public void liveUpdatesPayloadsThatCannotBeAppliedFail() throws Exception {
    String[] payloads = {
      // start and update need content.
      "{\"live_updates_event\":\"start\",\"live_updates_id\":\"r3\"}",
      "{\"live_updates_event\":\"update\",\"live_updates_id\":\"r3\"}",
      // Not start, update or end.
      "{\"live_updates_event\":\"explode\",\"live_updates_id\":\"r3\","
          + "\"live_updates_content\":\"{\\\"title\\\":\\\"x\\\"}\"}",
      "{\"live_updates_event\":\"\",\"live_updates_id\":\"r3\"}",
      "{\"live_updates_event\":null,\"live_updates_id\":\"r3\"}",
      // No id.
      "{\"live_updates_event\":\"end\"}",
      "{\"live_updates_event\":\"end\",\"live_updates_id\":\"\"}",
      "{\"live_updates_event\":\"end\",\"live_updates_id\":null}",
    };
    for (String payload : payloads) {
      JSONException e =
          assertThrows(
              payload, JSONException.class, () -> LiveUpdatesBridge.handleRemotePayload(payload));
      assertFalse(e.toString(), e.toString().contains("r3"));
      assertFalse(e.toString(), e.toString().contains("explode"));
    }
    assertEquals(null, shown("r3"));
  }

  @Test
  public void aRemoteStartToAMissingChannelChecksTheDefaultOne() throws Exception {
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    // The user turned off the default channel, which a remote start to a
    // channel the app has not created uses.
    manager.createNotificationChannel(
        new NotificationChannel("live_updates", "Live updates", NotificationManager.IMPORTANCE_NONE));
    assertTrue(remote("start", "r-nope", "{\"title\":\"A\",\"channelId\":\"nope\"}"));
    assertEquals(null, shown("r-nope"));
    assertTrue(events.isEmpty());
    assertFalse(Arrays.asList(LiveUpdatesBridge.activeIds()).contains("r-nope"));
  }

  @Test
  public void remotePayloadsCannotCreateChannels() throws Exception {
    remote("start", "r4", "{\"title\":\"A\",\"channelId\":\"evil\",\"channelName\":\"Evil\"}");
    assertEquals("live_updates", shown("r4").getChannelId());
    assertEquals(null, manager.getNotificationChannel("evil"));
  }

  @Test
  public void localStartCreatesRequestedChannel() throws Exception {
    String id =
        LiveUpdatesBridge.start("{\"title\":\"A\",\"channelId\":\"rides\",\"channelName\":\"Rides\"}");
    assertEquals("rides", shown(id).getChannelId());
    assertEquals("Rides", manager.getNotificationChannel("rides").getName().toString());
  }

  @Test
  public void startOrUpdateReusesTheKey() throws Exception {
    String a = LiveUpdatesBridge.startOrUpdate("order-9", "{\"title\":\"A\"}");
    String b = LiveUpdatesBridge.startOrUpdate("order-9", "{\"title\":\"B\"}");
    assertEquals(a, b);
    assertEquals("B", shown(a).extras.getString(Notification.EXTRA_TITLE));
  }

  @Test
  public void tapRoutesNeedTheIntentToken() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"A\",\"route\":\"/orders/1\"}");
    Intent tap = shadowOf(shown(id).contentIntent).getSavedIntent();
    List<String> routes = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(routes::add, 1);

    Intent forged = new Intent().putExtra(LiveUpdatesBridge.EXTRA_ROUTE, "/evil");
    LiveUpdatesBridge.handleIntent(forged, false);
    Intent wrongToken =
        new Intent()
            .putExtra(LiveUpdatesBridge.EXTRA_ROUTE, "/evil")
            .putExtra(LiveUpdatesBridge.EXTRA_UPDATE_ID, id)
            .putExtra(LiveUpdatesBridge.EXTRA_TOKEN, "guess");
    LiveUpdatesBridge.handleIntent(wrongToken, false);
    assertTrue(routes.isEmpty());

    Intent launch = new Intent(tap);
    LiveUpdatesBridge.handleIntent(launch, false);
    assertEquals(Arrays.asList(id + "|-|/orders/1"), tapsOf(routes));
    // The internal data URI must not reach Flutter as a deep link.
    assertEquals(null, launch.getData());
  }

  @Test
  public void listenersOfADetachedEngineAreDropped() {
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(p -> got.add(summary(p)), 1, null, NO_IDS);
    LiveUpdatesBridge.engineDetached(2); // another engine: still listening
    LiveUpdatesBridge.emitAction(app, "u1", "a");
    assertEquals(Arrays.asList("u1:a"), got);
    LiveUpdatesBridge.engineDetached(1);
    LiveUpdatesBridge.emitAction(app, "u1", "b");
    assertEquals(1, got.size());
    assertEquals(Arrays.asList("u1:b"), summaries(LiveUpdatesBridge.takeQueuedActions()));
  }

  @Test
  public void unobservedPressesAreQueuedAgain() {
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(p -> got.add(summary(p)), 1, null, NO_IDS);
    LiveUpdatesBridge.unobserveActions(1);
    LiveUpdatesBridge.requeueActions(new String[] {press("u3", "later"), "not json"});
    LiveUpdatesBridge.emitAction(app, "u3", "next");
    assertTrue(got.isEmpty());
    assertEquals(
        Arrays.asList("u3:later", "u3:next"), summaries(LiveUpdatesBridge.takeQueuedActions()));
  }

  @Test
  public void aPerUpdateListenerLeavesOtherPressesQueued() {
    LiveUpdatesBridge.emitAction(app, "a", "queued");
    LiveUpdatesBridge.emitAction(app, "b", "queued");
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(
        p -> got.add(summary(p)), 1, new String[] {"a"}, NO_IDS);
    LiveUpdatesBridge.emitAction(app, "a", "live");
    LiveUpdatesBridge.emitAction(app, "b", "live");
    assertEquals(Arrays.asList("a:queued", "a:live"), got);
    // B's presses stay in the persistent queue, for the background handler.
    assertEquals(
        Arrays.asList("b:queued", "b:live"), summaries(LiveUpdatesBridge.takeQueuedActions()));
  }

  @Test
  public void wideningTheFilterHandsOverQueuedPresses() {
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(
        p -> got.add(summary(p)), 1, new String[] {"a"}, NO_IDS);
    LiveUpdatesBridge.emitAction(app, "b", "x");
    assertTrue(got.isEmpty());
    LiveUpdatesBridge.setActionFilter(1, null, NO_IDS);
    assertEquals(Arrays.asList("b:x"), got);
    // Another engine cannot change this engine's filter.
    LiveUpdatesBridge.setActionFilter(2, new String[] {"a"}, NO_IDS);
    LiveUpdatesBridge.emitAction(app, "c", "y");
    assertEquals("c:y", got.get(1));
  }

  @Test
  public void backgroundHandlerDoesNotTakeWhatTheAppListensFor() {
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.emitAction(app, "b", "x");
    LiveUpdatesBridge.observeActions(
        p -> got.add(summary(p)), 1, new String[] {"a"}, NO_IDS);
    assertEquals(Arrays.asList("b:x"), summaries(LiveUpdatesBridge.takeQueuedActions()));
    assertTrue(got.isEmpty());
  }

  @Test
  public void localEndDoesNotBringBackADismissedUpdate() throws Exception {
    String id = LiveUpdatesBridge.startOrUpdate("order-d", "{\"title\":\"A\"}");
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.markDismissed(app, id);
    LiveUpdatesBridge.end(id, "{\"title\":\"Delivered\"}", -1);
    assertEquals(null, shown(id));
  }

  @Test
  public void endedFinalContentHasAnEndedPublicVersion() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"Order\"}");
    LiveUpdatesBridge.end(
        id, "{\"title\":\"Delivered\",\"publicContent\":{\"title\":\"Done\"}}", 30);
    Notification n = shown(id);
    assertFalse((n.flags & Notification.FLAG_ONGOING_EVENT) != 0);
    assertFalse(n.extras.getBoolean("android.requestPromotedOngoing"));
    Notification p = n.publicVersion;
    assertEquals("Done", p.extras.getString(Notification.EXTRA_TITLE));
    assertFalse((p.flags & Notification.FLAG_ONGOING_EVENT) != 0);
    assertTrue((p.flags & Notification.FLAG_AUTO_CANCEL) != 0);
    assertFalse(p.extras.getBoolean("android.requestPromotedOngoing"));
  }

  @Test
  public void theAlertObjectAlertsOnAndroidToo() throws Exception {
    JSONObject withAlert = new JSONObject("{\"title\":\"A\",\"alert\":{\"title\":\"t\",\"body\":\"b\"}}");
    assertTrue(LiveUpdatesBridge.wantsAlert(withAlert));
    assertTrue(LiveUpdatesBridge.wantsAlert(new JSONObject("{\"alert\":{}}")));
    assertFalse(LiveUpdatesBridge.wantsAlert(new JSONObject("{\"title\":\"A\"}")));
    assertFalse(LiveUpdatesBridge.wantsAlert(new JSONObject("{\"alert\":true}")));
    // The key of 0.7 is not read any more.
    assertFalse(LiveUpdatesBridge.wantsAlert(new JSONObject("{\"androidAlert\":true}")));
    // What stays after the end does not alert.
    assertFalse(LiveUpdatesBridge.endedContent(withAlert).has("alert"));
  }

  @Test
  public void startFailsWhenNotificationsAreOff() throws Exception {
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    shadowOf(manager).setNotificationsEnabled(false);
    try {
      LiveUpdatesBridge.start("{\"title\":\"A\"}");
      org.junit.Assert.fail("start must fail");
    } catch (IllegalStateException expected) {
      // As iOS with Live Activities turned off.
    }
    try {
      LiveUpdatesBridge.startOrUpdate("off-key", "{\"title\":\"A\"}");
      org.junit.Assert.fail("startOrUpdate must fail");
    } catch (IllegalStateException expected) {
      // Same.
    }
    try {
      // A time that has passed shows it now, as startOrUpdate.
      LiveUpdatesBridge.schedule("off-key", "{\"title\":\"A\"}", 0, true, 0);
      org.junit.Assert.fail("schedule for now must fail");
    } catch (IllegalStateException expected) {
      // Same.
    }
    // Rescheduling to now as well; a later time is kept for later.
    shadowOf(manager).setNotificationsEnabled(true);
    long later = System.currentTimeMillis() + 3_600_000;
    LiveUpdatesBridge.schedule("off-key", "{\"title\":\"A\"}", later, true, 0);
    shadowOf(manager).setNotificationsEnabled(false);
    LiveUpdatesBridge.reschedule("off-key", null, later + 60_000);
    try {
      LiveUpdatesBridge.reschedule("off-key", null, 0);
      org.junit.Assert.fail("reschedule to now must fail");
    } catch (IllegalStateException expected) {
      // Same.
    }
    LiveUpdatesBridge.cancelScheduled("off-key");
    // A schedule whose time comes now posts nothing and reports nothing.
    assertEquals("off-key", LiveUpdatesBridge.startOrUpdate("off-key", "{\"title\":\"A\"}", false));
    // Rescheduling a key without a schedule reports that, not the setting.
    try {
      LiveUpdatesBridge.reschedule("no-schedule", "{\"title\":\"A\"}", 0);
      org.junit.Assert.fail("reschedule without a schedule must fail");
    } catch (IllegalStateException expected) {
      assertTrue(expected.getMessage().contains("No live update is scheduled"));
    }
    assertTrue(events.isEmpty());
    assertFalse(Arrays.asList(LiveUpdatesBridge.activeIds()).contains("off-key"));
    shadowOf(manager).setNotificationsEnabled(true);
  }

  @Test
  public void updatesFailOnceTheChannelIsTurnedOff() throws Exception {
    LiveUpdatesBridge.startOrUpdate("shown-key", "{\"title\":\"A\",\"channelId\":\"later-off\"}");
    manager.getNotificationChannel("later-off").setImportance(NotificationManager.IMPORTANCE_NONE);
    for (Runnable call :
        new Runnable[] {
          () -> {
            try {
              LiveUpdatesBridge.startOrUpdate(
                  "shown-key", "{\"title\":\"B\",\"channelId\":\"later-off\"}");
            } catch (org.json.JSONException e) {
              throw new AssertionError(e);
            }
          },
          () -> {
            try {
              LiveUpdatesBridge.update("shown-key", "{\"title\":\"B\",\"channelId\":\"later-off\"}");
            } catch (org.json.JSONException e) {
              throw new AssertionError(e);
            }
          },
        }) {
      try {
        call.run();
        org.junit.Assert.fail("must fail while nothing can be shown");
      } catch (IllegalStateException expected) {
        // As start().
      }
    }
  }

  @Test
  @Config(sdk = 36)
  public void startFailsWhenTheChannelGroupIsOff() throws Exception {
    android.app.NotificationChannelGroup group =
        new android.app.NotificationChannelGroup("g", "Group");
    // setBlocked is hidden from the SDK stubs.
    android.app.NotificationChannelGroup.class
        .getMethod("setBlocked", boolean.class)
        .invoke(group, true);
    manager.createNotificationChannelGroup(group);
    android.app.NotificationChannel channel =
        new android.app.NotificationChannel("grouped", "Grouped", NotificationManager.IMPORTANCE_DEFAULT);
    channel.setGroup("g");
    manager.createNotificationChannel(channel);
    try {
      LiveUpdatesBridge.start("{\"title\":\"A\",\"channelId\":\"grouped\"}");
      org.junit.Assert.fail("start must fail");
    } catch (IllegalStateException expected) {
      // The user turned that channel's group off.
    }
  }

  @Test
  public void aRemoteStartWhileNotificationsAreOffReportsNothing() throws Exception {
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    shadowOf(manager).setNotificationsEnabled(false);
    assertTrue(remote("start", "r-off", "{\"title\":\"A\"}"));
    shadowOf(manager).setNotificationsEnabled(true);
    assertEquals(null, shown("r-off"));
    assertTrue(events.isEmpty());
    assertFalse(Arrays.asList(LiveUpdatesBridge.activeIds()).contains("r-off"));
  }

  @Test
  public void startFailsOnABlockedChannel() throws Exception {
    manager.createNotificationChannel(
        new android.app.NotificationChannel(
            "off", "Off", NotificationManager.IMPORTANCE_NONE));
    try {
      LiveUpdatesBridge.start("{\"title\":\"A\",\"channelId\":\"off\"}");
      org.junit.Assert.fail("start must fail");
    } catch (IllegalStateException expected) {
      // The user turned that channel off.
    }
  }

  @Test
  public void intentsFromRecentsAreNotDeliveredAgain() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"A\",\"route\":\"/orders/2\"}");
    Intent tap = new Intent(shadowOf(shown(id).contentIntent).getSavedIntent());
    tap.addFlags(Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY);
    List<String> routes = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(routes::add, 1);
    LiveUpdatesBridge.handleIntent(tap, false);
    assertTrue(routes.isEmpty());
  }

  @Test
  public void everyWaitingPermissionRequestCompletes() {
    shadowOf(app).denyPermissions(android.Manifest.permission.POST_NOTIFICATIONS);
    LiveUpdatesBridge.activity =
        org.robolectric.Robolectric.buildActivity(android.app.Activity.class).setup().get();
    List<Boolean> results = new ArrayList<>();
    LiveUpdatesBridge.requestPermission(results::add);
    LiveUpdatesBridge.requestPermission(results::add);
    assertTrue(results.isEmpty());
    // The activity goes away without a result: both callers still complete.
    LiveUpdatesBridge.permissionPromptGone();
    assertEquals(Arrays.asList(false, false), results);
    LiveUpdatesBridge.activity = null;
  }

  @Test
  public void remoteEndDoesNotBringBackADismissedUpdate() throws Exception {
    remote("start", "r5", "{\"title\":\"A\"}");
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + "r5", LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.markDismissed(app, "r5");
    remote("end", "r5", "{\"title\":\"Delivered\",\"channelId\":\"promo\"}");
    assertEquals(null, shown("r5"));
    assertEquals(null, manager.getNotificationChannel("promo"));
  }

  @Test
  public void remoteEndKeepsFinalContentForFourHoursWithoutDismissTime() throws Exception {
    remote("start", "r6", "{\"title\":\"A\"}");
    remote("end", "r6", "{\"title\":\"Delivered\"}");
    assertEquals("Delivered", shown("r6").extras.getString(Notification.EXTRA_TITLE));
    assertEquals(4 * HOUR, shown("r6").getTimeoutAfter());
  }

  @Test
  public void timeoutIsNotADismissal() throws Exception {
    LiveUpdatesBridge.startOrUpdate("order-t", "{\"title\":\"A\",\"timeoutAfterMillis\":60000}");
    Intent delete = shadowOf(shown("order-t").deleteIntent).getSavedIntent();
    long deadline = delete.getLongExtra("com.ttechapp.live_updates.DEADLINE", 0);
    assertTrue(deadline > System.currentTimeMillis());
    // As if the system removed it at the deadline.
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + "order-t", LiveUpdatesBridge.NOTIFICATION_ID);
    delete.putExtra("com.ttechapp.live_updates.DEADLINE", System.currentTimeMillis());
    delete.putExtra(
        "com.ttechapp.live_updates.ELAPSED_DEADLINE", android.os.SystemClock.elapsedRealtime());
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    LiveUpdatesBridge.startOrUpdate("order-t", "{\"title\":\"B\"}");
    assertEquals("B", shown("order-t").extras.getString(Notification.EXTRA_TITLE));
  }

  @Test
  public void swipeIsADismissal() throws Exception {
    LiveUpdatesBridge.startOrUpdate("order-s", "{\"title\":\"A\",\"timeoutAfterMillis\":600000}");
    Intent delete = shadowOf(shown("order-s").deleteIntent).getSavedIntent();
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + "order-s", LiveUpdatesBridge.NOTIFICATION_ID);
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    LiveUpdatesBridge.startOrUpdate("order-s", "{\"title\":\"B\"}");
    assertEquals(null, shown("order-s"));
  }

  @Test
  public void pressesAreQueuedUntilSomeoneListens() {
    LiveUpdatesBridge.emitAction(app, "u1", "cancel");
    LiveUpdatesBridge.emitAction(app, "u1", "details");
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(p -> got.add(summary(p)), 1, null, NO_IDS);
    assertEquals(Arrays.asList("u1:cancel", "u1:details"), got);
    LiveUpdatesBridge.emitAction(app, "u2", "cancel");
    assertEquals("u2:cancel", got.get(2));
  }

  @Test
  public void actionButtonsAreAddedWithUnlockRequirement() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"actions\":[{\"id\":\"cancel\",\"title\":\"Cancel\","
                + "\"requiresUnlock\":true},{\"id\":\"track\",\"title\":\"Track\",\"opensApp\":true}]}");
    Notification.Action[] actions = shown(id).actions;
    assertEquals(2, actions.length);
    assertEquals("Cancel", actions[0].title.toString());
    assertTrue(actions[0].isAuthenticationRequired());
    assertFalse(actions[1].isAuthenticationRequired());
  }

  @Test
  public void progressUsesProgressStyleOnAndroid16() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"A\",\"progress\":0.5,\"metrics\":[{\"label\":\"x\",\"type\":\"integer\",\"value\":1}]}");
    assertEquals(
        "android.app.Notification$ProgressStyle",
        shown(id).extras.getString(Notification.EXTRA_TEMPLATE));
  }

  @Test
  public void countdownTimerUsesTheChronometer() throws Exception {
    long end = System.currentTimeMillis() + 600_000;
    String id = LiveUpdatesBridge.start("{\"title\":\"A\",\"timerEnd\":" + (end / 1000.0) + "}");
    Notification n = shown(id);
    assertEquals(end, n.when, 1);
    assertTrue(n.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER));
    assertTrue(n.extras.getBoolean(Notification.EXTRA_CHRONOMETER_COUNT_DOWN));
  }

  @Test
  public void stopwatchCountsUp() throws Exception {
    long start = System.currentTimeMillis() - 60_000;
    String id = LiveUpdatesBridge.start("{\"title\":\"A\",\"timerStart\":" + (start / 1000.0) + "}");
    Notification n = shown(id);
    assertEquals(start, n.when, 1);
    assertTrue(n.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER));
    assertFalse(n.extras.getBoolean(Notification.EXTRA_CHRONOMETER_COUNT_DOWN));
  }

  @Test
  public void aPausedTimerIsTextNotAChronometer() throws Exception {
    long end = System.currentTimeMillis() + 600_000;
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Run\",\"timerPaused\":754.5,\"timerEnd\":" + (end / 1000.0) + "}");
    Notification n = shown(id);
    // It wins over the countdown: no chronometer, no removal at its end.
    assertFalse(n.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER));
    assertTrue(n.getTimeoutAfter() > 3_600_000);
    assertEquals("12:34", n.getShortCriticalText());
    assertEquals("12:34", text(n, Notification.EXTRA_TEXT));
    // With a body the time follows it; the app's chip text wins.
    LiveUpdatesBridge.update(
        id, "{\"title\":\"Run\",\"body\":\"Paused\",\"timerPaused\":60,\"shortCriticalText\":\"Rest\"}");
    n = shown(id);
    assertEquals("Paused \u00b7 01:00", text(n, Notification.EXTRA_TEXT));
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
    assertEquals("Rest", n.getShortCriticalText());
    // Not a time to show: no timer.
    assertEquals(-1, LiveUpdatesBridge.pausedTimerMillis(new JSONObject("{\"timerPaused\":\"x\"}")));
    assertEquals(-1, LiveUpdatesBridge.pausedTimerMillis(new JSONObject("{\"timerPaused\":1e12}")));
    assertEquals(0, LiveUpdatesBridge.pausedTimerMillis(new JSONObject("{\"timerPaused\":-3}")));
  }

  @Test
  public void aCountdownWithAStartShowsItsProgressWhenPosted() throws Exception {
    long now = System.currentTimeMillis();
    String times =
        "\"timerStart\":" + (now / 1000.0 - 900) + ",\"timerEnd\":" + (now / 1000.0 + 2700);
    String id = LiveUpdatesBridge.start("{\"title\":\"Parking\"," + times + "}");
    Notification n = shown(id);
    assertTrue(n.extras.getBoolean(Notification.EXTRA_CHRONOMETER_COUNT_DOWN));
    Notification.ProgressStyle style =
        (Notification.ProgressStyle) Notification.Builder.recoverBuilder(app, n).getStyle();
    assertEquals(25, style.getProgress());
    // Its own progress wins.
    LiveUpdatesBridge.update(id, "{\"title\":\"Parking\",\"progress\":0.9," + times + "}");
    style = (Notification.ProgressStyle) Notification.Builder.recoverBuilder(app, shown(id)).getStyle();
    assertEquals(90, style.getProgress());
    // The plain progress bar too.
    LiveUpdatesBridge.update(
        id, "{\"title\":\"Parking\",\"androidMode\":\"classic\"," + times + "}");
    assertEquals(25, shown(id).extras.getInt(Notification.EXTRA_PROGRESS));
    // A start after the end, a stopwatch or a paused timer: no bar.
    JSONObject reversed =
        new JSONObject("{\"timerStart\":" + (now / 1000.0 + 10) + ",\"timerEnd\":" + (now / 1000.0) + "}");
    assertTrue(Double.isNaN(LiveUpdatesBridge.timerProgress(reversed, now)));
    JSONObject stopwatch = new JSONObject("{\"timerStart\":" + (now / 1000.0) + "}");
    assertTrue(Double.isNaN(LiveUpdatesBridge.timerProgress(stopwatch, now)));
    JSONObject paused = new JSONObject("{\"title\":\"P\"," + times + ",\"timerPaused\":5}");
    assertTrue(Double.isNaN(LiveUpdatesBridge.timerProgress(paused, now)));
    // Clamped once the time is over.
    assertEquals(
        1.0,
        LiveUpdatesBridge.timerProgress(new JSONObject("{" + times + "}"), now + 3_600_000),
        0);
  }

  @Test
  public void afterARestartTheEndedLookDropsTheTimeBarButKeepsItsOwnProgress() throws Exception {
    long now = System.currentTimeMillis();
    String times =
        "\"timerStart\":" + (now / 1000.0 - 900) + ",\"timerEnd\":" + (now / 1000.0 + 2700);
    String id =
        LiveUpdatesBridge.start("{\"title\":\"Parking\",\"body\":\"Level 2\"," + times + "}");
    LiveUpdatesBridge.forgetPostsInProcess(id);
    LiveUpdatesBridge.end(id, null, -1);
    Notification n = shown(id);
    assertFalse((n.flags & Notification.FLAG_ONGOING_EVENT) != 0);
    assertFalse(
        Notification.Builder.recoverBuilder(app, n).getStyle() instanceof Notification.ProgressStyle);
    assertEquals(0, n.extras.getInt(Notification.EXTRA_PROGRESS_MAX));
    // Without the bar, the text wraps when expanded, as in a notification
    // posted without progress.
    assertEquals("Level 2", text(n, Notification.EXTRA_BIG_TEXT));
    // A bar of its own stays, as in the ended content.
    id = LiveUpdatesBridge.start("{\"title\":\"Parking\",\"progress\":0.5," + times + "}");
    LiveUpdatesBridge.forgetPostsInProcess(id);
    LiveUpdatesBridge.end(id, null, -1);
    Notification.ProgressStyle style =
        (Notification.ProgressStyle) Notification.Builder.recoverBuilder(app, shown(id)).getStyle();
    assertEquals(50, style.getProgress());
  }

  @Test
  @Config(sdk = 37)
  public void pausedTimeLeftOutOnlyForMetricsThatMetricStyleShows() throws Exception {
    // Rejected entries come first: MetricStyle shows the fourth, the paused time.
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Pasta\",\"body\":\"Paused\",\"timerPaused\":754,\"metrics\":["
                + "{\"label\":\"Bad\",\"type\":\"integer\",\"value\":\"12\"},"
                + "{\"label\":\"Nan\",\"type\":\"decimal\",\"value\":\"NaN\"},"
                + "{\"label\":\"Step\",\"type\":\"integer\",\"value\":2},"
                + "{\"label\":\"Left\",\"type\":\"pausedTimer\",\"value\":754000}]}");
    Notification n = shown(id);
    assertEquals(
        "android.app.Notification$MetricStyle", n.extras.getString(Notification.EXTRA_TEMPLATE));
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
    // A paused metric that MetricStyle did not take leaves the time in the text.
    JSONObject content =
        new JSONObject(
            "{\"title\":\"Trip\",\"timerPaused\":754,\"metrics\":["
                + "{\"label\":\"Left\",\"type\":\"pausedTimer\",\"value\":754000},"
                + "{\"label\":\"Step\",\"type\":\"integer\",\"value\":2}]}");
    assertEquals(
        "12:34",
        LiveUpdatesBridge.detailText(content, false, " \u00b7 ", java.util.Arrays.asList(1)));
    assertNull(
        LiveUpdatesBridge.detailText(content, false, " \u00b7 ", java.util.Arrays.asList(0, 1)));
  }

  @Test
  @Config(sdk = 37)
  public void afterARestartTheEndedLookKeepsMetricsThatDoNotRun() throws Exception {
    // Paused and fixed metrics stay, with the paused time that the text left to them.
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Pasta\",\"body\":\"Paused\",\"timerPaused\":754,\"metrics\":["
                + "{\"label\":\"Left\",\"type\":\"pausedTimer\",\"value\":754000},"
                + "{\"label\":\"Step\",\"type\":\"integer\",\"value\":2}]}");
    assertEquals(
        "android.app.Notification$MetricStyle",
        shown(id).extras.getString(Notification.EXTRA_TEMPLATE));
    LiveUpdatesBridge.forgetPostsInProcess(id);
    LiveUpdatesBridge.end(id, null, -1);
    Notification n = shown(id);
    assertFalse((n.flags & Notification.FLAG_ONGOING_EVENT) != 0);
    assertEquals(
        "android.app.Notification$MetricStyle", n.extras.getString(Notification.EXTRA_TEMPLATE));
    // A running time metric would keep counting: no metric style.
    id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Run\",\"metrics\":["
                + "{\"label\":\"Time\",\"type\":\"stopwatch\",\"value\":1000}]}");
    assertEquals(
        "android.app.Notification$MetricStyle",
        shown(id).extras.getString(Notification.EXTRA_TEMPLATE));
    LiveUpdatesBridge.forgetPostsInProcess(id);
    LiveUpdatesBridge.end(id, null, -1);
    assertNull(shown(id).extras.getString(Notification.EXTRA_TEMPLATE));
    // Also when it comes after a metric that MetricStyle rejects.
    id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Run\",\"metrics\":["
                + "{\"label\":\"A\",\"type\":\"integer\",\"value\":\"x\"},"
                + "{\"label\":\"B\",\"type\":\"integer\",\"value\":1},"
                + "{\"label\":\"C\",\"type\":\"text\",\"value\":\"c\"},"
                + "{\"label\":\"Time\",\"type\":\"stopwatch\",\"value\":1000}]}");
    LiveUpdatesBridge.forgetPostsInProcess(id);
    LiveUpdatesBridge.end(id, null, -1);
    assertNull(shown(id).extras.getString(Notification.EXTRA_TEMPLATE));
  }

  @Test
  public void thePublicVersionNeedsBothKeepFlagsForTheTimeBar() throws Exception {
    JSONObject content =
        new JSONObject("{\"title\":\"T\",\"timerStart\":1000,\"timerEnd\":4600,\"timerPaused\":null}");
    JSONObject noProgress =
        LiveUpdatesBridge.publicContent(
            content, new JSONObject("{\"title\":\"P\",\"keepProgress\":false}"));
    assertFalse(noProgress.has("timerStart"));
    assertEquals(4600, noProgress.getDouble("timerEnd"), 0);
    JSONObject both =
        LiveUpdatesBridge.publicContent(content, new JSONObject("{\"title\":\"P\"}"));
    assertEquals(1000, both.getDouble("timerStart"), 0);
    // A stopwatch keeps its start.
    JSONObject stopwatch =
        LiveUpdatesBridge.publicContent(
            new JSONObject("{\"title\":\"T\",\"timerStart\":1000}"),
            new JSONObject("{\"title\":\"P\",\"keepProgress\":false}"));
    assertEquals(1000, stopwatch.getDouble("timerStart"), 0);
    JSONObject paused =
        LiveUpdatesBridge.publicContent(
            new JSONObject("{\"title\":\"T\",\"timerPaused\":60}"),
            new JSONObject("{\"title\":\"P\"}"));
    assertEquals(60, paused.getDouble("timerPaused"), 0);
  }

  @Test
  public void invalidTimersAreIgnored() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"A\",\"timerEnd\":\"soon\"}");
    assertFalse(shown(id).extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER));
  }

  @Test
  public void timeoutAndAlert() throws Exception {
    String id =
        LiveUpdatesBridge.start("{\"title\":\"A\",\"timeoutAfterMillis\":3600000}");
    Notification n = shown(id);
    assertEquals(3_600_000, n.getTimeoutAfter());
    assertTrue((n.flags & Notification.FLAG_ONLY_ALERT_ONCE) != 0);
    LiveUpdatesBridge.update(id, "{\"title\":\"B\",\"alert\":{}}");
    assertEquals(0, shown(id).flags & Notification.FLAG_ONLY_ALERT_ONCE);
    // A second alert within 10 seconds is muted.
    LiveUpdatesBridge.update(id, "{\"title\":\"C\",\"alert\":{}}");
    assertTrue((shown(id).flags & Notification.FLAG_ONLY_ALERT_ONCE) != 0);
  }

  @Test
  public void shortTimeoutsAndQualifiedIconNamesAreRejected() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"timeoutAfterMillis\":1,"
                + "\"icon\":{\"native\":\"android:drawable/ic_dialog_alert\"}}");
    Notification n = shown(id);
    assertEquals(60_000, n.getTimeoutAfter());
    assertEquals(android.R.drawable.ic_dialog_info, n.getSmallIcon().getResId());
  }

  @Test
  public void iconsThatCannotBeShownUseTheDefault() throws Exception {
    for (String icon :
        new String[] {
          "{\"native\":\"no_such_drawable\"}",
          "{\"symbol\":\"shippingbox\"}",
          "{\"asset\":\"assets/missing.png\"}",
          "{\"asset\":\"../secret.png\"}",
          "{}",
          "\"ic_plain_string\""
        }) {
      String id = LiveUpdatesBridge.start("{\"title\":\"A\",\"icon\":" + icon + "}");
      assertEquals(icon, android.R.drawable.ic_dialog_info, shown(id).getSmallIcon().getResId());
    }
  }

  @Test
  public void androidSmallIconWinsAndFailsToTheDefaultNotToIcon() throws Exception {
    android.os.Bundle meta = new android.os.Bundle();
    meta.putInt(LiveUpdatesBridge.DEFAULT_ICON_META, android.R.drawable.ic_menu_add);
    shadowOf(app.getPackageManager())
        .getInternalMutablePackageInfo(app.getPackageName())
        .applicationInfo
        .metaData = meta;
    // No icon at all: the manifest default.
    String id = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    assertEquals(android.R.drawable.ic_menu_add, shown(id).getSmallIcon().getResId());
    // A missing androidSmallIcon does not fall back to icon.
    id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"icon\":{\"native\":\"x\"},\"androidSmallIcon\":{\"symbol\":\"y\"}}");
    assertEquals(android.R.drawable.ic_menu_add, shown(id).getSmallIcon().getResId());
    // A 0.1.x string value is not an icon object: the default, not icon.
    id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"icon\":{\"native\":\"ic_dialog_info\"},\"androidSmallIcon\":\"ic_x\"}");
    assertEquals(android.R.drawable.ic_menu_add, shown(id).getSmallIcon().getResId());
  }

  @Test
  public void theFormerNameOfTheDefaultIconMetaDataIsStillRead() throws Exception {
    android.os.Bundle meta = new android.os.Bundle();
    meta.putInt(LiveUpdatesBridge.FORMER_DEFAULT_ICON_META, android.R.drawable.ic_menu_add);
    shadowOf(app.getPackageManager())
        .getInternalMutablePackageInfo(app.getPackageName())
        .applicationInfo
        .metaData = meta;
    String id = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    assertEquals(android.R.drawable.ic_menu_add, shown(id).getSmallIcon().getResId());
    // The current name wins.
    meta.putInt(LiveUpdatesBridge.DEFAULT_ICON_META, android.R.drawable.ic_menu_delete);
    LiveUpdatesBridge.engineAttached(app); // Reads the meta-data again.
    id = LiveUpdatesBridge.start("{\"title\":\"B\"}");
    assertEquals(android.R.drawable.ic_menu_delete, shown(id).getSmallIcon().getResId());
  }

  @Test
  public void defaultIconMetaDataThatIsNotADrawableFallsBackToTheAppIcon() throws Exception {
    android.os.Bundle meta = new android.os.Bundle();
    // A string resource, not a drawable.
    meta.putInt(LiveUpdatesBridge.DEFAULT_ICON_META, android.R.string.ok);
    shadowOf(app.getPackageManager())
        .getInternalMutablePackageInfo(app.getPackageName())
        .applicationInfo
        .metaData = meta;
    String id = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    assertEquals(android.R.drawable.ic_dialog_info, shown(id).getSmallIcon().getResId());

    // A plain value instead of android:resource, and an id that does not exist.
    android.os.Bundle string = new android.os.Bundle();
    string.putString(LiveUpdatesBridge.DEFAULT_ICON_META, "ic_stat");
    android.os.Bundle missing = new android.os.Bundle();
    missing.putInt(LiveUpdatesBridge.DEFAULT_ICON_META, 0x7f7f7f7f);
    for (android.os.Bundle bad : new android.os.Bundle[] {string, missing}) {
      shadowOf(app.getPackageManager())
          .getInternalMutablePackageInfo(app.getPackageName())
          .applicationInfo
          .metaData = bad;
      LiveUpdatesBridge.engineAttached(app); // Reads the meta-data again.
      id = LiveUpdatesBridge.start("{\"title\":\"B\"}");
      assertEquals(android.R.drawable.ic_dialog_info, shown(id).getSmallIcon().getResId());
    }
  }

  @Test
  public void progressSegmentsAndPoints() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"progress\":0.5,"
                + "\"progressSegments\":[{\"length\":1,\"colorArgb\":4294901760},{\"length\":3},\"bad\",{\"length\":-5}],"
                + "\"progressPoints\":[{\"position\":0.25},{\"position\":7},{\"position\":\"x\"}]}");
    Notification n = shown(id);
    Notification.ProgressStyle style =
        (Notification.ProgressStyle) Notification.Builder.recoverBuilder(app, n).getStyle();
    // Lengths 1 + 3 + 1 (the negative one is clamped to 1); "bad" is skipped.
    assertEquals(3, style.getProgressSegments().size());
    assertEquals(0xFFFF0000, style.getProgressSegments().get(0).getColor());
    assertEquals(5, style.getProgressMax());
    assertEquals(3, style.getProgress()); // round(0.5 * 5)
    assertEquals(2, style.getProgressPoints().size());
    assertEquals(1, style.getProgressPoints().get(0).getPosition()); // round(0.25 * 5)
    assertEquals(5, style.getProgressPoints().get(1).getPosition()); // clamped to the end
  }

  @Test
  public void keysAreReportedForKeyedUpdatesOnly() throws Exception {
    String plain = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    assertEquals(null, LiveUpdatesBridge.keyForId(plain));
    LiveUpdatesBridge.startOrUpdate("order-7", "{\"title\":\"B\"}");
    assertEquals("order-7", LiveUpdatesBridge.keyForId("order-7"));
    // update() keeps the key.
    LiveUpdatesBridge.update("order-7", "{\"title\":\"C\"}");
    assertEquals("order-7", LiveUpdatesBridge.keyForId("order-7"));
    remote("start", "remote-8", "{\"title\":\"D\"}");
    assertEquals("remote-8", LiveUpdatesBridge.keyForId("remote-8"));
    assertEquals(null, LiveUpdatesBridge.keyForId("missing"));
  }

  @Test
  public void classicModeUsesThePlainProgressBar() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"progress\":0.5,\"androidMode\":\"classic\","
                + "\"progressSegments\":[{\"length\":1}]}");
    Notification n = shown(id);
    assertEquals(null, n.extras.getString(Notification.EXTRA_TEMPLATE));
    assertEquals(100, n.extras.getInt(Notification.EXTRA_PROGRESS_MAX));
    assertEquals(50, n.extras.getInt(Notification.EXTRA_PROGRESS));
    assertFalse(n.extras.getBoolean("android.requestPromotedOngoing"));
  }

  @Test
  public void modesControlPromotion() throws Exception {
    String live = LiveUpdatesBridge.start("{\"title\":\"A\",\"progress\":0.5}");
    assertTrue(shown(live).extras.getBoolean("android.requestPromotedOngoing"));
    String ongoing =
        LiveUpdatesBridge.start("{\"title\":\"A\",\"progress\":0.5,\"androidMode\":\"ongoing\"}");
    assertFalse(shown(ongoing).extras.getBoolean("android.requestPromotedOngoing"));
    assertEquals(
        "android.app.Notification$ProgressStyle",
        shown(ongoing).extras.getString(Notification.EXTRA_TEMPLATE));
    // Payloads from before androidMode existed.
    String old =
        LiveUpdatesBridge.start("{\"title\":\"A\",\"progress\":0.5,\"requestPromotion\":false}");
    assertFalse(shown(old).extras.getBoolean("android.requestPromotedOngoing"));
  }

  @Test
  public void stepsBecomeSegmentsPointsAndText() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Order\",\"steps\":{\"labels\":[\"Placed\",\"Preparing\",\"On the way\",\"Delivered\"],\"current\":1}}");
    Notification n = shown(id);
    Notification.ProgressStyle style =
        (Notification.ProgressStyle) Notification.Builder.recoverBuilder(app, n).getStyle();
    assertEquals(3, style.getProgressSegments().size());
    assertEquals(3, style.getProgressPoints().size());
    assertEquals(300, style.getProgressMax());
    assertEquals(100, style.getProgress());
    assertEquals("2/4 Preparing", n.extras.getCharSequence(Notification.EXTRA_TEXT).toString());
  }

  @Test
  public void journeyAndMetricsAreShownAsText() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Trip\",\"body\":\"On time\",\"journey\":{\"from\":\"A\",\"to\":\"B\"},"
                + "\"metrics\":[{\"label\":\"Home\",\"type\":\"integer\",\"value\":2},"
                + "{\"label\":\"Dist\",\"type\":\"decimal\",\"value\":4.25,\"unit\":\"km\"},"
                + "{\"label\":\"ETA\",\"type\":\"timer\",\"value\":1}]}");
    Notification n = shown(id);
    // Below the title with the body, as on iOS; not in the header, which
    // cuts it off.
    assertEquals(
        "On time \u00b7 A \u2192 B \u00b7 Home: 2 \u00b7 Dist: 4.2 km", text(n, Notification.EXTRA_TEXT));
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
    // A paused timer or stopwatch shows its time; a running one is left out.
    LiveUpdatesBridge.update(
        id,
        "{\"title\":\"Trip\",\"metrics\":[{\"label\":\"Left\",\"type\":\"pausedTimer\","
            + "\"value\":754000},{\"label\":\"Run\",\"type\":\"pausedStopwatch\","
            + "\"value\":3661000},{\"label\":\"ETA\",\"type\":\"timer\",\"value\":1}]}");
    assertEquals("Left: 12:34 \u00b7 Run: 1:01:01", text(shown(id), Notification.EXTRA_TEXT));
    // A paused timer whose time a metric shows is not repeated.
    LiveUpdatesBridge.update(
        id,
        "{\"title\":\"Trip\",\"body\":\"Paused\",\"timerPaused\":754,\"metrics\":["
            + "{\"label\":\"Left\",\"type\":\"pausedTimer\",\"value\":754000}]}");
    assertEquals("Paused \u00b7 Left: 12:34", text(shown(id), Notification.EXTRA_TEXT));
    // Another time is shown.
    LiveUpdatesBridge.update(
        id,
        "{\"title\":\"Trip\",\"timerPaused\":60,\"metrics\":["
            + "{\"label\":\"Left\",\"type\":\"pausedTimer\",\"value\":754000}]}");
    assertEquals("01:00 \u00b7 Left: 12:34", text(shown(id), Notification.EXTRA_TEXT));
    // Also when the metrics are shown by MetricStyle instead of the text.
    JSONObject content =
        new JSONObject(
            "{\"title\":\"Trip\",\"timerPaused\":754,\"metrics\":["
                + "{\"label\":\"Left\",\"type\":\"pausedTimer\",\"value\":754000}]}");
    assertNull(LiveUpdatesBridge.detailText(content, false, " \u00b7 "));
    // Not next to a running metric: the ended look after a restart drops MetricStyle.
    assertEquals(
        "12:34",
        LiveUpdatesBridge.detailText(
            new JSONObject(
                "{\"title\":\"Trip\",\"timerPaused\":754,\"metrics\":["
                    + "{\"label\":\"Left\",\"type\":\"pausedTimer\",\"value\":754000},"
                    + "{\"label\":\"Total\",\"type\":\"stopwatch\",\"value\":1000}]}"),
            false,
            " \u00b7 "));
    assertEquals(
        "12:34",
        LiveUpdatesBridge.detailText(
            new JSONObject("{\"title\":\"Trip\",\"timerPaused\":754}"), false, " \u00b7 "));
    // A clock time that reads the same is another value.
    assertEquals(
        "12:34 \u00b7 Arrives: 12:34",
        LiveUpdatesBridge.detailText(
            new JSONObject(
                "{\"title\":\"Trip\",\"timerPaused\":754,\"metrics\":["
                    + "{\"label\":\"Arrives\",\"type\":\"text\",\"value\":\"12:34\"}]}"),
            true,
            " \u00b7 "));
  }

  @Test
  public void explicitProgressKeepsItsResolutionWithSteps() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Order\",\"progress\":0.6,\"steps\":{\"labels\":[\"A\",\"B\",\"C\",\"D\"],\"current\":1}}");
    Notification.ProgressStyle style =
        (Notification.ProgressStyle)
            Notification.Builder.recoverBuilder(app, shown(id)).getStyle();
    assertEquals(180, style.getProgress());
  }

  @Test
  public void manyStepsAreShownAsTextOnly() throws Exception {
    StringBuilder labels = new StringBuilder();
    for (int i = 1; i <= 25; i++) labels.append(i > 1 ? "," : "").append("\"S").append(i).append('"');
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Long\",\"steps\":{\"labels\":[" + labels + "],\"current\":22}}");
    Notification n = shown(id);
    Notification.ProgressStyle style =
        (Notification.ProgressStyle) Notification.Builder.recoverBuilder(app, n).getStyle();
    assertEquals(0, style.getProgressPoints().size());
    assertEquals("23/25 S23", n.extras.getCharSequence(Notification.EXTRA_TEXT).toString());
  }

  @Test
  public void journeyWithANullEndIsLeftOut() throws Exception {
    String id =
        LiveUpdatesBridge.start("{\"title\":\"Trip\",\"journey\":{\"from\":null,\"to\":\"B\"}}");
    assertEquals(null, shown(id).extras.getCharSequence(Notification.EXTRA_TEXT));
  }

  @Test
  public void tapsAndEventsReachEveryEngineUntilItDetaches() throws Exception {
    List<String> app1 = new ArrayList<>();
    List<String> bg = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(app1::add, 1);
    LiveUpdatesBridge.observeTaps(bg::add, 2); // a background engine
    List<String> events1 = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events1::add, 1);
    LiveUpdatesBridge.observeEvents(e -> {}, 2);
    LiveUpdatesBridge.engineDetached(2);

    String id = LiveUpdatesBridge.start("{\"title\":\"A\",\"route\":\"/r\"}");
    LiveUpdatesBridge.handleIntent(tapIntentOf(id), false);
    // The app's engine still gets them after the background engine left.
    assertEquals(Arrays.asList(id + "|-|/r"), tapsOf(app1));
    assertTrue(bg.isEmpty());
    assertEquals(Arrays.asList("started:" + id), events1);
  }

  @Test
  public void pendingTapsGoToTheNextListenerOnce() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"A\",\"route\":\"/later\"}");
    LiveUpdatesBridge.handleIntent(tapIntentOf(id), false);
    List<String> first = new ArrayList<>();
    List<String> second = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(first::add, 1);
    LiveUpdatesBridge.observeTaps(second::add, 2);
    assertEquals(Arrays.asList(id + "|-|/later"), tapsOf(first));
    assertTrue(second.isEmpty());
  }

  @Test
  public void theTapThatStartedTheActivityIsTheLaunchTap() throws Exception {
    String id = LiveUpdatesBridge.startOrUpdate("order-l", "{\"title\":\"A\",\"route\":\"/l\"}");
    LiveUpdatesBridge.activityAttached(1);
    LiveUpdatesBridge.handleIntent(tapIntentOf(id), true);
    LiveUpdatesBridge.handleIntent(tapIntentOf(id), false);
    // The same launch tap on every read; the later tap waits for a listener.
    assertEquals("order-l|order-l|/l", tapOf(LiveUpdatesBridge.launchTap(1)));
    assertEquals("order-l|order-l|/l", tapOf(LiveUpdatesBridge.launchTap(1)));
    List<String> taps = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(taps::add, 1);
    assertEquals(Arrays.asList("order-l|order-l|/l"), tapsOf(taps));
    // Another plugin's headless engine leaves the launch tap as it is.
    LiveUpdatesBridge.engineAttached(app, 3, false);
    assertEquals("order-l|order-l|/l", tapOf(LiveUpdatesBridge.launchTap(1)));
    LiveUpdatesBridge.engineDetached(3);
    // The same engine attached again (a configuration change) keeps it too.
    LiveUpdatesBridge.activityAttached(1);
    assertEquals("order-l|order-l|/l", tapOf(LiveUpdatesBridge.launchTap(1)));
    // A new engine in the activity runs a new program, which has no launch
    // tap yet.
    LiveUpdatesBridge.activityAttached(4);
    assertNull(LiveUpdatesBridge.launchTap(4));
  }

  @Test
  public void aTapOnAnEndedUpdateThatClosedOnTheTapHasItsKey() throws Exception {
    String id = LiveUpdatesBridge.startOrUpdate("order-e", "{\"title\":\"A\"}");
    LiveUpdatesBridge.end(id, "{\"title\":\"Done\",\"route\":\"/e\"}", 60);
    Intent tap = tapIntentOf(id);
    // The system closes an ended notification when it is tapped.
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
    List<String> taps = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(taps::add, 1);
    LiveUpdatesBridge.handleIntent(tap, false);
    assertEquals(Arrays.asList("order-e|order-e|/e"), tapsOf(taps));
    // An update without a key has none.
    String plain = LiveUpdatesBridge.start("{\"title\":\"B\"}");
    LiveUpdatesBridge.handleIntent(tapIntentOf(plain), false);
    assertEquals(plain + "|-|-", tapsOf(taps).get(1));
  }

  @Test
  public void aTapAfterTheLaunchTapWasReadGoesToListeners() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    // Read before the tap came: the tap must not be lost.
    assertNull(LiveUpdatesBridge.launchTap(1));
    LiveUpdatesBridge.handleIntent(tapIntentOf(id), true);
    assertNull(LiveUpdatesBridge.launchTap(1));
    List<String> taps = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(taps::add, 1);
    // A tap on an update without a route is reported too.
    assertEquals(Arrays.asList(id + "|-|-"), tapsOf(taps));
  }

  @Test
  public void aTapWhileTheAppListensIsNotTheLaunchTap() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    List<String> taps = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(taps::add, 1);
    LiveUpdatesBridge.handleIntent(tapIntentOf(id), true);
    assertEquals(1, taps.size());
    assertNull(LiveUpdatesBridge.launchTap(1));
  }

  @Test
  public void startsBeforeTheAppListensAreKeptForItsEngine() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    List<String> background = new ArrayList<>();
    LiveUpdatesBridge.markBackgroundEngine(2);
    LiveUpdatesBridge.observeEvents(background::add, 2);
    assertTrue(background.isEmpty());
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    assertEquals(Arrays.asList("started:" + id), events);
    // Then as they happen, to both.
    String next = LiveUpdatesBridge.start("{\"title\":\"B\"}");
    assertEquals(Arrays.asList("started:" + id, "started:" + next), events);
    assertEquals(Arrays.asList("started:" + next), background);
  }

  @Test
  public void aBackgroundEngineDoesNotTakeKeptTaps() throws Exception {
    LiveUpdatesBridge.engineAttached(app, 2, true);
    String id = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    LiveUpdatesBridge.handleIntent(tapIntentOf(id), false);
    List<String> background = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(background::add, 2);
    assertTrue(background.isEmpty());
    List<String> taps = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(taps::add, 1);
    assertEquals(Arrays.asList(id + "|-|-"), tapsOf(taps));
  }

  @Test
  public void tapsOfNotificationsFromEarlierVersionsFindTheirUpdate() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"A\",\"route\":\"/old\"}");
    String token = tapIntentOf(id).getStringExtra(LiveUpdatesBridge.EXTRA_TOKEN);
    // As posted before 0.8.0: the tap carries only the route.
    Intent legacy = app.getPackageManager().getLaunchIntentForPackage(app.getPackageName());
    legacy
        .setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP)
        .putExtra(LiveUpdatesBridge.EXTRA_ROUTE, "/old")
        .putExtra(LiveUpdatesBridge.EXTRA_TOKEN, token)
        .setData(LiveUpdatesBridge.intentUri("tap", "/old", ""));
    android.app.PendingIntent tap =
        android.app.PendingIntent.getActivity(
            app,
            0,
            legacy,
            android.app.PendingIntent.FLAG_IMMUTABLE
                | android.app.PendingIntent.FLAG_UPDATE_CURRENT);
    manager.notify(
        LiveUpdatesBridge.TAG_PREFIX + id,
        LiveUpdatesBridge.NOTIFICATION_ID,
        new Notification.Builder(app, shown(id).getChannelId())
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("A")
            .setContentIntent(tap)
            .build());
    List<String> taps = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(taps::add, 1);
    LiveUpdatesBridge.handleIntent(new Intent(legacy), false);
    assertEquals(Arrays.asList(id + "|-|/old"), tapsOf(taps));
  }

  @Test
  public void openAppPressGoesToTheListener() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"actions\":[{\"id\":\"track\",\"title\":\"Track\",\"opensApp\":true}]}");
    Intent press = shadowOf(shown(id).actions[0].actionIntent).getSavedIntent();
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(got::add, 1, null, NO_IDS);
    LiveUpdatesBridge.handleIntent(new Intent(press), false);
    assertEquals(1, got.size());
    JSONObject taken = json(got.get(0));
    assertEquals(id, taken.optString("update"));
    assertEquals("track", taken.optString("action"));
    assertTrue(taken.optBoolean("openApp"));
    assertFalse(taken.optString("id").isEmpty());
    assertTrue(Math.abs(taken.optLong("at") - System.currentTimeMillis()) < 60_000);
    assertEquals(0, LiveUpdatesBridge.takeQueuedActions().length);
  }

  /** Moves the time of every queued press {@code millis} into the past. */
  private void agePendingPresses(long millis) throws Exception {
    org.json.JSONArray pending =
        new org.json.JSONArray(LiveUpdatesStore.content(app, "pendingActions"));
    for (int i = 0; i < pending.length(); i++) {
      JSONObject p = pending.getJSONObject(i);
      p.put("at", p.getLong("at") - millis);
    }
    LiveUpdatesStore.putContent(app, "pendingActions", pending.toString());
  }

  @Test
  public void openAppPressWaitsForTheAppNotTheBackgroundHandler() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"actions\":[{\"id\":\"track\",\"title\":\"Track\",\"opensApp\":true}]}");
    Intent press = shadowOf(shown(id).actions[0].actionIntent).getSavedIntent();
    LiveUpdatesBridge.handleIntent(new Intent(press), false);
    org.robolectric.shadows.ShadowLooper.idleMainLooper(11, java.util.concurrent.TimeUnit.SECONDS);
    // Never for the background handler, however long it waits.
    assertEquals(0, LiveUpdatesBridge.takeQueuedActions().length);
    assertFalse(LiveUpdatesBridge.hasQueuedBackgroundActions());
    // Reported once it has waited long enough. The press time is the wall
    // clock, which the looper does not move: make the press older instead.
    assertEquals(0, LiveUpdatesBridge.waitingOpenAppPresses(app));
    agePendingPresses(LiveUpdatesBridge.OPEN_APP_PRESS_WAIT_MS + 1000);
    assertEquals(1, LiveUpdatesBridge.waitingOpenAppPresses(app));
    assertEquals(1, json(LiveUpdatesBridge.diagnosticsJson("x")).optInt("waitingOpenAppPresses"));
    // However late the app listens, it gets it.
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(p -> got.add(summary(p)), 1, null, NO_IDS);
    assertEquals(Arrays.asList(id + ":track"), got);
    assertEquals(0, LiveUpdatesBridge.waitingOpenAppPresses(app));
  }

  @Test
  public void onlyTheLatestOpenAppPressesOfAnUpdateWait() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"actions\":[{\"id\":\"track\",\"title\":\"Track\",\"opensApp\":true}]}");
    Intent press = shadowOf(shown(id).actions[0].actionIntent).getSavedIntent();
    for (int i = 0; i < 7; i++) LiveUpdatesBridge.handleIntent(new Intent(press), false);
    LiveUpdatesBridge.emitAction(app, id, "cancel"); // not one that opens the app
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(p -> got.add(summary(p)), 1, null, NO_IDS);
    assertEquals(6, got.size());
    assertEquals(5, java.util.Collections.frequency(got, id + ":track"));
  }

  @Test
  public void openAppPressesGoWhenTheirUpdateIsRemoved() throws Exception {
    String a =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"actions\":[{\"id\":\"track\",\"title\":\"Track\",\"opensApp\":true}]}");
    String b =
        LiveUpdatesBridge.start(
            "{\"title\":\"B\",\"actions\":[{\"id\":\"track\",\"title\":\"Track\",\"opensApp\":true}]}");
    LiveUpdatesBridge.handleIntent(
        new Intent(shadowOf(shown(a).actions[0].actionIntent).getSavedIntent()), false);
    LiveUpdatesBridge.handleIntent(
        new Intent(shadowOf(shown(b).actions[0].actionIntent).getSavedIntent()), false);
    LiveUpdatesBridge.emitAction(app, a, "cancel");
    // Removed at once by the app: its presses that open the app go.
    LiveUpdatesBridge.end(a, null, 0);
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(p -> got.add(summary(p)), 1, new String[] {"none"}, NO_IDS);
    LiveUpdatesBridge.unobserveActions(1);
    assertEquals(Arrays.asList(a + ":cancel"), summaries(LiveUpdatesBridge.takeQueuedActions()));
    // endAll: every update's.
    LiveUpdatesBridge.endAll(false);
    LiveUpdatesBridge.observeActions(p -> got.add(summary(p)), 1, null, NO_IDS);
    assertTrue(got.isEmpty());
  }

  @Test
  public void aSwipedUpdateDropsItsOpenAppPresses() throws Exception {
    LiveUpdatesBridge.startOrUpdate(
        "order-o",
        "{\"title\":\"A\",\"actions\":[{\"id\":\"track\",\"title\":\"Track\",\"opensApp\":true}]}");
    LiveUpdatesBridge.handleIntent(
        new Intent(shadowOf(shown("order-o").actions[0].actionIntent).getSavedIntent()), false);
    Intent delete = shadowOf(shown("order-o").deleteIntent).getSavedIntent();
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + "order-o", LiveUpdatesBridge.NOTIFICATION_ID);
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(got::add, 1, null, NO_IDS);
    assertTrue(got.isEmpty());
  }

  @Test
  public void forgedOpenAppPressesAreIgnored() {
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(p -> got.add(summary(p)), 1, null, NO_IDS);
    LiveUpdatesBridge.handleIntent(
        new Intent()
            .putExtra(LiveUpdatesBridge.EXTRA_TOKEN, "guess")
            .putExtra("com.ttechapp.live_updates.ACTION_ID", "cancel")
            .putExtra("com.ttechapp.live_updates.UPDATE_ID", "u1"),
        false);
    assertTrue(got.isEmpty());
  }

  @Test
  public void requeuedPressesKeepTheirOrder() {
    LiveUpdatesBridge.emitAction(app, "u", "second");
    LiveUpdatesBridge.requeueActions(new String[] {press("u", "first")});
    assertEquals(
        Arrays.asList("u:first", "u:second"), summaries(LiveUpdatesBridge.takeQueuedActions()));
  }

  @Test
  public void pressesHandedBackOneAtATimeKeepTheirOrder() {
    // A busy listener hands back each press as it comes.
    LiveUpdatesBridge.emitAction(app, "u", "later");
    LiveUpdatesBridge.requeueActions(new String[] {pressAt("u", "second", 2)});
    LiveUpdatesBridge.requeueActions(new String[] {pressAt("u", "third", 3)});
    LiveUpdatesBridge.requeueActions(new String[] {pressAt("u", "first", 1)});
    assertEquals(
        Arrays.asList("u:first", "u:second", "u:third", "u:later"),
        summaries(LiveUpdatesBridge.takeQueuedActions()));
  }

  /** When the tests started, less a minute. */
  private static final long PRESS_BASE = System.currentTimeMillis() - 60_000;

  /** A press made {@code at} ms after {@link #PRESS_BASE}. */
  private static String pressAt(String update, String action, long at) {
    long time = PRESS_BASE + at;
    return "{\"id\":\"" + update + action + "\",\"update\":\"" + update + "\",\"action\":\""
        + action + "\",\"at\":" + time + ",\"openApp\":false}";
  }

  @Test
  public void pressesStoredByEarlierVersionsAreStillRun() {
    LiveUpdatesStore.putContent(
        app, "pendingActions", "[[\"u\",\"old\"],\"junk\",[\"x\"]]");
    String[] taken = LiveUpdatesBridge.takeQueuedActions();
    assertEquals(Arrays.asList("u:old"), summaries(taken));
    JSONObject press = json(taken[0]);
    assertFalse(press.optBoolean("openApp"));
    assertFalse(press.optString("id").isEmpty());
  }

  @Test
  public void regularNotificationsShowTheDetailAsASecondLine() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Order\",\"body\":\"On the way\",\"progress\":0.5,"
                + "\"androidMode\":\"classic\",\"journey\":{\"from\":\"Shop\",\"to\":\"Home\"}}");
    Notification n = shown(id);
    // Not in the header, where it would be cut off.
    assertEquals(null, n.extras.getCharSequence(Notification.EXTRA_SUB_TEXT));
    // Collapsed, one line with every part; expanded, a line each.
    assertEquals(
        "On the way \u00b7 Shop \u2192 Home",
        n.extras.getCharSequence(Notification.EXTRA_TEXT).toString());
    assertEquals(
        "On the way\nShop \u2192 Home",
        n.extras.getCharSequence(Notification.EXTRA_BIG_TEXT).toString());
    assertEquals(50, n.extras.getInt(Notification.EXTRA_PROGRESS));
  }

  @Test
  public void liveUpdatesShowTheDetailBelowTheTitle() throws Exception {
    // Android 16+ (not classic): the detail follows the body in the text,
    // below the title as on iOS; the expanded notification wraps it.
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"Trip\",\"body\":\"On time\",\"journey\":{\"from\":\"A\",\"to\":\"B\"}}");
    Notification n = shown(id);
    assertEquals("On time \u00b7 A \u2192 B", text(n, Notification.EXTRA_TEXT));
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
    assertEquals(
        "android.app.Notification$BigTextStyle", n.extras.getString(Notification.EXTRA_TEMPLATE));
    assertEquals("On time \u00b7 A \u2192 B", text(n, Notification.EXTRA_BIG_TEXT));
    // The body alone wraps too.
    n = shown(LiveUpdatesBridge.start("{\"title\":\"Trip\",\"body\":\"On time\"}"));
    assertEquals(
        "android.app.Notification$BigTextStyle", n.extras.getString(Notification.EXTRA_TEMPLATE));
    assertEquals("On time", text(n, Notification.EXTRA_BIG_TEXT));
    // No text: no style.
    n = shown(LiveUpdatesBridge.start("{\"title\":\"Trip\"}"));
    assertEquals(null, n.extras.getString(Notification.EXTRA_TEMPLATE));
    // With a progress bar (ProgressStyle) the text is one line.
    n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Trip\",\"body\":\"On time\",\"progress\":0.5,"
                    + "\"steps\":{\"labels\":[\"A\",\"B\",\"C\"],\"current\":1}}"));
    assertEquals(
        "android.app.Notification$ProgressStyle", n.extras.getString(Notification.EXTRA_TEMPLATE));
    assertEquals("On time \u00b7 2/3 B", text(n, Notification.EXTRA_TEXT));
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
  }

  @Test
  public void theSeparatorJoinsTheParts() throws Exception {
    String parts =
        "\"title\":\"Trip\",\"body\":\"On time\",\"caption\":\"Order #1234\","
            + "\"steps\":{\"labels\":[\"A\",\"B\",\"C\"],\"current\":1},"
            + "\"journey\":{\"from\":\"A\",\"to\":\"B\"}";
    Notification n = shown(LiveUpdatesBridge.start("{" + parts + ",\"androidSeparator\":\" | \"}"));
    assertEquals("On time | Order #1234 | 2/3 B | A \u2192 B", text(n, Notification.EXTRA_TEXT));
    // Classic: one line each, the detail joined by the separator.
    n =
        shown(
            LiveUpdatesBridge.start(
                "{" + parts + ",\"androidSeparator\":\" | \",\"androidMode\":\"classic\"}"));
    assertEquals(
        "On time\nOrder #1234\n2/3 B | A \u2192 B", text(n, Notification.EXTRA_BIG_TEXT));
    // Empty, too long or not a string: the default.
    for (String bad : new String[] {"\"\"", "\"" + "-----------" + "\"", "3", "null"}) {
      n = shown(LiveUpdatesBridge.start("{" + parts + ",\"androidSeparator\":" + bad + "}"));
      assertEquals(
          bad,
          "On time \u00b7 Order #1234 \u00b7 2/3 B \u00b7 A \u2192 B",
          text(n, Notification.EXTRA_TEXT));
    }
    // The public version (lock screen) keeps it for the paused time.
    n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Run\",\"body\":\"Secret\",\"timerPaused\":60,"
                    + "\"androidSeparator\":\" | \","
                    + "\"publicContent\":{\"title\":\"Run\",\"body\":\"Paused\"}}"));
    assertEquals("Secret | 01:00", text(n, Notification.EXTRA_TEXT));
    assertEquals("Paused | 01:00", text(n.publicVersion, Notification.EXTRA_TEXT));
  }

  private static String text(Notification n, String key) {
    CharSequence s = n.extras.getCharSequence(key);
    return s == null ? null : s.toString();
  }

  @Test
  public void liveUpdatesShowTheCaptionAfterTheBody() throws Exception {
    // Android 16+ (liveUpdate, ongoing) shows the sub text above the text:
    // the caption and the detail follow the body in the text (below the
    // body, as on iOS).
    Notification n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Trip\",\"body\":\"On time\",\"caption\":\"Order #1234\","
                    + "\"journey\":{\"from\":\"A\",\"to\":\"B\"}}"));
    assertEquals("On time \u00b7 Order #1234 \u00b7 A \u2192 B", text(n, Notification.EXTRA_TEXT));
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
    // The same with a progress bar (ProgressStyle) and without a detail.
    n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Trip\",\"body\":\"On time\",\"caption\":\"Order #1234\","
                    + "\"progress\":0.5}"));
    assertEquals("On time \u00b7 Order #1234", text(n, Notification.EXTRA_TEXT));
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
    // Without a body the caption is the text.
    n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Trip\",\"caption\":\"Order #1234\",\"progress\":0.5,"
                    + "\"androidMode\":\"ongoing\",\"journey\":{\"from\":\"A\",\"to\":\"B\"}}"));
    assertEquals("Order #1234 \u00b7 A \u2192 B", text(n, Notification.EXTRA_TEXT));
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
    // The caption alone is the text, without a sub text.
    n = shown(LiveUpdatesBridge.start("{\"title\":\"Trip\",\"caption\":\"Order #1234\"}"));
    assertEquals("Order #1234", text(n, Notification.EXTRA_TEXT));
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
    // An empty caption is no caption.
    n = shown(LiveUpdatesBridge.start("{\"title\":\"Trip\",\"body\":\"B\",\"caption\":\"\"}"));
    assertEquals("B", text(n, Notification.EXTRA_TEXT));
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
    // An empty body is no body.
    n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Trip\",\"body\":\"\",\"caption\":\"Order #1234\"}"));
    assertEquals("Order #1234", text(n, Notification.EXTRA_TEXT));
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
    // A long caption is cut as the detail text is.
    String longCaption = new String(new char[200]).replace('\0', 'x');
    n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Trip\",\"body\":\"B\",\"caption\":\"" + longCaption + "\"}"));
    assertTrue(text(n, Notification.EXTRA_TEXT).length() <= "B \u00b7 ".length() + 81);
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
    // A caption that is not a string (from a remote payload) is left out.
    n =
        shown(
            LiveUpdatesBridge.start("{\"title\":\"Trip\",\"body\":\"B\",\"caption\":{\"a\":1}}"));
    assertEquals("B", text(n, Notification.EXTRA_TEXT));
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
  }

  @Test
  @Config(sdk = 37)
  public void metricStyleKeepsTheCaptionAsTheSubText() throws Exception {
    // MetricStyle shows no content text, so the caption is the sub text.
    Notification n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Trip\",\"body\":\"On time\",\"caption\":\"Order #1234\","
                    + "\"metrics\":[{\"label\":\"Stops\",\"type\":\"integer\",\"value\":3}]}"));
    assertEquals(
        "android.app.Notification$MetricStyle", n.extras.getString(Notification.EXTRA_TEMPLATE));
    assertEquals("On time", text(n, Notification.EXTRA_TEXT));
    assertEquals("Order #1234", text(n, Notification.EXTRA_SUB_TEXT));
    // Without a body too, where the caption would otherwise be the hidden
    // content text; the steps follow it.
    n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Trip\",\"caption\":\"Order #1234\","
                    + "\"steps\":{\"labels\":[\"A\",\"B\",\"C\"],\"current\":1},"
                    + "\"metrics\":[{\"label\":\"Stops\",\"type\":\"integer\",\"value\":3}]}"));
    assertEquals(
        "android.app.Notification$MetricStyle", n.extras.getString(Notification.EXTRA_TEMPLATE));
    assertEquals("Order #1234 \u00b7 2/3 B", text(n, Notification.EXTRA_SUB_TEXT));
    assertEquals("Order #1234", text(n, Notification.EXTRA_TEXT));
    // The separator applies there too.
    n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Trip\",\"caption\":\"Order #1234\",\"androidSeparator\":\" | \","
                    + "\"steps\":{\"labels\":[\"A\",\"B\",\"C\"],\"current\":1},"
                    + "\"metrics\":[{\"label\":\"Stops\",\"type\":\"integer\",\"value\":3}]}"));
    assertEquals("Order #1234 | 2/3 B", text(n, Notification.EXTRA_SUB_TEXT));
    // Without valid metrics (no MetricStyle), the caption follows the body.
    n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Trip\",\"body\":\"On time\",\"caption\":\"Order #1234\","
                    + "\"progress\":0.5,"
                    + "\"metrics\":[{\"label\":\"x\",\"type\":\"unknown\",\"value\":1}]}"));
    assertEquals(
        "android.app.Notification$ProgressStyle", n.extras.getString(Notification.EXTRA_TEMPLATE));
    assertEquals("On time \u00b7 Order #1234", text(n, Notification.EXTRA_TEXT));
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
  }

  @Test
  public void regularNotificationsShowTheCaptionAsAnotherLine() throws Exception {
    Notification n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Order\",\"body\":\"On the way\",\"caption\":\"Order #1234\","
                    + "\"androidMode\":\"classic\",\"journey\":{\"from\":\"Shop\",\"to\":\"Home\"}}"));
    assertEquals(null, text(n, Notification.EXTRA_SUB_TEXT));
    assertEquals(
        "On the way \u00b7 Order #1234 \u00b7 Shop \u2192 Home", text(n, Notification.EXTRA_TEXT));
    assertEquals(
        "On the way\nOrder #1234\nShop \u2192 Home", text(n, Notification.EXTRA_BIG_TEXT));
    // Body and caption: two lines.
    n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Order\",\"body\":\"On the way\",\"caption\":\"Order #1234\","
                    + "\"androidMode\":\"classic\"}"));
    assertEquals("On the way\nOrder #1234", text(n, Notification.EXTRA_BIG_TEXT));
    // Caption alone: the text, no big text.
    n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Order\",\"caption\":\"Order #1234\",\"androidMode\":\"classic\"}"));
    assertEquals("Order #1234", text(n, Notification.EXTRA_TEXT));
    assertEquals(null, text(n, Notification.EXTRA_BIG_TEXT));
  }

  @Test
  public void theCaptionIsNotInThePublicVersion() throws Exception {
    Notification n =
        shown(
            LiveUpdatesBridge.start(
                "{\"title\":\"Order\",\"caption\":\"Order #1234\","
                    + "\"publicContent\":{\"title\":\"Delivery\"}}"));
    assertEquals("Order #1234", text(n, Notification.EXTRA_TEXT));
    Notification p = n.publicVersion;
    assertEquals("Delivery", p.extras.getString(Notification.EXTRA_TITLE));
    assertEquals(null, text(p, Notification.EXTRA_TEXT));
    assertEquals(null, text(p, Notification.EXTRA_SUB_TEXT));
  }

  /** Shows {@code id} as the system would after deciding on promotion. */
  private void showWithFlags(String id, int flags) {
    Notification n =
        new Notification.Builder(app, "live_updates")
            .setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentTitle("Order")
            .build();
    n.flags |= flags;
    manager.notify(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID, n);
  }

  @Test
  public void isPromotedReadsThePromotedFlag() {
    showWithFlags("promoted", Notification.FLAG_ONGOING_EVENT | Notification.FLAG_PROMOTED_ONGOING);
    assertTrue(LiveUpdatesBridge.isPromoted("promoted"));
  }

  @Test
  public void isPromotedIsFalseWithoutTheFlag() throws Exception {
    showWithFlags("demoted", Notification.FLAG_ONGOING_EVENT);
    assertFalse(LiveUpdatesBridge.isPromoted("demoted"));
    // Requesting promotion is not being promoted.
    assertFalse(LiveUpdatesBridge.isPromoted(LiveUpdatesBridge.start("{\"title\":\"Order\"}")));
  }

  @Test
  public void isPromotedIsFalseRightAfterEnd() throws Exception {
    showWithFlags("ended", Notification.FLAG_ONGOING_EVENT | Notification.FLAG_PROMOTED_ONGOING);
    LiveUpdatesBridge.end("ended", null, 0);
    // The system may still list the notification for a moment.
    showWithFlags("ended", Notification.FLAG_ONGOING_EVENT | Notification.FLAG_PROMOTED_ONGOING);
    assertFalse(LiveUpdatesBridge.isPromoted("ended"));
  }

  @Test
  public void isPromotedIsFalseForAnUnknownId() {
    showWithFlags("other", Notification.FLAG_PROMOTED_ONGOING);
    assertFalse(LiveUpdatesBridge.isPromoted("missing"));
  }

  @Test
  public void remotePayloadsWithoutTitleAreWarnedAbout() throws Exception {
    org.robolectric.shadows.ShadowLog.clear();
    assertTrue(remote("start", "untitled", "{}"));
    // Android promotes a title of only spaces.
    assertTrue(remote("start", "spaces", "{\"title\":\"  \"}"));
    assertTrue(remote("start", "titled", "{\"title\":\"Order\"}"));
    assertTrue(remote("start", "plain", "{\"title\":\"\",\"androidMode\":\"ongoing\"}"));
    long warnings =
        org.robolectric.shadows.ShadowLog.getLogsForTag("live_updates").stream()
            .filter(l -> l.msg.startsWith("title is empty"))
            .count();
    assertEquals(1, warnings);
    // Still posted.
    assertNotNull(shown("untitled"));
  }

  /** {@code "<update>:<action>"} of the presses the background handler took and not finished. */
  private List<String> inFlight() throws Exception {
    String inFlightJson = LiveUpdatesStore.content(app, "actionsInFlight");
    org.json.JSONArray all =
        inFlightJson == null ? new org.json.JSONArray() : new org.json.JSONArray(inFlightJson);
    List<String> out = new ArrayList<>();
    for (int i = 0; i < all.length(); i++) out.add(summary(all.getJSONObject(i).toString()));
    return out;
  }

  private static String idOf(String press) {
    return json(press).optString("id");
  }

  @Test
  public void theBackgroundHandlerTakesOnePressAtATime() throws Exception {
    LiveUpdatesBridge.emitAction(app, "u", "first");
    LiveUpdatesBridge.emitAction(app, "u", "second");
    String first = LiveUpdatesBridge.takeQueuedAction();
    assertEquals("u:first", summary(first));
    // Kept until the handler finished it.
    assertEquals(Arrays.asList("u:first"), inFlight());
    LiveUpdatesBridge.queuedActionHandled(idOf(first));
    assertTrue(inFlight().isEmpty());
    String second = LiveUpdatesBridge.takeQueuedAction();
    assertEquals("u:second", summary(second));
    LiveUpdatesBridge.queuedActionHandled(idOf(second));
    assertNull(LiveUpdatesBridge.takeQueuedAction());
  }

  @Test
  public void aPressTakenBeforeComesAfterPressesNeverTaken() throws Exception {
    LiveUpdatesBridge.emitAction(app, "u", "slow");
    String slow = LiveUpdatesBridge.takeQueuedAction();
    // Its run timed out: queued again (alone, so first), before a press made later.
    LiveUpdatesBridge.requeueActionsInFlight();
    LiveUpdatesBridge.emitAction(app, "u", "next");
    // A handler that times out on it again does not hold up the new press.
    assertEquals("u:next", summary(LiveUpdatesBridge.takeQueuedAction()));
    String again = LiveUpdatesBridge.takeQueuedAction();
    assertEquals(idOf(slow), idOf(again));
    assertEquals(2, json(again).optInt("attempts"));
  }

  @Test
  public void onlyPressesNeverTakenCountAsUntaken() throws Exception {
    LiveUpdatesBridge.emitAction(app, "u", "taken");
    String taken = LiveUpdatesBridge.takeQueuedAction();
    LiveUpdatesBridge.requeueActionsInFlight();
    LiveUpdatesBridge.emitAction(app, "u", "new");
    java.util.Set<String> untaken = LiveUpdatesBridge.untakenBackgroundActionIds();
    assertEquals(1, untaken.size());
    assertFalse(untaken.contains(idOf(taken)));
    assertTrue(LiveUpdatesBridge.hasUntakenBackgroundActions());
  }

  @Test
  public void pressesOfAPausedListenerWaitForItAndNotForTheBackgroundHandler() {
    List<String> got = new ArrayList<>();
    // An await-for loop over onAction, busy with a press: it takes none and holds all.
    LiveUpdatesBridge.observeActions(p -> got.add(summary(p)), 1, NO_IDS, null);
    LiveUpdatesBridge.emitAction(app, "u", "first");
    assertTrue(got.isEmpty());
    assertFalse(LiveUpdatesBridge.hasQueuedBackgroundActions());
    assertNull(LiveUpdatesBridge.takeQueuedAction());
    // The loop resumes: it gets the press, in order with a later one.
    LiveUpdatesBridge.setActionFilter(1, null, NO_IDS);
    LiveUpdatesBridge.emitAction(app, "u", "second");
    assertEquals(Arrays.asList("u:first", "u:second"), got);
  }

  @Test
  public void aPausedPerUpdateListenerHoldsOnlyItsUpdate() {
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(p -> got.add(summary(p)), 1, NO_IDS, new String[] {"a"});
    LiveUpdatesBridge.emitAction(app, "a", "x");
    LiveUpdatesBridge.emitAction(app, "b", "y");
    assertTrue(got.isEmpty());
    assertEquals(Arrays.asList("b:y"), summaries(LiveUpdatesBridge.takeQueuedActions()));
    LiveUpdatesBridge.setActionFilter(1, new String[] {"a"}, NO_IDS);
    assertEquals(Arrays.asList("a:x"), got);
  }

  @Test
  public void heldPressesGoToTheBackgroundHandlerOnceTheListenerStops() {
    LiveUpdatesBridge.observeActions(p -> {}, 1, NO_IDS, null);
    LiveUpdatesBridge.emitAction(app, "u", "x");
    assertFalse(LiveUpdatesBridge.hasQueuedBackgroundActions());
    LiveUpdatesBridge.unobserveActions(1);
    assertTrue(LiveUpdatesBridge.hasQueuedBackgroundActions());
    assertEquals(Arrays.asList("u:x"), summaries(LiveUpdatesBridge.takeQueuedActions()));
  }

  @Test
  public void pressesARunDidNotFinishAreQueuedAgain() throws Exception {
    LiveUpdatesBridge.emitAction(app, "u", "slow");
    String slow = LiveUpdatesBridge.takeQueuedAction();
    LiveUpdatesBridge.emitAction(app, "u", "next");
    // The run timed out before the handler finished: queued again with the
    // same id, so the app can tell it came before, after the presses queued
    // since, so that a handler that keeps running too long does not hold
    // them up.
    LiveUpdatesBridge.requeueActionsInFlight();
    assertTrue(inFlight().isEmpty());
    String next = LiveUpdatesBridge.takeQueuedAction();
    assertEquals("u:next", summary(next));
    LiveUpdatesBridge.queuedActionHandled(idOf(next));
    assertEquals(idOf(slow), idOf(LiveUpdatesBridge.takeQueuedAction()));
    // At most MAX_PRESS_ATTEMPTS runs; then it is dropped.
    for (int i = 2; i < LiveUpdatesBridge.MAX_PRESS_ATTEMPTS; i++) {
      LiveUpdatesBridge.requeueActionsInFlight();
      assertEquals(idOf(slow), idOf(LiveUpdatesBridge.takeQueuedAction()));
    }
    LiveUpdatesBridge.requeueActionsInFlight();
    assertNull(LiveUpdatesBridge.takeQueuedAction());
  }

  @Test
  public void aTimedOutRunStartsAnotherOnlyForPressesItNeverTook() throws Exception {
    LiveUpdatesBridge.emitAction(app, "u", "slow");
    LiveUpdatesBridge.takeQueuedAction();
    LiveUpdatesBridge.requeueActionsInFlight();
    // Queued again, but taken once: it waits for the next run.
    assertTrue(LiveUpdatesBridge.hasQueuedBackgroundActions());
    assertFalse(LiveUpdatesBridge.hasUntakenBackgroundActions());
    LiveUpdatesBridge.emitAction(app, "u", "new");
    assertTrue(LiveUpdatesBridge.hasUntakenBackgroundActions());
  }

  @Test
  public void aPressARunDidNotFinishGoesToTheAppListener() throws Exception {
    LiveUpdatesBridge.emitAction(app, "u", "slow");
    String slow = LiveUpdatesBridge.takeQueuedAction();
    // The app came to the foreground and listens while the run times out.
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(got::add, 1, null, NO_IDS);
    assertTrue(got.isEmpty());
    LiveUpdatesBridge.requeueActionsInFlight();
    assertEquals(1, got.size());
    assertEquals(idOf(slow), idOf(got.get(0)));
    assertFalse(LiveUpdatesBridge.hasQueuedBackgroundActions());
  }

  @Test
  public void aPressHandledAfterItsRunStoppedDoesNotComeAgain() throws Exception {
    LiveUpdatesBridge.emitAction(app, "u", "late");
    String late = LiveUpdatesBridge.takeQueuedAction();
    LiveUpdatesBridge.requeueActionsInFlight();
    // The handler still finished it.
    LiveUpdatesBridge.queuedActionHandled(idOf(late));
    assertNull(LiveUpdatesBridge.takeQueuedAction());
  }

  @Test
  public void pressesAnEndedProcessDidNotFinishAreQueuedAgain() throws Exception {
    LiveUpdatesBridge.emitAction(app, "u", "cut");
    String cut = LiveUpdatesBridge.takeQueuedAction();
    LiveUpdatesBridge.emitAction(app, "u", "later");
    // The process ends while the handler runs; the next process finds the
    // press it took still unfinished and queues it again, after the others.
    LiveUpdatesBridge.forgetInFlightRecoveryForTests();
    String later = LiveUpdatesBridge.takeQueuedAction();
    assertEquals("u:later", summary(later));
    LiveUpdatesBridge.queuedActionHandled(idOf(later));
    String again = LiveUpdatesBridge.takeQueuedAction();
    assertEquals(idOf(cut), idOf(again));
    LiveUpdatesBridge.queuedActionHandled(idOf(again));
    assertNull(LiveUpdatesBridge.takeQueuedAction());
  }

  @Test
  public void aRestoredActivityDoesNotDeliverItsLaunchTapAgain() throws Exception {
    String id = LiveUpdatesBridge.startOrUpdate("order-r", "{\"title\":\"A\",\"route\":\"/r\"}");
    Intent launch = tapIntentOf(id);
    // The process ended in the background; the system creates the activity
    // again with the intent that first started it, and its saved state.
    LiveUpdatesBridge.activityAttached(1);
    LiveUpdatesBridge.launchIntent(launch);
    LiveUpdatesBridge.launchIntentDecided(true);
    assertNull(LiveUpdatesBridge.launchTap(1));
    List<String> taps = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(taps::add, 1);
    assertTrue(taps.isEmpty());
    // Its data URI still does not reach Flutter as a deep link.
    assertNull(launch.getData());
  }

  @Test
  public void aRestoredActivityDoesNotQueueItsOpenAppPressAgain() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"actions\":[{\"id\":\"track\",\"title\":\"Track\",\"opensApp\":true}]}");
    Intent press = new Intent(shadowOf(shown(id).actions[0].actionIntent).getSavedIntent());
    LiveUpdatesBridge.activityAttached(1);
    LiveUpdatesBridge.launchIntent(press);
    LiveUpdatesBridge.launchIntentDecided(true);
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(got::add, 1, null, NO_IDS);
    assertTrue(got.isEmpty());
  }

  @Test
  public void aNewActivityDeliversItsLaunchIntentOnce() throws Exception {
    String id = LiveUpdatesBridge.startOrUpdate("order-n", "{\"title\":\"A\",\"route\":\"/n\"}");
    LiveUpdatesBridge.activityAttached(1);
    LiveUpdatesBridge.launchIntent(tapIntentOf(id));
    LiveUpdatesBridge.launchIntentDecided(false);
    // A second decision (the fallback, when no saved state came) changes
    // nothing.
    LiveUpdatesBridge.launchIntentDecided(false);
    assertEquals("order-n|order-n|/n", tapOf(LiveUpdatesBridge.launchTap(1)));
    List<String> taps = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(taps::add, 1);
    assertTrue(taps.isEmpty());
  }

  @Test
  public void aLaunchTapReadBeforeTheFirstActivityGoesToListeners() throws Exception {
    String id = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    // An engine started before the activity (as when adding Flutter to an
    // existing app) read the launch tap already.
    assertNull(LiveUpdatesBridge.launchTap(1));
    LiveUpdatesBridge.activityAttached(1);
    LiveUpdatesBridge.handleIntent(tapIntentOf(id), true);
    assertNull(LiveUpdatesBridge.launchTap(1));
    List<String> taps = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(taps::add, 1);
    assertEquals(Arrays.asList(id + "|-|-"), tapsOf(taps));
  }

  @Test
  public void aLaunchTapReadByTwoEnginesBeforeTheActivityGoesToListeners() throws Exception {
    String id = LiveUpdatesBridge.startOrUpdate("order-m", "{\"title\":\"A\",\"route\":\"/m\"}");
    // Two engines ran before the activity (Flutter added to an existing app)
    // and both read the launch tap; the first one attaches to the activity.
    assertNull(LiveUpdatesBridge.launchTap(1));
    assertNull(LiveUpdatesBridge.launchTap(2));
    LiveUpdatesBridge.activityAttached(1);
    LiveUpdatesBridge.handleIntent(tapIntentOf(id), true);
    assertNull(LiveUpdatesBridge.launchTap(1));
    List<String> taps = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(taps::add, 1);
    assertEquals(Arrays.asList("order-m|order-m|/m"), tapsOf(taps));
  }

  @Test
  public void aLaunchTapReadByAnotherEngineBeforeTheActivityStaysTheLaunchTap() throws Exception {
    String id = LiveUpdatesBridge.startOrUpdate("order-o", "{\"title\":\"A\",\"route\":\"/o\"}");
    // The background action handler's engine and another engine read it
    // before the activity existed; the activity's engine did not.
    LiveUpdatesBridge.engineAttached(app, 5, true);
    assertNull(LiveUpdatesBridge.launchTap(5));
    assertNull(LiveUpdatesBridge.launchTap(2));
    LiveUpdatesBridge.activityAttached(1);
    LiveUpdatesBridge.handleIntent(tapIntentOf(id), true);
    assertEquals("order-o|order-o|/o", tapOf(LiveUpdatesBridge.launchTap(1)));
  }

  @Test
  public void aRemoteAndroidAlertFalseStaysSilent() throws Exception {
    // How servers kept Android quiet before 0.8.0.
    String alert = "\"alert\":{\"title\":\"t\",\"body\":\"b\"}";
    assertTrue(remote("start", "quiet", "{\"title\":\"A\"," + alert + ",\"androidAlert\":false}"));
    assertTrue((shown("quiet").flags & Notification.FLAG_ONLY_ALERT_ONCE) != 0);
    assertTrue(remote("start", "later", "{\"title\":\"A\"}"));
    assertTrue(remote("update", "later", "{\"title\":\"B\"," + alert + ",\"androidAlert\":false}"));
    assertTrue((shown("later").flags & Notification.FLAG_ONLY_ALERT_ONCE) != 0);
    // Any value that is not true kept it quiet then, too.
    assertTrue(
        remote("start", "quiet-text", "{\"title\":\"A\"," + alert + ",\"androidAlert\":\"false\"}"));
    assertTrue((shown("quiet-text").flags & Notification.FLAG_ONLY_ALERT_ONCE) != 0);
    assertTrue(
        remote("start", "quiet-null", "{\"title\":\"A\"," + alert + ",\"androidAlert\":null}"));
    assertTrue((shown("quiet-null").flags & Notification.FLAG_ONLY_ALERT_ONCE) != 0);
    // Without it, or with true, the alert sounds.
    assertTrue(remote("start", "loud", "{\"title\":\"A\"," + alert + ",\"androidAlert\":true}"));
    assertEquals(0, shown("loud").flags & Notification.FLAG_ONLY_ALERT_ONCE);
  }

  @Test
  public void aKeptStartOfAnUpdateThatEndedIsNotGiven() throws Exception {
    // Started and ended before anything listened.
    String a = LiveUpdatesBridge.startOrUpdate("order-1", "{\"title\":\"A\"}");
    LiveUpdatesBridge.end(a, null, 0);
    String b = LiveUpdatesBridge.start("{\"title\":\"B\"}");
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    assertEquals(Arrays.asList("started:" + b), events);
    // The key starts again: reported.
    LiveUpdatesBridge.startOrUpdate("order-1", "{\"title\":\"Again\"}");
    assertEquals(Arrays.asList("started:" + b, "started:order-1"), events);
  }

  @Test
  public void aKeptStartOfAnUpdateTheUserDismissedIsNotGiven() throws Exception {
    String id = LiveUpdatesBridge.startOrUpdate("order-2", "{\"title\":\"A\"}");
    Intent delete = shadowOf(shown(id).deleteIntent).getSavedIntent();
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    List<String> events = new ArrayList<>();
    LiveUpdatesBridge.observeEvents(events::add, 1);
    assertTrue(events.isEmpty());
  }

  @Test
  public void aBackgroundEngineDoesNotTakeOverPresses() {
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(p -> got.add(summary(p)), 1, null, NO_IDS);
    // Code shared with the app listens inside the background action handler.
    LiveUpdatesBridge.markBackgroundEngine(2);
    List<String> background = new ArrayList<>();
    LiveUpdatesBridge.observeActions(p -> background.add(summary(p)), 2, null, NO_IDS);
    LiveUpdatesBridge.setActionFilter(2, new String[] {"none"}, NO_IDS);
    LiveUpdatesBridge.unobserveActions(2);
    LiveUpdatesBridge.emitAction(app, "u1", "a");
    LiveUpdatesBridge.engineDetached(2);
    LiveUpdatesBridge.emitAction(app, "u1", "b");
    assertEquals(Arrays.asList("u1:a", "u1:b"), got);
    assertTrue(background.isEmpty());
    assertEquals(0, LiveUpdatesBridge.takeQueuedActions().length);
  }

  @Test
  public void aTimeoutIsToldFromASwipeByTheTimeSincePosting() {
    long slack = LiveUpdatesDismissReceiver.DEADLINE_SLACK_MS;
    // Posted with a 60 s timeout at wall time 1,000,000 and elapsed time
    // 50,000; the device clock is then set back an hour.
    long wall = 1_060_000;
    long elapsed = 110_000;
    assertTrue(
        LiveUpdatesDismissReceiver.isTimeout(wall, elapsed, wall - 3_600_000, elapsed));
    // Set forward an hour: a swipe after 10 s is still a swipe.
    assertFalse(
        LiveUpdatesDismissReceiver.isTimeout(wall, elapsed, wall + 3_600_000, 60_000));
    // Within the slack of the deadline.
    assertTrue(LiveUpdatesDismissReceiver.isTimeout(wall, elapsed, 0, elapsed - slack));
    assertFalse(LiveUpdatesDismissReceiver.isTimeout(wall, elapsed, 0, elapsed - slack - 1));
    // Posted by an earlier version (no elapsed time): the wall clock.
    assertTrue(LiveUpdatesDismissReceiver.isTimeout(wall, 0, wall, 0));
    assertFalse(LiveUpdatesDismissReceiver.isTimeout(wall, 0, wall - slack - 1, 0));
    // No timeout.
    assertFalse(LiveUpdatesDismissReceiver.isTimeout(0, 0, wall, elapsed));
  }

  @Test
  public void theDeleteIntentHasTheDeadlineInTimeSinceBoot() throws Exception {
    LiveUpdatesBridge.startOrUpdate("order-e", "{\"title\":\"A\",\"timeoutAfterMillis\":60000}");
    Intent delete = shadowOf(shown("order-e").deleteIntent).getSavedIntent();
    long elapsed = delete.getLongExtra("com.ttechapp.live_updates.ELAPSED_DEADLINE", 0);
    long left = elapsed - android.os.SystemClock.elapsedRealtime();
    assertTrue(String.valueOf(left), left > 59_000 && left <= 60_000);
  }

  @Test
  public void atMostTheLatestPressesWait() {
    for (int i = 0; i < LiveUpdatesBridge.MAX_QUEUED_PRESSES + 50; i++) {
      LiveUpdatesBridge.emitAction(app, "u", "p" + i);
    }
    List<String> queued = summaries(LiveUpdatesBridge.takeQueuedActions());
    assertEquals(LiveUpdatesBridge.MAX_QUEUED_PRESSES, queued.size());
    assertEquals("u:p50", queued.get(0));
    assertEquals("u:p" + (LiveUpdatesBridge.MAX_QUEUED_PRESSES + 49), queued.get(queued.size() - 1));
  }

  @Test
  public void aPressOlderThanADayIsNotDelivered() throws Exception {
    LiveUpdatesBridge.emitAction(app, "u", "old");
    agePendingPresses(24 * HOUR + 1);
    LiveUpdatesBridge.emitAction(app, "u", "new");
    agePendingPresses(HOUR);
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(p -> got.add(summary(p)), 1, null, NO_IDS);
    assertEquals(Arrays.asList("u:new"), got);
  }

  @Test
  public void pressesOlderThanADayDoNotWait() throws Exception {
    long now = 10 * 24 * HOUR;
    List<JSONObject> pending = new ArrayList<>();
    pending.add(new JSONObject().put("id", "old").put("at", now - 24 * HOUR - 1));
    pending.add(new JSONObject().put("id", "day").put("at", now - 24 * HOUR));
    pending.add(new JSONObject().put("id", "new").put("at", now));
    // From before presses had a time: kept.
    pending.add(new JSONObject().put("id", "untimed"));
    List<String> kept = new ArrayList<>();
    for (JSONObject p : LiveUpdatesBridge.recentPresses(pending, now)) kept.add(p.getString("id"));
    assertEquals(Arrays.asList("day", "new", "untimed"), kept);
  }

  @Test
  public void imagesAreKeptOutsideTheCache() throws Exception {
    java.io.File dir = LiveUpdatesBridge.imageDirectory(app);
    assertFalse(
        dir.getPath(), dir.getCanonicalPath().startsWith(app.getCacheDir().getCanonicalPath()));
    assertEquals(app.getNoBackupFilesDir().getCanonicalPath(), dir.getParentFile().getCanonicalPath());
    // An image stored by an earlier version, for content scheduled then, is
    // still found in the cache.
    java.io.File old = new java.io.File(new java.io.File(app.getCacheDir(), "live_updates"), "lu_old.png");
    old.getParentFile().mkdirs();
    assertTrue(old.createNewFile());
    assertEquals(old, LiveUpdatesBridge.imageFile(app, "lu_old.png"));
    // A new one wins.
    java.io.File now = new java.io.File(dir, "lu_old.png");
    dir.mkdirs();
    assertTrue(now.createNewFile());
    assertEquals(now, LiveUpdatesBridge.imageFile(app, "lu_old.png"));
    assertEquals(new java.io.File(dir, "lu_none.png"), LiveUpdatesBridge.imageFile(app, "lu_none.png"));
  }

  @Test
  public void malformedRemoteContentIsNotQuotedInTheError() throws Exception {
    for (String event : new String[] {"start", "update", "end"}) {
      JSONException e =
          assertThrows(
              JSONException.class, () -> remote(event, "r43", "{\"title\":\"Gate code 4321\","));
      assertFalse(e.toString(), e.toString().contains("4321"));
    }
  }

  @Test
  public void aMalformedRemotePayloadIsNotQuotedInTheError() {
    for (String payload :
        new String[] {
          "Gate code 4321", "[\"Gate code 4321\"]", "\"Gate code 4321\"", "{\"title\":\"Gate code 4321\","
        }) {
      JSONException e =
          assertThrows(
              payload, JSONException.class, () -> LiveUpdatesBridge.handleRemotePayload(payload));
      assertFalse(e.toString(), e.toString().contains("4321"));
      assertNull(e.getCause());
    }
  }

  /** Native code can pass any text; Dart passes JSON objects only. */
  @Test
  public void malformedContentIsNotQuotedInTheErrors() throws Exception {
    long past = System.currentTimeMillis() - 1000;
    long future = System.currentTimeMillis() + 3_600_000;
    String id = LiveUpdatesBridge.startOrUpdate("trip", "{\"title\":\"A\"}");
    LiveUpdatesBridge.schedule("later", "{\"title\":\"A\"}", future, false, 0);
    for (String text :
        new String[] {"Gate code 4321", "[\"Gate code 4321\"]", "{\"title\":\"Gate code 4321\","}) {
      ThrowingRunnable[] calls = {
        () -> LiveUpdatesBridge.start(text),
        () -> LiveUpdatesBridge.startOrUpdate("trip", text),
        () -> LiveUpdatesBridge.startOrUpdate("other", text),
        () -> LiveUpdatesBridge.update(id, text),
        () -> LiveUpdatesBridge.end(id, text, 0),
        () -> LiveUpdatesBridge.schedule("other", text, future, false, 0),
        () -> LiveUpdatesBridge.schedule("other", text, past, false, 0),
        () -> LiveUpdatesBridge.reschedule("later", text, future),
        () -> LiveUpdatesBridge.reschedule("later", text, past),
      };
      for (int i = 0; i < calls.length; i++) {
        JSONException e = assertThrows("call " + i, JSONException.class, calls[i]);
        assertFalse(i + ": " + e, e.toString().contains("4321"));
        assertNull(e.getCause());
      }
    }
    // Nothing changed.
    assertEquals("A", shown(id).extras.getString(Notification.EXTRA_TITLE));
    assertEquals(1, new org.json.JSONArray(LiveUpdatesBridge.scheduledJson()).length());
  }

  @Test
  public void aNameTheAppPassesRenamesTheChannel() throws Exception {
    NotificationChannel own =
        new NotificationChannel("rides", "Rides", NotificationManager.IMPORTANCE_LOW);
    own.setDescription("Where the ride is");
    manager.createNotificationChannel(own);
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"channelId\":\"rides\",\"channelName\":\"Trips\"}");
    NotificationChannel channel = manager.getNotificationChannel("rides");
    assertEquals("Trips", channel.getName().toString());
    // Only the name changes.
    assertEquals(NotificationManager.IMPORTANCE_LOW, channel.getImportance());
    assertEquals("Where the ride is", channel.getDescription());
    // Without a name, from a remote payload and from a schedule (made with
    // the name of its time), the name stays.
    LiveUpdatesBridge.update(id, "{\"title\":\"B\",\"channelId\":\"rides\"}");
    remote(
        "start", "r44", "{\"title\":\"R\",\"channelId\":\"rides\",\"channelName\":\"Remote\"}");
    LiveUpdatesBridge.startOrUpdate(
        "due", "{\"title\":\"S\",\"channelId\":\"rides\",\"channelName\":\"Old\"}", false);
    assertEquals("Trips", manager.getNotificationChannel("rides").getName().toString());
  }

  @Test
  public void theDefaultChannelKeepsItsNameUntilTheAppNamesIt() throws Exception {
    // A remote start comes first.
    remote("start", "r45", "{\"title\":\"R\"}");
    assertEquals(
        "Live updates", manager.getNotificationChannel("live_updates").getName().toString());
    String id = LiveUpdatesBridge.start("{\"title\":\"A\"}");
    assertEquals(
        "Live updates", manager.getNotificationChannel("live_updates").getName().toString());
    LiveUpdatesBridge.startOrUpdate("k45", "{\"title\":\"A\",\"channelName\":\"Updates\"}");
    assertEquals("Updates", manager.getNotificationChannel("live_updates").getName().toString());
    LiveUpdatesBridge.update(id, "{\"title\":\"B\",\"channelName\":\"Order status\"}");
    assertEquals(
        "Order status", manager.getNotificationChannel("live_updates").getName().toString());
    LiveUpdatesBridge.end(id, "{\"title\":\"Done\",\"channelName\":\"Orders\"}", -1);
    NotificationChannel channel = manager.getNotificationChannel("live_updates");
    assertEquals("Orders", channel.getName().toString());
    assertEquals(NotificationManager.IMPORTANCE_DEFAULT, channel.getImportance());
  }

  @Test
  public void aNewChannelGetsTheNameTheAppPasses() throws Exception {
    LiveUpdatesBridge.start("{\"title\":\"A\",\"channelName\":\"Updates\"}");
    assertEquals("Updates", manager.getNotificationChannel("live_updates").getName().toString());
  }

  @Test
  public void aBlankChannelNameIsNoName() throws Exception {
    // Such as a translation that is not loaded yet.
    String id = LiveUpdatesBridge.start("{\"title\":\"A\",\"channelName\":\" \"}");
    assertEquals(
        "Live updates", manager.getNotificationChannel("live_updates").getName().toString());
    LiveUpdatesBridge.update(id, "{\"title\":\"B\",\"channelName\":\"\"}");
    LiveUpdatesBridge.end(id, "{\"title\":\"C\",\"channelName\":\"\"}", -1);
    assertEquals("C", shown(id).extras.getString(Notification.EXTRA_TITLE));
    assertEquals(
        "Live updates", manager.getNotificationChannel("live_updates").getName().toString());
  }

  @Test
  public void buttonsWithoutAnIdAreLeftOut() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"actions\":[{\"title\":\"None\"},"
                + "{\"id\":\"\",\"title\":\"Empty\",\"opensApp\":true},"
                + "{\"id\":\"ok\",\"title\":\"OK\"}]}");
    Notification n = shown(id);
    assertEquals(1, n.actions.length);
    assertEquals("OK", n.actions[0].title.toString());
  }

  /** The system and the files turn half of a surrogate pair into "?", so two ids would be one. */
  @Test
  public void buttonsWhoseIdIsNotValidTextAreLeftOut() throws Exception {
    String button = "{\"id\":\"%s\",\"title\":\"A\"}";
    String content =
        "{\"title\":\"A\",\"actions\":["
            + String.format(button, "\\ud800")
            + ","
            + String.format(button, "marked\\udc00")
            + ","
            + String.format(button, "?")
            + ","
            + String.format(button, "\\ud83d\\ude00")
            + "]}";
    for (String id : new String[] {"push", "\ud83d\ude00", "\ud83d"}) {
      LiveUpdatesBridge.handleRemotePayload(
          new JSONObject()
              .put("live_updates_event", "start")
              .put("live_updates_id", id)
              .put("live_updates_content", content)
              .toString());
      Notification.Action[] shown = shown(id).actions;
      List<String> ids = new ArrayList<>();
      for (int i = 0; shown != null && i < shown.length; i++) {
        ids.add(
            shadowOf(shown[i].actionIntent)
                .getSavedIntent()
                .getStringExtra(LiveUpdatesBridge.EXTRA_ACTION_ID));
      }
      // Nor can the update of a press be told apart by such an id.
      assertEquals(
          id.length() == 1 ? new ArrayList<>() : Arrays.asList("?", "\ud83d\ude00"), ids);
    }
    int logged = 0;
    for (org.robolectric.shadows.ShadowLog.LogItem item :
        org.robolectric.shadows.ShadowLog.getLogs()) {
      if (item.msg.contains("A button was left out")) logged++;
      assertFalse(item.msg, item.msg.contains("marked"));
    }
    assertTrue(logged > 0);
  }

  @Test
  public void notRunningErrorsDoNotNameTheUpdate() throws Exception {
    String ended = LiveUpdatesBridge.startOrUpdate("order-1234", "{\"title\":\"A\"}");
    LiveUpdatesBridge.end(ended, null, 0);
    IllegalStateException e =
        assertThrows(
            IllegalStateException.class,
            () -> LiveUpdatesBridge.update(ended, "{\"title\":\"B\"}"));
    assertFalse(e.toString(), e.toString().contains("1234"));
    assertEquals("ended", LiveUpdatesBridge.failureReason(e));
    String dismissed = LiveUpdatesBridge.startOrUpdate("order-5678", "{\"title\":\"A\"}");
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + dismissed, LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.markDismissed(app, dismissed);
    e =
        assertThrows(
            IllegalStateException.class,
            () -> LiveUpdatesBridge.update(dismissed, "{\"title\":\"B\"}"));
    assertFalse(e.toString(), e.toString().contains("5678"));
    assertEquals("ended", LiveUpdatesBridge.failureReason(e));
  }

  @Test
  public void tapsAndOpenAppButtonsStartTheAppInANewTask() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"route\":\"/o\",\"actions\":"
                + "[{\"id\":\"track\",\"title\":\"Track\",\"opensApp\":true}]}");
    Notification n = shown(id);
    int needed =
        Intent.FLAG_ACTIVITY_NEW_TASK
            | Intent.FLAG_ACTIVITY_SINGLE_TOP
            | Intent.FLAG_ACTIVITY_CLEAR_TOP;
    assertEquals(needed, tapIntentOf(id).getFlags() & needed);
    Intent open = shadowOf(n.actions[0].actionIntent).getSavedIntent();
    assertEquals(needed, open.getFlags() & needed);
  }
}
