package com.t_tech_app.live_updates;

import android.app.Notification;
import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.os.SystemClock;
import android.util.Log;
import android.view.View;
import android.widget.RemoteViews;
import androidx.annotation.Nullable;
import java.io.File;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Iterator;
import java.util.Map;
import java.util.Set;
import org.json.JSONObject;

/**
 * Custom notification layouts ({@code androidLayout} and {@code androidExpandedLayout}: layout
 * resource names of the app), filled by view id name:
 *
 * <ul>
 *   <li>{@code live_update_title}: title
 *   <li>{@code live_update_body}: body (gone without one)
 *   <li>{@code live_update_caption}: caption (gone without one)
 *   <li>{@code live_update_progress}: progress, else how far the time of a countdown with a
 *       start is (gone without either)
 *   <li>{@code live_update_timer}: the timer, as a chronometer (stopped for a paused timer; gone
 *       without one)
 *   <li>{@code live_update_image}: image (gone without one)
 *   <li>{@code live_update_metric_<0-2>_label} and {@code _value}: label and value with its unit
 *       of the metric at that position (a paused timer as its time; gone for a running timer
 *       and without one)
 *   <li>{@code live_update_step_current} and {@code live_update_step_position}: the current
 *       stage's label and "2/4" (gone without two or more stages)
 *   <li>{@code live_update_journey_from}, {@code _to}, {@code _from_detail} and {@code
 *       _to_detail}: the journey (gone without one, the details without their value)
 *   <li>{@code live_update_extra_<key>}: {@code extra[key]} (made visible)
 *   <li>{@code live_update_extra_image_<key>}: {@code extraImages[key]} (made visible)
 * </ul>
 *
 * <p>A layout that cannot be found falls back to the system template with a warning: remote and
 * scheduled posts cannot report errors.
 */
final class LiveUpdatesCustomLayout {
  private static final String LOG_TAG = "live_updates";

  static final String ID_TITLE = "live_update_title";
  static final String ID_BODY = "live_update_body";
  static final String ID_CAPTION = "live_update_caption";
  static final String ID_PROGRESS = "live_update_progress";
  static final String ID_TIMER = "live_update_timer";
  static final String ID_IMAGE = "live_update_image";
  static final String ID_METRIC_PREFIX = "live_update_metric_";
  static final String ID_STEP_CURRENT = "live_update_step_current";
  static final String ID_STEP_POSITION = "live_update_step_position";
  static final String ID_JOURNEY_FROM = "live_update_journey_from";
  static final String ID_JOURNEY_TO = "live_update_journey_to";
  static final String ID_JOURNEY_FROM_DETAIL = "live_update_journey_from_detail";
  static final String ID_JOURNEY_TO_DETAIL = "live_update_journey_to_detail";
  static final String ID_EXTRA_PREFIX = "live_update_extra_";

  /** Metrics with views ({@code live_update_metric_0_label} to {@code _2_value}). */
  static final int MAX_METRICS = 3;
  static final String ID_EXTRA_IMAGE_PREFIX = "live_update_extra_image_";

  /** Prefix of the layouts that remote payloads may use (and that the keep file keeps). */
  static final String REMOTE_PREFIX = "live_update_";

  /** Largest side of a picture in the views: notifications have a size limit. */
  private static final int MAX_IMAGE_PX = 512;

  /** Extra pictures shown at most, as a notification has a size limit. */
  static final int MAX_EXTRA_IMAGES = 4;

  /** Entries kept in the caches below, which payloads can fill with names. */
  private static final int MAX_CACHED = 200;

  /** Resolution of {@code live_update_progress}, whose maximum is set to this. */
  static final int PROGRESS_MAX = 1000;

  /** Resource names Android accepts (and no "pkg:type/name" form of getIdentifier). */
  private static final java.util.regex.Pattern NAME =
      java.util.regex.Pattern.compile("[a-z][a-z0-9_]{0,99}");

  /** Keys of {@code extra} and {@code extraImages} that can be part of a view id name. */
  private static final java.util.regex.Pattern KEY =
      java.util.regex.Pattern.compile("[a-z0-9_]{1,64}");

  /** Warnings logged once per process, by their text. */
  private static final Set<String> warned = new HashSet<>();

  /** View ids by name ({@code 0}: none); the app's resources do not change while it runs. */
  private static final Map<String, Integer> ids = new HashMap<>();

  private LiveUpdatesCustomLayout() {}

  /** Whether the custom layout of {@code content} can be shown (logs why not, once). */
  static boolean found(Context c, JSONObject content, boolean remote) {
    String name = LiveUpdatesBridge.optString(content, "androidLayout");
    return name != null && layout(c, name, remote) != 0;
  }

  /**
   * The collapsed and expanded views for {@code content}, or {@code null} when it has no custom
   * layout or the layout cannot be found (then the system template is used). {@code ended}:
   * the ended or stale look, without progress and running timer (a paused timer stays).
   */
  @Nullable
  static RemoteViews[] views(Context c, JSONObject content, boolean ended, boolean remote) {
    String name = LiveUpdatesBridge.optString(content, "androidLayout");
    if (name == null) return null;
    int collapsed = layout(c, name, remote);
    if (collapsed == 0) return null;
    String expandedName = LiveUpdatesBridge.optString(content, "androidExpandedLayout");
    int expanded = expandedName == null ? collapsed : layout(c, expandedName, remote);
    // A missing expanded layout: the collapsed one there too.
    if (expanded == 0) expanded = collapsed;
    // Never promoted: an ongoing notification in every mode, as documented.
    Images images = new Images(c);
    RemoteViews small = new RemoteViews(c.getPackageName(), collapsed);
    bind(c, small, content, ended, images);
    RemoteViews big;
    if (expanded == collapsed) {
      big = small;
    } else {
      big = new RemoteViews(c.getPackageName(), expanded);
      bind(c, big, content, ended, images);
    }
    return new RemoteViews[] {small, big};
  }

  /**
   * Shows {@code views} in {@code b} inside the system's decoration (app icon, name, time and
   * actions).
   */
  static void apply(Notification.Builder b, RemoteViews[] views) {
    b.setStyle(new Notification.DecoratedCustomViewStyle())
        .setCustomContentView(views[0])
        .setCustomBigContentView(views[1]);
  }

  /**
   * Hides the progress and timer of custom views kept from a shown notification (ended look),
   * keeping the timer if {@code pausedTimer} (it shows a paused timer, which does not run).
   */
  static void hideRunning(Context c, @Nullable RemoteViews views, boolean pausedTimer) {
    if (views == null) return;
    for (String name : new String[] {ID_PROGRESS, ID_TIMER}) {
      if (pausedTimer && ID_TIMER.equals(name)) continue;
      int id = id(c, name);
      if (id == 0) continue;
      if (ID_TIMER.equals(name)) views.setChronometer(id, SystemClock.elapsedRealtime(), null, false);
      views.setViewVisibility(id, View.GONE);
    }
  }

  /**
   * The app's layout {@code name}, or 0 (with a warning). Remote payloads may only name layouts
   * starting with {@code live_update_}: other layouts of the app (or of its libraries) can hold
   * views a notification cannot show, which would make the system reject it.
   */
  private static int layout(Context c, String name, boolean remote) {
    // Names that are not resource names are not logged as given (they may
    // come from a payload).
    if (!NAME.matcher(name).matches()) {
      warnOnce(
          "Custom layout name is not a resource name ("
              + name.length()
              + " characters): showing the system template.");
      return 0;
    }
    if (remote && !name.startsWith(REMOTE_PREFIX)) {
      warnOnce(
          "Custom layout \""
              + name
              + "\": remote payloads can only use layouts whose name starts with "
              + REMOTE_PREFIX
              + "; showing the system template.");
      return 0;
    }
    int res = c.getResources().getIdentifier(name, "layout", c.getPackageName());
    if (res == 0) {
      warnOnce(
          "Custom layout \""
              + name
              + "\" not found: showing the system template. Give the name of a file in"
              + " res/layout without \".xml\", and keep it in release builds (see"
              + " https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/custom-layouts.md#release-builds).");
    }
    return res;
  }

  private static void bind(
      Context c, RemoteViews v, JSONObject content, boolean ended, Images images) {
    int title = id(c, ID_TITLE);
    if (title != 0) v.setTextViewText(title, content.optString("title"));

    int body = id(c, ID_BODY);
    if (body != 0) {
      String text = LiveUpdatesBridge.optString(content, "body");
      if (text == null || text.isEmpty()) {
        v.setViewVisibility(body, View.GONE);
      } else {
        v.setTextViewText(body, text);
        v.setViewVisibility(body, View.VISIBLE);
      }
    }

    int caption = id(c, ID_CAPTION);
    if (caption != 0) {
      Object text = content.opt("caption");
      if (!(text instanceof String) || ((String) text).isEmpty()) {
        v.setViewVisibility(caption, View.GONE);
      } else {
        v.setTextViewText(caption, (String) text);
        v.setViewVisibility(caption, View.VISIBLE);
      }
    }

    int progress = id(c, ID_PROGRESS);
    if (progress != 0) {
      // Without a progress, how far the time of a countdown with a start is.
      double p =
          content.has("progress") && !content.isNull("progress")
              ? content.optDouble("progress", Double.NaN)
              : LiveUpdatesBridge.timerProgress(content, System.currentTimeMillis());
      if (ended || Double.isNaN(p) || Double.isInfinite(p)) {
        v.setViewVisibility(progress, View.GONE);
      } else {
        int value = (int) Math.round(Math.max(0, Math.min(p, 1)) * PROGRESS_MAX);
        v.setProgressBar(progress, PROGRESS_MAX, value, false);
        v.setViewVisibility(progress, View.VISIBLE);
      }
    }

    int timer = id(c, ID_TIMER);
    if (timer != 0) {
      // A paused timer does not run, so it stays when ended, as on iOS.
      long paused = LiveUpdatesBridge.pausedTimerMillis(content);
      long target = ended || paused >= 0 ? 0 : timerTarget(content);
      if (paused >= 0) {
        // A stopped chronometer. It works out its text from its base each time the
        // notification is drawn again, so the paused time is set as its text last.
        v.setChronometer(timer, SystemClock.elapsedRealtime() - paused, null, false);
        v.setChronometerCountDown(timer, false);
        v.setTextViewText(timer, LiveUpdatesBridge.pausedTimerText(paused));
        v.setViewVisibility(timer, View.VISIBLE);
      } else if (target == 0) {
        v.setChronometer(timer, SystemClock.elapsedRealtime(), null, false);
        v.setViewVisibility(timer, View.GONE);
      } else {
        boolean countdown = isTime(content.optDouble("timerEnd", Double.NaN));
        // A chronometer counts from a base in the elapsed realtime clock.
        long base = SystemClock.elapsedRealtime() + (target - System.currentTimeMillis());
        v.setChronometer(timer, base, null, true);
        v.setChronometerCountDown(timer, countdown);
        v.setViewVisibility(timer, View.VISIBLE);
      }
    }

    int image = id(c, ID_IMAGE);
    if (image != 0) {
      Bitmap bitmap = images.get(LiveUpdatesBridge.optString(content, "image"));
      if (bitmap == null) {
        v.setViewVisibility(image, View.GONE);
      } else {
        v.setImageViewBitmap(image, bitmap);
        v.setViewVisibility(image, View.VISIBLE);
      }
    }

    org.json.JSONArray metrics = content.optJSONArray("metrics");
    for (int i = 0; i < MAX_METRICS; i++) {
      JSONObject m = metrics == null ? null : metrics.optJSONObject(i);
      String value = m == null ? null : LiveUpdatesBridge.metricText(m);
      String label = value == null ? null : m.optString("label");
      text(c, v, ID_METRIC_PREFIX + i + "_label", label);
      text(c, v, ID_METRIC_PREFIX + i + "_value", value);
    }

    JSONObject steps = content.optJSONObject("steps");
    java.util.List<String> labels =
        steps == null ? java.util.Collections.emptyList() : LiveUpdatesBridge.stepLabels(steps);
    boolean hasSteps = labels.size() >= 2;
    int current = hasSteps ? Math.max(0, Math.min(steps.optInt("current", 0), labels.size() - 1)) : 0;
    text(c, v, ID_STEP_CURRENT, hasSteps ? labels.get(current) : null);
    text(c, v, ID_STEP_POSITION, hasSteps ? (current + 1) + "/" + labels.size() : null);

    JSONObject journey = content.optJSONObject("journey");
    String from = journey == null ? null : LiveUpdatesBridge.optString(journey, "from");
    String to = journey == null ? null : LiveUpdatesBridge.optString(journey, "to");
    boolean hasJourney = from != null && to != null && !from.isEmpty() && !to.isEmpty();
    text(c, v, ID_JOURNEY_FROM, hasJourney ? from : null);
    text(c, v, ID_JOURNEY_TO, hasJourney ? to : null);
    text(
        c,
        v,
        ID_JOURNEY_FROM_DETAIL,
        hasJourney ? LiveUpdatesBridge.optString(journey, "fromDetail") : null);
    text(
        c, v, ID_JOURNEY_TO_DETAIL, hasJourney ? LiveUpdatesBridge.optString(journey, "toDetail") : null);

    JSONObject extra = content.optJSONObject("extra");
    for (Iterator<String> it = extra == null ? null : extra.keys(); it != null && it.hasNext(); ) {
      String key = it.next();
      Object value = extra.opt(key);
      if (!(value instanceof String)) continue;
      if (!KEY.matcher(key).matches()) {
        warnOnce("An extra key is not a-z, 0-9 and _ only (" + key.length() + " characters): not shown.");
        continue;
      }
      // live_update_extra_image_<key> is the ImageView of extraImages: text
      // there would make the system reject the notification.
      if (key.startsWith("image_")) {
        warnOnce("extra \"" + key + "\": keys starting with image_ are not shown.");
        continue;
      }
      int id = id(c, ID_EXTRA_PREFIX + key);
      if (id == 0) continue;
      v.setTextViewText(id, (String) value);
      v.setViewVisibility(id, View.VISIBLE);
    }

    JSONObject extraImages = content.optJSONObject("extraImages");
    int pictures = 0;
    for (Iterator<String> it = extraImages == null ? null : extraImages.keys();
        it != null && it.hasNext() && pictures < MAX_EXTRA_IMAGES; ) {
      String key = it.next();
      if (!KEY.matcher(key).matches()) {
        warnOnce(
            "An extraImages key is not a-z, 0-9 and _ only ("
                + key.length()
                + " characters): not shown.");
        continue;
      }
      int id = id(c, ID_EXTRA_IMAGE_PREFIX + key);
      if (id == 0) continue;
      Bitmap bitmap = images.get(LiveUpdatesBridge.optString(extraImages, key));
      if (bitmap == null) continue;
      v.setImageViewBitmap(id, bitmap);
      v.setViewVisibility(id, View.VISIBLE);
      pictures++;
    }
  }

  /**
   * Sets view {@code name} to {@code text}, cut as in the notification text, or hides it when the
   * text is null or empty.
   */
  private static void text(Context c, RemoteViews v, String name, @Nullable String text) {
    int id = id(c, name);
    if (id == 0) return;
    if (text == null || text.isEmpty()) {
      v.setViewVisibility(id, View.GONE);
    } else {
      v.setTextViewText(id, LiveUpdatesBridge.clip(text));
      v.setViewVisibility(id, View.VISIBLE);
    }
  }

  /**
   * When the timer counts to or from (epoch ms): the end of a countdown that is not over, else
   * the start of a stopwatch; 0 for none.
   */
  private static long timerTarget(JSONObject content) {
    double end = content.optDouble("timerEnd", Double.NaN);
    if (isTime(end)) {
      long ms = (long) (end * 1000);
      // A countdown that is over would show below zero: no timer then.
      return ms > System.currentTimeMillis() ? ms : 0;
    }
    double start = content.optDouble("timerStart", Double.NaN);
    return isTime(start) ? (long) (start * 1000) : 0;
  }

  private static boolean isTime(double seconds) {
    return !Double.isNaN(seconds) && !Double.isInfinite(seconds) && Math.abs(seconds) < 1e11;
  }

  /** The app's view id {@code name}, or 0. */
  static int id(Context c, String name) {
    synchronized (ids) {
      Integer cached = ids.get(name);
      if (cached != null) return cached;
      int id = c.getResources().getIdentifier(name, "id", c.getPackageName());
      if (ids.size() >= MAX_CACHED) ids.clear();
      ids.put(name, id);
      return id;
    }
  }

  private static void warnOnce(String message) {
    synchronized (warned) {
      if (warned.contains(message)) return;
      if (warned.size() >= MAX_CACHED) warned.clear();
      warned.add(message);
    }
    Log.w(LOG_TAG, message);
  }

  /** Forgets cached ids and logged warnings (tests). */
  static void reset() {
    synchronized (ids) {
      ids.clear();
    }
    synchronized (warned) {
      warned.clear();
    }
  }

  /** The picture at {@code path}, scaled down to at most {@link #MAX_IMAGE_PX}, or null. */
  @Nullable
  static Bitmap decode(String path) {
    BitmapFactory.Options bounds = new BitmapFactory.Options();
    bounds.inJustDecodeBounds = true;
    BitmapFactory.decodeFile(path, bounds);
    int longest = Math.max(bounds.outWidth, bounds.outHeight);
    if (longest <= 0) return null;
    BitmapFactory.Options options = new BitmapFactory.Options();
    options.inSampleSize = 1;
    while (longest / options.inSampleSize > MAX_IMAGE_PX) options.inSampleSize *= 2;
    return BitmapFactory.decodeFile(path, options);
  }

  /** Stored pictures by file name, decoded once for both layouts. */
  private static final class Images {
    private final Context c;
    private final Map<String, Bitmap> decoded = new HashMap<>();

    Images(Context c) {
      this.c = c;
    }

    @Nullable
    Bitmap get(@Nullable String name) {
      // A file name in the image directory only.
      if (name == null || name.isEmpty() || name.contains("/") || name.startsWith(".")) {
        return null;
      }
      if (decoded.containsKey(name)) return decoded.get(name);
      File file = LiveUpdatesBridge.imageFile(c, name);
      Bitmap bitmap = null;
      try {
        // Such as a file removed since: nothing to show.
        if (file.isFile()) bitmap = decode(file.getPath());
      } catch (OutOfMemoryError e) {
        // Too large to show.
      }
      decoded.put(name, bitmap);
      return bitmap;
    }
  }
}
