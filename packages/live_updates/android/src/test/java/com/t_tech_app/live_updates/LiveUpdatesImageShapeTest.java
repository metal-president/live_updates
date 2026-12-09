package com.t_tech_app.live_updates;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;
import static org.robolectric.Shadows.shadowOf;

import android.app.Application;
import android.app.Notification;
import android.app.NotificationManager;
import android.content.Context;
import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.Color;
import android.graphics.drawable.BitmapDrawable;
import android.service.notification.StatusBarNotification;
import java.io.File;
import java.io.FileOutputStream;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** LiveUpdateContent.imageShape: the large icon cut to a circle. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 36)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class LiveUpdatesImageShapeTest {
  private final Application app = RuntimeEnvironment.getApplication();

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
    LiveUpdatesBridge.engineAttached(app);
  }

  @After
  public void tearDown() {
    LiveUpdatesBridge.engineDetached(1);
  }

  /** The large icon of the notification posted for {@code json}. */
  private Bitmap largeIcon(String json) throws Exception {
    File dir = LiveUpdatesBridge.imageDirectory(app);
    dir.mkdirs();
    Bitmap picture = Bitmap.createBitmap(60, 40, Bitmap.Config.ARGB_8888);
    picture.eraseColor(Color.BLUE);
    try (FileOutputStream out = new FileOutputStream(new File(dir, "lu_shape.png"))) {
      picture.compress(Bitmap.CompressFormat.PNG, 100, out);
    }
    String id = LiveUpdatesBridge.start(json);
    NotificationManager manager =
        (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
    for (StatusBarNotification n : manager.getActiveNotifications()) {
      if ((LiveUpdatesBridge.TAG_PREFIX + id).equals(n.getTag())) {
        Notification notification = n.getNotification();
        assertNotNull(notification.getLargeIcon());
        return ((BitmapDrawable) notification.getLargeIcon().loadDrawable(app)).getBitmap();
      }
    }
    throw new AssertionError("not shown");
  }

  @Test
  public void theLargeIconIsCutToACircle() throws Exception {
    Bitmap circle =
        largeIcon(
            "{\"title\":\"Courier\",\"image\":\"lu_shape.png\",\"imageShape\":\"circle\"}");
    assertEquals(40, circle.getWidth());
    assertEquals(40, circle.getHeight());
    assertEquals(0, Color.alpha(circle.getPixel(0, 0)));
    // The standard shape keeps the picture (which the system may scale down
    // to its large icon size).
    Bitmap standard = largeIcon("{\"title\":\"Courier\",\"image\":\"lu_shape.png\"}");
    assertTrue(standard.getWidth() > standard.getHeight());
    assertEquals(255, Color.alpha(standard.getPixel(0, 0)));
  }

  @Test
  public void anUnknownOrMistypedShapeKeepsThePicture() throws Exception {
    // A server may send a value a later version adds, or the wrong type.
    for (String shape : new String[] {"\"round\"", "\"Circle\"", "1", "null"}) {
      Bitmap picture =
          largeIcon(
              "{\"title\":\"Courier\",\"image\":\"lu_shape.png\",\"imageShape\":"
                  + shape
                  + "}");
      assertTrue(shape, picture.getWidth() > picture.getHeight());
      assertEquals(shape, 255, Color.alpha(picture.getPixel(0, 0)));
    }
  }

  @Test
  public void circleKeepsTheMiddleSquareInsideACircle() {
    Bitmap source = Bitmap.createBitmap(60, 40, Bitmap.Config.ARGB_8888);
    source.eraseColor(Color.RED);
    // The middle square runs from x 10 to 50: mark it.
    for (int x = 10; x < 50; x++) {
      for (int y = 0; y < 40; y++) source.setPixel(x, y, Color.BLUE);
    }
    Bitmap circle = LiveUpdatesBridge.circleBitmap(source);
    assertEquals(40, circle.getWidth());
    assertEquals(40, circle.getHeight());
    assertEquals(Color.BLUE, circle.getPixel(20, 20));
    assertEquals(Color.BLUE, circle.getPixel(20, 1));
    // Left and right edges: the middle square, not the left of the picture.
    assertEquals(Color.BLUE, circle.getPixel(1, 20));
    assertEquals(Color.BLUE, circle.getPixel(38, 20));
    assertEquals(0, Color.alpha(circle.getPixel(0, 0)));
    assertEquals(0, Color.alpha(circle.getPixel(39, 39)));
  }

  @Test
  public void staleContentKeepsTheShape() throws Exception {
    JSONObject stale =
        LiveUpdatesBridge.staleContent(
            new JSONObject("{\"title\":\"Order\",\"imageShape\":\"circle\"}"),
            new JSONObject("{\"title\":\"Delivered\",\"image\":\"lu_a.png\"}"));
    assertEquals("circle", stale.optString("imageShape"));
  }
}
