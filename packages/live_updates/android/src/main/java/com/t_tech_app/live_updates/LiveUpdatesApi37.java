package com.t_tech_app.live_updates;

import android.app.Notification;
import android.content.Context;
import android.os.Build;
import android.text.SpannableString;
import android.text.Spanned;
import androidx.annotation.ChecksSdkIntAtLeast;
import androidx.annotation.Nullable;
import androidx.annotation.RequiresApi;
import java.lang.reflect.Constructor;
import java.lang.reflect.Method;
import java.time.Duration;
import java.time.Instant;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONArray;
import org.json.JSONObject;

/**
 * Android 17 (API 37) notification features: {@code MetricStyle} and semantic
 * colors.
 *
 * <p>Called through reflection so the plugin keeps compiling against the
 * same SDK as Flutter apps by default. Every method returns {@code false} or
 * its input unchanged when the API is missing, and the caller falls back to
 * the Android 16 layout.
 */
final class LiveUpdatesApi37 {
  private static final String TAG = "LiveUpdates";

  // Notification.SEMANTIC_STYLE_* and Metric.TimeDifference.FORMAT_CHRONOMETER.
  private static final int SEMANTIC_INFO = 1;
  private static final int SEMANTIC_SAFE = 2;
  private static final int SEMANTIC_CAUTION = 3;
  private static final int SEMANTIC_DANGER = 4;
  private static final int FORMAT_CHRONOMETER = 2;
  private static final int MAX_METRICS = 3;
  private static final int MAX_TEXT = 64;

  private LiveUpdatesApi37() {}

  @ChecksSdkIntAtLeast(api = 37)
  static boolean available() {
    return Build.VERSION.SDK_INT >= 37;
  }

  /** {@code SEMANTIC_STYLE_*} for a Dart {@code LiveUpdateSemanticStyle} name, or 0. */
  static int semanticStyle(@Nullable String name) {
    if (name == null) return 0;
    switch (name) {
      case "info":
        return SEMANTIC_INFO;
      case "safe":
        return SEMANTIC_SAFE;
      case "caution":
        return SEMANTIC_CAUTION;
      case "danger":
        return SEMANTIC_DANGER;
      default:
        return 0;
    }
  }

  /** {@code text} with a semantic style annotation over its whole length. */
  static CharSequence styledText(Context c, String text, int style) {
    if (!available() || style == 0 || text.isEmpty()) return text;
    try {
      Object span =
          Notification.class
              .getMethod("createSemanticStyleAnnotation", int.class)
              .invoke(null, style);
      SpannableString styled = new SpannableString(text);
      styled.setSpan(span, 0, text.length(), Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
      return styled;
    } catch (ReflectiveOperationException | RuntimeException e) {
      warn(c, "Semantic style unavailable", e);
      return text;
    }
  }

  /** Sets the semantic style of a progress segment. */
  static void styleSegment(Context c, Notification.ProgressStyle.Segment segment, int style) {
    if (!available() || style == 0) return;
    try {
      segment.getClass().getMethod("setSemanticStyle", int.class).invoke(segment, style);
    } catch (ReflectiveOperationException | RuntimeException e) {
      warn(c, "Semantic style unavailable", e);
    }
  }

  /** Sets the semantic style of a progress point. */
  static void stylePoint(Context c, Notification.ProgressStyle.Point point, int style) {
    if (!available() || style == 0) return;
    try {
      point.getClass().getMethod("setSemanticStyle", int.class).invoke(point, style);
    } catch (ReflectiveOperationException | RuntimeException e) {
      warn(c, "Semantic style unavailable", e);
    }
  }

  /**
   * Sets a {@code MetricStyle} built from {@code metrics} (the JSON written
   * by the Dart {@code LiveUpdateMetric}). Returns false when nothing was set.
   */
  static boolean setMetricStyle(
      Context c, Notification.Builder b, @Nullable JSONArray metrics, int criticalIndex) {
    return setMetricStyle(c, b, metrics, criticalIndex, null);
  }

  /**
   * As {@link #setMetricStyle(Context, Notification.Builder, JSONArray, int)}, and adds to {@code
   * shown} the index in {@code metrics} of each metric that the style shows.
   */
  static boolean setMetricStyle(
      Context c,
      Notification.Builder b,
      @Nullable JSONArray metrics,
      int criticalIndex,
      @Nullable List<Integer> shown) {
    if (!available() || metrics == null || metrics.length() == 0) return false;
    List<Integer> accepted = new ArrayList<>();
    try {
      Class<?> valueClass = Class.forName("android.app.Notification$Metric$MetricValue");
      Class<?> metricClass = Class.forName("android.app.Notification$Metric");
      Class<?> styleClass = Class.forName("android.app.Notification$MetricStyle");
      Constructor<?> metricCtor =
          metricClass.getConstructor(valueClass, CharSequence.class, int.class);
      Object style = styleClass.getConstructor().newInstance();
      Method add = styleClass.getMethod("addMetric", metricClass);
      int count = 0;
      int critical = -1;
      // The system shows at most three; ignore the rest of a remote payload.
      for (int i = 0; i < metrics.length() && count < MAX_METRICS; i++) {
        JSONObject m = metrics.optJSONObject(i);
        if (m == null) continue;
        // A bad entry (rejected by the platform) is skipped, not the whole style.
        try {
          Object value = metricValue(m);
          if (value == null) continue;
          add.invoke(
              style,
              metricCtor.newInstance(
                  value,
                  clip(m.optString("label")),
                  semanticStyle(LiveUpdatesBridge.optString(m, "semanticStyle"))));
        } catch (java.lang.reflect.InvocationTargetException e) {
          warn(c, "Metric rejected", e);
          continue;
        }
        if (i == criticalIndex) critical = count;
        accepted.add(i);
        count++;
      }
      if (count == 0) return false;
      if (critical >= 0) {
        styleClass.getMethod("setCriticalMetric", int.class).invoke(style, critical);
      }
      b.setStyle((Notification.Style) style);
      if (shown != null) shown.addAll(accepted);
      return true;
    } catch (ReflectiveOperationException | RuntimeException e) {
      warn(c, "MetricStyle unavailable", e);
      return false;
    }
  }

  @Nullable
  @RequiresApi(37)
  private static Object metricValue(JSONObject m) throws ReflectiveOperationException {
    String unit = clip(LiveUpdatesBridge.optString(m, "unit"));
    String type = m.optString("type");
    // Remote payloads may carry anything: numbers must be JSON numbers.
    Object raw = m.opt("value");
    boolean number = raw instanceof Number;
    switch (type) {
      case "integer":
        if (!number) return null;
        long whole =
            Math.max(Integer.MIN_VALUE, Math.min(Integer.MAX_VALUE, ((Number) raw).longValue()));
        return Class.forName("android.app.Notification$Metric$FixedInt")
            .getConstructor(int.class, CharSequence.class)
            .newInstance((int) whole, unit);
      case "decimal":
        {
          int digits = Math.max(0, Math.min(m.optInt("fractionDigits", 1), 6));
          if (!number) return null;
          float value = ((Number) raw).floatValue();
          if (Float.isNaN(value) || Float.isInfinite(value)) return null;
          return Class.forName("android.app.Notification$Metric$FixedFloat")
              .getConstructor(float.class, CharSequence.class, int.class, int.class)
              .newInstance(value, unit, 0, digits);
        }
      case "text":
        return Class.forName("android.app.Notification$Metric$FixedText")
            .getConstructor(CharSequence.class, CharSequence.class)
            .newInstance(clip(m.optString("value")), unit);
      case "timer":
      case "stopwatch":
        {
          if (!number) return null;
          Class<?> c = Class.forName("android.app.Notification$Metric$TimeDifference");
          String factory = type.equals("timer") ? "forTimer" : "forStopwatch";
          return c.getMethod(factory, Instant.class, int.class)
              .invoke(null, Instant.ofEpochMilli(m.optLong("value")), FORMAT_CHRONOMETER);
        }
      case "pausedTimer":
      case "pausedStopwatch":
        {
          if (!number) return null;
          Class<?> c = Class.forName("android.app.Notification$Metric$TimeDifference");
          String factory = type.equals("pausedTimer") ? "forPausedTimer" : "forPausedStopwatch";
          return c.getMethod(factory, Duration.class, int.class)
              .invoke(null, Duration.ofMillis(Math.max(0, m.optLong("value"))), FORMAT_CHRONOMETER);
        }
      default:
        return null;
    }
  }

  @Nullable
  private static String clip(@Nullable String text) {
    if (text == null || text.length() <= MAX_TEXT) return text;
    int end = Character.isHighSurrogate(text.charAt(MAX_TEXT - 1)) ? MAX_TEXT - 1 : MAX_TEXT;
    return text.substring(0, end);
  }

  /** Messages already logged. */
  private static final java.util.Set<String> warned =
      java.util.Collections.synchronizedSet(new java.util.HashSet<>());

  /**
   * Logs the first failure of each kind ({@code message}) only, so a missing API does not log on
   * every post and a failure of another API is still logged.
   */
  private static void warn(Context c, String message, Throwable e) {
    if (!warned.add(message)) return;
    LiveUpdatesBridge.logWarning(c, TAG, message, e);
  }
}
