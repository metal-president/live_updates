package com.t_tech_app.live_updates;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;
import static org.robolectric.Shadows.shadowOf;

import android.app.Application;
import android.app.Notification;
import android.app.NotificationManager;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.service.notification.StatusBarNotification;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;
import org.json.JSONException;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/**
 * {@code live_updates_timestamp}: remote payloads older than the one applied last, or than a
 * change on the device after it, are dropped (push messages can come late, twice or out of order).
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 36)
public class LiveUpdatesPushOrderTest {
  private static final long DAY = 24 * 60 * 60 * 1000L;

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

  /** Applies a remote payload with {@code timestamp} ({@code null}: none). */
  private static void push(String event, String id, String content, Object timestamp)
      throws Exception {
    push(event, id, content, timestamp, null);
  }

  private static void push(
      String event, String id, String content, Object timestamp, Object dismissAfter)
      throws Exception {
    JSONObject data =
        new JSONObject().put("live_updates_event", event).put("live_updates_id", id);
    if (content != null) data.put("live_updates_content", content);
    if (timestamp != null) data.put("live_updates_timestamp", timestamp);
    if (dismissAfter != null) data.put("live_updates_dismiss_after", dismissAfter);
    assertTrue(LiveUpdatesBridge.handleRemotePayload(data.toString()));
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

  private String titleOf(String id) {
    return shown(id).extras.getString(Notification.EXTRA_TITLE);
  }

  private List<String> eventsOf(String id) {
    List<String> out = new ArrayList<>();
    for (String e : events) if (e.endsWith(":" + id)) out.add(e);
    return out;
  }

  private JSONObject earlyUpdates() throws Exception {
    String stored = LiveUpdatesStore.content(app, "earlyUpdates");
    return stored == null ? new JSONObject() : new JSONObject(stored);
  }

  private SharedPreferences prefs() {
    return app.getSharedPreferences("com.ttechapp.live_updates", Context.MODE_PRIVATE);
  }

  private JSONObject storedTimes() throws Exception {
    return new JSONObject(prefs().getString("pushTimes", "{}"));
  }

  /** Moves the time at which the device stored the entry of {@code id} back by {@code millis}. */
  private void age(String id, long millis) throws Exception {
    JSONObject all = storedTimes();
    JSONObject entry = all.getJSONObject(id);
    entry.put("s", entry.getLong("s") - millis);
    prefs().edit().putString("pushTimes", all.toString()).commit();
  }

  @Test
  public void anOlderUpdateIsDropped() throws Exception {
    push("start", "p-old", titled("A"), 1000);
    push("update", "p-old", titled("B"), 1002);
    // Sent before B, delivered after it.
    push("update", "p-old", titled("Late"), 1001);
    assertEquals("B", titleOf("p-old"));
  }

  @Test
  public void pushesOfTheSameSecondApplyInOrder() throws Exception {
    push("start", "p-same", titled("A"), 1000);
    push("update", "p-same", titled("B"), 1000);
    push("update", "p-same", titled("C"), 1000);
    assertEquals("C", titleOf("p-same"));
  }

  @Test
  public void aStartOlderThanTheEndIsDropped() throws Exception {
    push("start", "p-end", titled("A"), 1000);
    push("end", "p-end", null, 1005, 0);
    assertNull(shown("p-end"));
    // A start sent before the end, delivered after it.
    push("start", "p-end", titled("Late"), 1003);
    assertNull(shown("p-end"));
    assertNull(LiveUpdatesBridge.stateOf("p-end"));
    assertEquals(Arrays.asList("started:p-end", "ended:p-end"), eventsOf("p-end"));
    // A newer start shows the key again.
    push("start", "p-end", titled("Again"), 1006);
    assertEquals("Again", titleOf("p-end"));
    assertEquals("started:p-end", events.get(events.size() - 1));
  }

  @Test
  public void anEndDeliveredBeforeItsStartDropsTheStart() throws Exception {
    push("end", "p-first", null, 1005);
    push("start", "p-first", titled("Late"), 1000);
    assertNull(shown("p-first"));
    assertTrue(eventsOf("p-first").isEmpty());
  }

  @Test
  public void anEndOlderThanTheLastUpdateIsDropped() throws Exception {
    push("start", "p-live", titled("A"), 1000);
    push("update", "p-live", titled("B"), 1005);
    push("end", "p-live", titled("Done"), 1003);
    assertEquals("active", LiveUpdatesBridge.stateOf("p-live"));
    assertEquals("B", titleOf("p-live"));
  }

  @Test
  public void aRepeatedStartDoesNotBringBackWhatTheUserSwipedAway() throws Exception {
    push("start", "p-swiped", titled("A"), 1000);
    Intent delete = shadowOf(shown("p-swiped").deleteIntent).getSavedIntent();
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + "p-swiped", LiveUpdatesBridge.NOTIFICATION_ID);
    new LiveUpdatesDismissReceiver().onReceive(app, delete);
    // The same message delivered twice.
    push("start", "p-swiped", titled("A"), 1000);
    assertNull(shown("p-swiped"));
    assertEquals("dismissed", LiveUpdatesBridge.stateOf("p-swiped"));
    // A newer start is a new start of the key.
    push("start", "p-swiped", titled("B"), 1001);
    assertEquals("B", titleOf("p-swiped"));
  }

  @Test
  public void aRepeatedPushDoesNotUndoACallOfTheApp() throws Exception {
    push("start", "p-app", titled("A"), 1000);
    LiveUpdatesBridge.update("p-app", titled("From the app"));
    // The start or an update sent in the same second, delivered again or late.
    push("update", "p-app", titled("Server"), 1000);
    assertEquals("From the app", titleOf("p-app"));
    // A newer one applies, whatever the clock of the device says.
    push("update", "p-app", titled("Newer"), 1001);
    assertEquals("Newer", titleOf("p-app"));
    // Ended by the app: a repeated start does not bring it back.
    LiveUpdatesBridge.end("p-app", null, 0);
    push("start", "p-app", titled("Newer"), 1001);
    assertNull(shown("p-app"));
  }

  @Test
  public void withoutAPushAppliedBeforeALatePushStillApplies() throws Exception {
    // Nothing to compare with: no push was applied to this update before the app ended it (the
    // server should also send the end).
    LiveUpdatesBridge.startOrUpdate("p-nopush", titled("From the app"));
    LiveUpdatesBridge.end("p-nopush", null, 0);
    push("start", "p-nopush", titled("Late"), 1000);
    assertEquals("Late", titleOf("p-nopush"));
  }

  @Test
  public void theClockOfTheDeviceDoesNotMatter() throws Exception {
    long nowSeconds = System.currentTimeMillis() / 1000;
    LiveUpdatesBridge.startOrUpdate("p-clock", titled("From the app"));
    // A server whose clock is an hour behind the device.
    push("update", "p-clock", titled("Server"), nowSeconds - 3600);
    assertEquals("Server", titleOf("p-clock"));
  }

  @Test
  public void payloadsWithoutATimestampApplyAsBefore() throws Exception {
    push("start", "p-none", titled("A"), null);
    push("update", "p-none", titled("B"), null);
    assertEquals("B", titleOf("p-none"));
    push("update", "p-none", titled("C"), 1000);
    push("update", "p-none", titled("D"), null);
    assertEquals("D", titleOf("p-none"));
    // The timestamp applied last still counts.
    push("update", "p-none", titled("Late"), 999);
    assertEquals("D", titleOf("p-none"));
  }

  @Test
  public void timestampsMayBeText() throws Exception {
    // Data messages carry text values.
    push("start", "p-text", titled("A"), "1000");
    push("update", "p-text", titled("Late"), "999");
    assertEquals("A", titleOf("p-text"));
    // Fractions of a second are cut.
    push("update", "p-text", titled("B"), "1001.9");
    push("update", "p-text", titled("C"), 1001);
    assertEquals("C", titleOf("p-text"));
    // Not a number: applied as a payload without a timestamp.
    push("update", "p-text", titled("D"), "soon");
    assertEquals("D", titleOf("p-text"));
  }

  @Test
  public void millisecondsAreNotTakenForSeconds() throws Exception {
    // Sent by mistake in milliseconds: applied as a payload without a
    // timestamp, so the later payloads in seconds still apply.
    push("start", "p-ms", titled("A"), 1000);
    push("update", "p-ms", titled("B"), 1_700_000_000_000L);
    assertEquals("B", titleOf("p-ms"));
    push("update", "p-ms", titled("C"), "1700000000000");
    assertEquals("C", titleOf("p-ms"));
    push("update", "p-ms", titled("D"), 1001);
    assertEquals("D", titleOf("p-ms"));
    push("update", "p-ms", titled("Late"), 1000);
    assertEquals("D", titleOf("p-ms"));
  }

  /** Moves the time at which the device kept the early update of {@code id} back. */
  private void ageEarly(String id, long millis) throws Exception {
    JSONObject all = earlyUpdates();
    JSONObject entry = all.getJSONObject(id);
    entry.put("s", entry.getLong("s") - millis);
    LiveUpdatesStore.putContent(app, "earlyUpdates", all.toString());
  }

  @Test
  public void anUpdateDeliveredBeforeItsStartAppliesAfterIt() throws Exception {
    // Nothing to update yet: it does not count as applied, so the start
    // still shows, and then the update, which was sent after it.
    push("update", "p-early", titled("B"), 1002);
    push("start", "p-early", titled("A"), 1000);
    assertEquals("B", titleOf("p-early"));
    assertEquals(Arrays.asList("started:p-early"), eventsOf("p-early"));
    // Applied: one sent between the two is late now.
    push("update", "p-early", titled("Late"), 1001);
    assertEquals("B", titleOf("p-early"));
  }

  /** Applies a remote payload that must fail as malformed. */
  private static void pushMalformed(String event, String id, String content, Object timestamp)
      throws Exception {
    try {
      push(event, id, content, timestamp);
      fail("A remote " + event + " with " + content + " applied");
    } catch (JSONException expected) {
      // Nothing changed.
    }
  }

  @Test
  public void aMalformedEarlyUpdateIsDropped() throws Exception {
    pushMalformed("update", "p-bad", "oops", 1002);
    pushMalformed("update", "p-list", "[]", 1002);
    // The starts still apply.
    push("start", "p-bad", titled("A"), 1000);
    push("start", "p-list", titled("A"), 1000);
    assertEquals("A", titleOf("p-bad"));
    assertEquals("A", titleOf("p-list"));
  }

  @Test
  public void aRemoteEndWithMalformedContentChangesNothing() throws Exception {
    push("start", "p-end", titled("A"), 1000);
    pushMalformed("end", "p-end", "", 1001);
    pushMalformed("end", "p-end", "oops", 1001);
    pushMalformed("end", "p-end", "[]", 1001);
    assertEquals(Arrays.asList("started:p-end"), eventsOf("p-end"));
    assertEquals("active", LiveUpdatesBridge.stateOf("p-end"));
    // A correct end is reported ended once.
    push("end", "p-end", titled("Done"), 1002);
    assertEquals(Arrays.asList("started:p-end", "ended:p-end"), eventsOf("p-end"));
  }

  @Test
  public void aRemoteStartWithMalformedContentChangesNothing() throws Exception {
    push("start", "p-s", titled("A"), 100);
    pushMalformed("start", "p-s", "oops", 200);
    // Its time was not noted: a later message sent before it still applies.
    push("update", "p-s", titled("B"), 150);
    assertEquals("B", titleOf("p-s"));
    // Nor does it forget a dismissal.
    String id = LiveUpdatesBridge.startOrUpdate("p-dismissed", titled("A"));
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.markDismissed(app, id);
    pushMalformed("start", id, "oops", null);
    assertEquals("dismissed", LiveUpdatesBridge.stateOf(id));
  }

  @Test
  public void aRemoteEndKeepsTheDismissalOfTheUser() throws Exception {
    // As on iOS, where a push that ends an activity does not forget it either.
    String id = LiveUpdatesBridge.startOrUpdate("p-swiped", titled("A"));
    manager.cancel(LiveUpdatesBridge.TAG_PREFIX + id, LiveUpdatesBridge.NOTIFICATION_ID);
    LiveUpdatesBridge.markDismissed(app, id);
    push("end", id, null, null);
    push("end", id, titled("Done"), null);
    assertEquals("dismissed", LiveUpdatesBridge.stateOf(id));
    assertNull(LiveUpdatesBridge.startOrUpdate("p-swiped", titled("B")));
    assertNull(shown(id));
    // A remote start shows the key again.
    push("start", id, titled("C"), null);
    assertEquals("C", titleOf(id));
  }

  @Test
  public void anEarlyUpdateNotNewerThanTheStartIsDropped() throws Exception {
    push("update", "p-older", titled("Old"), 999);
    push("start", "p-older", titled("A"), 1000);
    assertEquals("A", titleOf("p-older"));
    // The same second: in the order they came, so the start's content.
    push("update", "p-tie", titled("B"), 1000);
    push("start", "p-tie", titled("A"), 1000);
    assertEquals("A", titleOf("p-tie"));
  }

  @Test
  public void onlyTheLatestEarlyUpdateIsKept() throws Exception {
    push("update", "p-latest", titled("C"), 1003);
    push("update", "p-latest", titled("B"), 1002);
    push("start", "p-latest", titled("A"), 1000);
    assertEquals("C", titleOf("p-latest"));
  }

  @Test
  public void anEarlyUpdateIsKeptOnlyForAWhile() throws Exception {
    push("update", "p-stale", titled("B"), 1002);
    ageEarly("p-stale", LiveUpdatesBridge.EARLY_UPDATE_KEEP_MS + 1000);
    push("start", "p-stale", titled("A"), 1000);
    assertEquals("A", titleOf("p-stale"));
  }

  /** The ids of the early updates the device keeps. */
  private List<String> earlyIds() throws Exception {
    JSONObject all = earlyUpdates();
    List<String> ids = new ArrayList<>();
    for (java.util.Iterator<String> it = all.keys(); it.hasNext(); ) ids.add(it.next());
    return ids;
  }

  @Test
  public void aStaleEarlyUpdateIsForgottenByAStartOfAnotherId() throws Exception {
    // Content can be personal and the preferences are backed up: one whose
    // start never came goes once it is stale, not only when another is kept.
    push("update", "p-left", titled("B"), 1002);
    ageEarly("p-left", LiveUpdatesBridge.EARLY_UPDATE_KEEP_MS + 1000);
    push("start", "p-next", titled("A"), 1000);
    assertEquals(new ArrayList<String>(), earlyIds());
    assertNull(LiveUpdatesStore.content(app, "earlyUpdates"));
  }

  @Test
  public void aStaleEarlyUpdateIsForgottenByAnEndOfAnotherId() throws Exception {
    push("update", "p-end-left", titled("B"), 1002);
    push("update", "p-end-fresh", titled("B"), 1002);
    ageEarly("p-end-left", LiveUpdatesBridge.EARLY_UPDATE_KEEP_MS + 1000);
    push("end", "p-end-next", null, 1000);
    assertEquals(Arrays.asList("p-end-fresh"), earlyIds());
  }

  @Test
  public void aStaleEarlyUpdateIsForgottenByAnyRemoteMessage() throws Exception {
    push("start", "p-any-shown", titled("A"), 1000);
    push("update", "p-any-left", titled("B"), 1002);
    ageEarly("p-any-left", LiveUpdatesBridge.EARLY_UPDATE_KEEP_MS + 1000);
    // An update of a shown id, without a timestamp.
    push("update", "p-any-shown", titled("C"), null);
    assertEquals(new ArrayList<String>(), earlyIds());
    push("update", "p-any-left", titled("B"), 1002);
    ageEarly("p-any-left", LiveUpdatesBridge.EARLY_UPDATE_KEEP_MS + 1000);
    // A message dropped as older than the one applied last.
    push("update", "p-any-shown", titled("Late"), 999);
    assertEquals("C", titleOf("p-any-shown"));
    assertEquals(new ArrayList<String>(), earlyIds());
  }

  @Test
  public void aStaleEarlyUpdateIsForgottenWhenAnEngineAttaches() throws Exception {
    push("update", "p-attach-left", titled("B"), 1002);
    push("update", "p-attach-fresh", titled("B"), 1002);
    ageEarly("p-attach-left", LiveUpdatesBridge.EARLY_UPDATE_KEEP_MS + 1000);
    LiveUpdatesBridge.engineAttached(app);
    assertEquals(Arrays.asList("p-attach-fresh"), earlyIds());
    // A fresh one still applies after its start.
    push("start", "p-attach-fresh", titled("A"), 1000);
    assertEquals("B", titleOf("p-attach-fresh"));
  }

  @Test
  public void earlyUpdatesNeedATimestampOnBoth() throws Exception {
    push("update", "p-plain", titled("B"), null);
    push("start", "p-plain", titled("A"), 1000);
    assertEquals("A", titleOf("p-plain"));
    push("update", "p-untimed", titled("B"), 1002);
    push("start", "p-untimed", titled("A"), null);
    assertEquals("A", titleOf("p-untimed"));
  }

  @Test
  public void storedTimesAreForgottenAfterAWhile() throws Exception {
    push("end", "p-gone", null, 1000);
    push("start", "p-shown", titled("A"), 1000);
    push("end", "p-recent", null, 1000);
    age("p-gone", 40 * DAY);
    age("p-shown", 40 * DAY);
    age("p-recent", DAY);
    // Any write drops the times of updates gone for long; shown ones stay.
    push("end", "p-other", null, 1000);
    JSONObject times = storedTimes();
    assertFalse(times.has("p-gone"));
    assertTrue(times.has("p-shown"));
    assertTrue(times.has("p-recent"));
    assertTrue(times.has("p-other"));
  }

  @Test
  public void atMostTwoHundredTimesAreKept() throws Exception {
    for (int i = 0; i < 250; i++) push("end", "p-many-" + i, null, 1000);
    JSONObject times = storedTimes();
    assertTrue(times.length() <= 200);
    assertTrue(times.has("p-many-249"));
    assertFalse(times.has("p-many-0"));
  }
}
