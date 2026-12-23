package com.t_tech_app.live_updates;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.robolectric.Shadows.shadowOf;

import android.app.AlarmManager;
import android.app.Application;
import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;
import org.robolectric.shadows.ShadowAlarmManager;

@RunWith(RobolectricTestRunner.class)
@Config(sdk = 36)
public class LiveUpdatesStoreTest {
  private final Application app = RuntimeEnvironment.getApplication();

  @Before
  public void setUp() {
    app.getApplicationInfo().icon = android.R.drawable.ic_dialog_info;
    ShadowAlarmManager.setCanScheduleExactAlarms(true);
    LiveUpdatesStore.resetCheck();
  }

  @After
  public void tearDown() {
    LiveUpdatesBridge.engineDetached(1);
    ShadowAlarmManager.reset();
    LiveUpdatesStore.resetCheck();
  }

  private SharedPreferences raw() {
    return app.getSharedPreferences("com.ttechapp.live_updates", Context.MODE_PRIVATE);
  }

  private File idFile() {
    return new File(app.getNoBackupFilesDir(), "live_updates.install");
  }

  private void setInstallTimes(long firstInstall, long lastUpdate) {
    PackageInfo info =
        shadowOf(app.getPackageManager()).getInternalMutablePackageInfo(app.getPackageName());
    info.firstInstallTime = firstInstall;
    info.lastUpdateTime = lastUpdate;
  }

  private void writeIdFile(String id) throws Exception {
    try (FileOutputStream out = new FileOutputStream(idFile())) {
      out.write(id.getBytes(StandardCharsets.UTF_8));
    }
  }

  @Test
  public void aNewInstallKeepsAnIdInBothPlaces() {
    SharedPreferences prefs = LiveUpdatesStore.prefs(app);
    String id = prefs.getString("installId", null);
    assertTrue(id != null && !id.isEmpty());
    assertTrue(idFile().isFile());
    prefs.edit().putString("dismissedIds", "[\"k\"]").commit();
    // The next start of this install keeps the data.
    LiveUpdatesStore.resetCheck();
    assertEquals("[\"k\"]", LiveUpdatesStore.prefs(app).getString("dismissedIds", null));
    assertEquals(id, raw().getString("installId", null));
  }

  @Test
  public void dataRestoredFromAnotherDeviceIsDropped() throws Exception {
    // A backup of another install: an id, but not this device's file.
    long future = System.currentTimeMillis() + 3_600_000;
    raw()
        .edit()
        .putString("installId", "other-device")
        .putString("dismissedIds", "[\"k\"]")
        .putString(
            "schedules",
            "{\"k\":{\"at\":" + future + ",\"json\":\"{\\\"title\\\":\\\"A\\\"}\"}}")
        .commit();
    LiveUpdatesBridge.engineAttached(app);
    SharedPreferences prefs = LiveUpdatesStore.prefs(app);
    assertNull(prefs.getString("dismissedIds", null));
    assertNull(prefs.getString("schedules", null));
    assertFalse("other-device".equals(prefs.getString("installId", null)));
    AlarmManager alarms = (AlarmManager) app.getSystemService(Context.ALARM_SERVICE);
    assertTrue(shadowOf(alarms).getScheduledAlarms().isEmpty());
  }

  @Test
  public void dataOfAnEarlierVersionIsKeptAfterAnUpdate() {
    setInstallTimes(1_000, 2_000);
    raw().edit().putString("dismissedIds", "[\"k\"]").commit();
    SharedPreferences prefs = LiveUpdatesStore.prefs(app);
    assertEquals("[\"k\"]", prefs.getString("dismissedIds", null));
    assertTrue(prefs.getString("installId", null) != null);
  }

  @Test
  public void dataOfAnEarlierVersionOnAFreshInstallIsDropped() {
    // A fresh install that never ran: the data came from a backup.
    setInstallTimes(1_000, 1_000);
    raw().edit().putString("dismissedIds", "[\"k\"]").commit();
    SharedPreferences prefs = LiveUpdatesStore.prefs(app);
    assertNull(prefs.getString("dismissedIds", null));
  }

  @Test
  public void anIdFileWithoutTheIdInThePreferencesKeepsTheData() throws Exception {
    // This install wrote the file, then ended before the preferences.
    setInstallTimes(1_000, 1_000);
    writeIdFile("this-device");
    raw().edit().putString("dismissedIds", "[\"k\"]").commit();
    SharedPreferences prefs = LiveUpdatesStore.prefs(app);
    assertEquals("[\"k\"]", prefs.getString("dismissedIds", null));
    assertEquals("this-device", prefs.getString("installId", null));
  }

  private static final String[] CONTENT_KEYS = {
    "schedules", "ends", "earlyUpdates", "pendingActions", "actionsInFlight"
  };

  private File contentDir() {
    return new File(app.getNoBackupFilesDir(), "live_updates_data");
  }

  private String schedules(String key, long at) {
    return "{\"" + key + "\":{\"at\":" + at + ",\"json\":\"{\\\"title\\\":\\\"Größe\\\"}\"}}";
  }

  @Test
  public void contentIsNotKeptInThePreferences() {
    for (String key : CONTENT_KEYS) {
      LiveUpdatesStore.putContent(app, key, "{\"a\":\"Größe 配達\"}");
      assertFalse(key, raw().contains(key));
      assertTrue(key, new File(contentDir(), key + ".json").isFile());
      // Also in the next process.
      LiveUpdatesStore.resetCheck();
      assertEquals("{\"a\":\"Größe 配達\"}", LiveUpdatesStore.content(app, key));
      LiveUpdatesStore.putContent(app, key, null);
      assertNull(LiveUpdatesStore.content(app, key));
      assertFalse(key, new File(contentDir(), key + ".json").exists());
    }
    assertEquals(0, contentDir().list().length);
  }

  @Test
  public void contentOfAnEarlierVersionIsMoved() {
    setInstallTimes(1_000, 2_000);
    SharedPreferences.Editor old = raw().edit().putString("dismissedIds", "[\"k\"]");
    for (String key : CONTENT_KEYS) old.putString(key, "[\"" + key + "\"]");
    old.commit();
    for (String key : CONTENT_KEYS) {
      assertEquals("[\"" + key + "\"]", LiveUpdatesStore.content(app, key));
      assertFalse(key, raw().contains(key));
    }
    assertEquals("[\"k\"]", raw().getString("dismissedIds", null));
  }

  @Test
  public void aScheduleOfAnEarlierVersionIsSetAgain() {
    setInstallTimes(1_000, 2_000);
    long at = System.currentTimeMillis() + 3_600_000;
    raw().edit().putString("schedules", schedules("k", at)).commit();
    LiveUpdatesBridge.engineAttached(app);
    AlarmManager alarms = (AlarmManager) app.getSystemService(Context.ALARM_SERVICE);
    assertEquals(1, shadowOf(alarms).getScheduledAlarms().size());
    assertFalse(raw().contains("schedules"));
    assertEquals(schedules("k", at), LiveUpdatesStore.content(app, "schedules"));
  }

  @Test
  public void aMoveThatStoppedInBetweenIsDoneAgain() throws Exception {
    // The file was written, but the process ended before the preferences were.
    setInstallTimes(1_000, 2_000);
    raw().edit().putString("schedules", "{\"k\":1}").commit();
    assertTrue(contentDir().mkdirs());
    try (FileOutputStream out = new FileOutputStream(new File(contentDir(), "schedules.json"))) {
      out.write("{\"k\":1}".getBytes(StandardCharsets.UTF_8));
    }
    // Or before the file was complete.
    raw().edit().putString("ends", "{\"e\":1}").commit();
    try (FileOutputStream out = new FileOutputStream(new File(contentDir(), "ends.json.tmp"))) {
      out.write("{\"e".getBytes(StandardCharsets.UTF_8));
    }
    assertEquals("{\"k\":1}", LiveUpdatesStore.content(app, "schedules"));
    assertEquals("{\"e\":1}", LiveUpdatesStore.content(app, "ends"));
    assertFalse(raw().contains("schedules"));
    assertFalse(raw().contains("ends"));
    assertFalse(new File(contentDir(), "ends.json.tmp").exists());
  }

  @Test
  public void contentStaysInThePreferencesWhileItsFileCannotBeWritten() throws Exception {
    setInstallTimes(1_000, 2_000);
    raw().edit().putString("schedules", "{\"k\":1}").commit();
    // A file where the folder should be: nothing can be written.
    assertTrue(contentDir().createNewFile());
    assertEquals("{\"k\":1}", LiveUpdatesStore.content(app, "schedules"));
    LiveUpdatesStore.putContent(app, "schedules", "{\"k\":2}");
    assertEquals("{\"k\":2}", LiveUpdatesStore.content(app, "schedules"));
    assertEquals("{\"k\":2}", raw().getString("schedules", null));
    // The next start moves it.
    assertTrue(contentDir().delete());
    LiveUpdatesStore.resetCheck();
    assertEquals("{\"k\":2}", LiveUpdatesStore.content(app, "schedules"));
    assertFalse(raw().contains("schedules"));
    assertTrue(new File(contentDir(), "schedules.json").isFile());
  }

  @Test
  public void contentThatCannotBeReadLaterIsNotLost() throws Exception {
    LiveUpdatesStore.putContent(app, "schedules", "{\"k\":1}");
    File file = new File(contentDir(), "schedules.json");
    // A folder in its place: reading it fails.
    assertTrue(file.delete());
    assertTrue(file.mkdir());
    assertEquals("{\"k\":1}", LiveUpdatesStore.content(app, "schedules"));
    // Read once per process.
    assertTrue(file.delete());
    LiveUpdatesStore.putContent(app, "schedules", "{\"k\":2}");
    LiveUpdatesStore.resetCheck();
    assertEquals("{\"k\":2}", LiveUpdatesStore.content(app, "schedules"));
    assertTrue(file.delete());
    assertEquals("{\"k\":2}", LiveUpdatesStore.content(app, "schedules"));
  }

  @Test
  public void contentRestoredFromAnotherDeviceIsNotMoved() {
    SharedPreferences.Editor old = raw().edit().putString("installId", "other-device");
    for (String key : CONTENT_KEYS) old.putString(key, "[\"" + key + "\"]");
    old.commit();
    for (String key : CONTENT_KEYS) assertNull(LiveUpdatesStore.content(app, key));
    assertFalse(contentDir().exists());
  }
}
