package com.t_tech_app.live_updates;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import android.app.Application;
import android.app.Notification;
import android.app.NotificationManager;
import android.content.Context;
import android.content.pm.ApplicationInfo;
import android.graphics.Bitmap;
import android.service.notification.StatusBarNotification;
import android.util.Log;
import java.io.File;
import java.io.FileOutputStream;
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
import org.robolectric.shadows.ShadowLog;

/** What the plugin writes to the log: nothing a payload holds, unless it names an app resource. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 36)
public class LiveUpdatesLogTest {
  private final Application app = RuntimeEnvironment.getApplication();

  @Before
  public void setUp() {
    app.getApplicationInfo().icon = android.R.drawable.ic_dialog_info;
    LiveUpdatesBridge.engineAttached(app);
    ShadowLog.clear();
  }

  @After
  public void tearDown() {
    LiveUpdatesBridge.engineDetached(1);
  }

  private void debuggable(boolean value) {
    ApplicationInfo info = app.getApplicationInfo();
    if (value) info.flags |= ApplicationInfo.FLAG_DEBUGGABLE;
    else info.flags &= ~ApplicationInfo.FLAG_DEBUGGABLE;
  }

  private static ShadowLog.LogItem onlyLog() {
    List<ShadowLog.LogItem> logs = ShadowLog.getLogsForTag("live_updates");
    assertEquals(1, logs.size());
    return logs.get(0);
  }

  private String iconLog(String key, String value) throws Exception {
    ShadowLog.clear();
    assertNull(LiveUpdatesBridge.icon(app, new JSONObject().put(key, value), 48, "icon"));
    return onlyLog().msg;
  }

  @Test
  public void anIconNameThatFailsTheCheckIsNotLogged() throws Exception {
    for (String name : new String[] {"Ms Secret", "com.other:drawable/secret", "../secret"}) {
      String log = iconLog("native", name);
      assertFalse(log, log.toLowerCase().contains("secret"));
      assertTrue(log, log.contains("(" + name.length() + " characters)"));
    }
    for (String path : new String[] {"../secret.png", "/data/secret", "a\\secret", "a\nsecret"}) {
      String log = iconLog("asset", path);
      assertFalse(log, log.contains("secret"));
      assertTrue(log, log.contains("(" + path.length() + " characters)"));
    }
  }

  @Test
  public void anIconThatIsNotFoundIsNamed() throws Exception {
    debuggable(true);
    assertTrue(iconLog("native", "ic_missing").contains("\"ic_missing\""));
    assertTrue(iconLog("asset", "assets/missing.png").contains("\"assets/missing.png\""));
  }

  /** Any text passes the check of an asset name, unlike that of a resource. */
  @Test
  public void aTextInPlaceOfAnAssetIsNotLoggedInReleaseBuilds() throws Exception {
    debuggable(false);
    assertTrue(iconLog("native", "ic_missing").contains("\"ic_missing\""));
    String log = iconLog("asset", "Gate code 4321");
    assertFalse(log, log.contains("4321"));
    assertTrue(log, log.contains("(14 characters)"));
  }

  @Test
  public void anErrorIsLoggedByTypeOnlyInReleaseBuilds() {
    debuggable(false);
    LiveUpdatesBridge.logError(
        app, "live_updates", "Not done", new IllegalStateException("secret"));
    ShadowLog.LogItem log = onlyLog();
    assertEquals("Not done: java.lang.IllegalStateException", log.msg);
    assertNull(log.throwable);
    assertEquals(Log.ERROR, log.type);
  }

  @Test
  public void aWarningIsLoggedAsAWarning() {
    for (boolean debug : new boolean[] {false, true}) {
      debuggable(debug);
      ShadowLog.clear();
      LiveUpdatesBridge.logWarning(
          app, "live_updates", "Not done", new IllegalStateException("details"));
      ShadowLog.LogItem log = onlyLog();
      assertEquals(Log.WARN, log.type);
      assertEquals("Not done: java.lang.IllegalStateException", log.msg);
      assertEquals(debug, log.throwable != null);
    }
  }

  @Test
  public void anErrorIsLoggedInFullInDebugBuilds() {
    debuggable(true);
    LiveUpdatesBridge.logError(
        app, "live_updates", "Not done", new IllegalStateException("details"));
    ShadowLog.LogItem log = onlyLog();
    assertNotNull(log.throwable);
    assertEquals(Log.ERROR, log.type);
  }

  @Test
  public void anErrorWithoutAContextIsLoggedByTypeOnly() {
    LiveUpdatesBridge.logError(null, "live_updates", "Not done", new RuntimeException("secret"));
    ShadowLog.LogItem log = onlyLog();
    assertEquals("Not done: java.lang.RuntimeException", log.msg);
    assertNull(log.throwable);
  }

  @Test
  public void anImageNameStartingWithADotIsNotShown() throws Exception {
    File dir = new File(LiveUpdatesBridge.imageDirectory());
    dir.mkdirs();
    Bitmap picture = Bitmap.createBitmap(8, 8, Bitmap.Config.ARGB_8888);
    for (String name : new String[] {".hidden.png", "lu_shown.png"}) {
      try (FileOutputStream out = new FileOutputStream(new File(dir, name))) {
        picture.compress(Bitmap.CompressFormat.PNG, 100, out);
      }
    }
    assertNotNull(largeIcon("lu_shown.png"));
    assertNull(largeIcon(".hidden.png"));
    // The directory itself.
    assertNull(largeIcon(""));
    assertNull(largeIcon("."));
  }

  private Object largeIcon(String image) throws Exception {
    String id =
        LiveUpdatesBridge.start(
            new JSONObject().put("title", "Courier").put("image", image).toString());
    NotificationManager manager =
        (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
    List<Notification> shown = new ArrayList<>();
    for (StatusBarNotification n : manager.getActiveNotifications()) {
      if ((LiveUpdatesBridge.TAG_PREFIX + id).equals(n.getTag())) shown.add(n.getNotification());
    }
    assertEquals(1, shown.size());
    return shown.get(0).getLargeIcon();
  }
}
