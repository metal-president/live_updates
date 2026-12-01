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
}
