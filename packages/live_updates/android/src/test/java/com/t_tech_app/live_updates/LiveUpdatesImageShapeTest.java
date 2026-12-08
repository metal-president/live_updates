package com.t_tech_app.live_updates;

import static org.junit.Assert.assertEquals;

import android.graphics.Bitmap;
import android.graphics.Color;
import org.json.JSONObject;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;
import org.robolectric.annotation.GraphicsMode;

/** LiveUpdateContent.imageShape: the large icon cut to a circle. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 36)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
public class LiveUpdatesImageShapeTest {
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
