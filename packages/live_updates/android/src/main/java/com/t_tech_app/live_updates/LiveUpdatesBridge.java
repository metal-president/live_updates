package com.t_tech_app.live_updates;

import android.Manifest;
import android.app.Activity;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.net.Uri;
import android.content.pm.PackageManager;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.drawable.Icon;
import android.os.Build;
import android.os.SystemClock;
import android.provider.Settings;
import android.service.notification.StatusBarNotification;
import android.util.Log;
import androidx.annotation.Keep;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.annotation.RequiresApi;
import io.flutter.FlutterInjector;
import java.io.IOException;
import java.io.InputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.HashMap;
import java.util.HashSet;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.UUID;
import org.json.JSONException;
import org.json.JSONObject;

/**
 * Java surface over Android notifications, consumed from Dart through JNIgen.
 *
 * <p>Content is exchanged as the same JSON used on iOS ({@code title, body,
 * progress, icon, androidSmallIcon, route, image, actions, metrics, criticalMetric, steps,
 * journey, publicContent, extra, extraImages}) plus Android options: {@code channelId, channelName,
 * shortCriticalText, colorArgb, whenEpochMillis, showChronometer, androidMode,
 * bodySemanticStyle, progressSemanticStyle, progressSegments, progressPoints,
 * progressTrackerIcon, timeoutAfterMillis, alert, androidLockScreenVisibility,
 * androidSeparator, androidLayout, androidExpandedLayout} and the timer
 * ({@code timerStart} and/or {@code timerEnd}, seconds since 1970, or {@code timerPaused}, the
 * seconds a paused timer shows). On Android 16+ progress uses
 * {@link Notification.ProgressStyle} and promotion to a Live Update is
 * requested (shown on builds that support promoted notifications, Android 16
 * QPR1 and later); Android 17 shows {@code metrics} with {@code MetricStyle}
 * instead (see {@link LiveUpdatesApi37}). Older versions get a regular ongoing
 * notification with a progress bar. A custom layout ({@code androidLayout}, see {@link
 * LiveUpdatesCustomLayout}) replaces the system template and is never promoted.
 */
@Keep
public final class LiveUpdatesBridge {
  // Intent actions and extras, and the names of stored data, keep the
  // package's former name (com.ttechapp), so that intents and data of
  // earlier versions still work after an update.

  /** Intent extra carrying the tap route. */
  public static final String EXTRA_ROUTE = "com.ttechapp.live_updates.ROUTE";

  static final String EXTRA_UPDATE_ID = "com.ttechapp.live_updates.UPDATE_ID";
  static final String EXTRA_ACTION_ID = "com.ttechapp.live_updates.ACTION_ID";

  /** Intent extra of a tap on an update with a key (on Android its id). */
  static final String EXTRA_TAP_KEYED = "com.ttechapp.live_updates.TAP_KEYED";

  static final String TAG_PREFIX = "live_updates/";

  /** Manifest meta-data naming the drawable used when no icon is given. */
  static final String DEFAULT_ICON_META = "com.t_tech_app.live_updates.default_icon";

  /** The former name of {@link #DEFAULT_ICON_META}, still read when that one is not set. */
  static final String FORMER_DEFAULT_ICON_META = "com.ttechapp.live_updates.default_icon";

  private static final String LOG_TAG = "live_updates";

  /** Resource id of the default icon, resolved once per engine attach (0: not yet). */
  private static volatile int defaultIconRes;

  /** Longest side of an asset small icon: 24 dp at xxxhdpi. */
  private static final int SMALL_ICON_PX = 96;

  /** Longest side of an asset progress tracker icon. */
  private static final int TRACKER_ICON_PX = 128;
  static final int NOTIFICATION_ID = 0x4C55; // "LU"
  static final int PERMISSION_REQUEST_CODE = 0x4C55;

  /** Receives taps as JSON: {@code {"update","key","route"}}. */
  @Keep
  public interface RouteListener {
    void onRoute(@NonNull String tap);
  }

  /** Receives lifecycle events as {@code "<event>:<id>"}. */
  @Keep
  public interface EventListener {
    void onEvent(@NonNull String event);
  }

  /**
   * Receives button presses as JSON: {@code {"id","update","action","key","at","openApp"}}
   * ({@code at}: epoch ms).
   */
  @Keep
  public interface ActionListener {
    void onAction(@NonNull String press);
  }

  /** Receives the result of {@link #requestPermission}. */
  @Keep
  public interface ResultListener {
    void onResult(boolean granted);
  }

  @Nullable static Context context;
  @Nullable static Activity activity;
  // Listeners belong to the Dart isolate of one engine (by engine id) and are
  // dropped when that engine detaches, so nothing is sent to a dead isolate.
  // Taps and lifecycle events go to every engine that listens, so a
  // background engine does not take them from the app's engine.
  private static final Map<Long, RouteListener> routeListeners = new java.util.LinkedHashMap<>();
  private static final Map<Long, EventListener> eventListeners = new java.util.LinkedHashMap<>();
  private static final Set<String> known = new LinkedHashSet<>();
  /** Callers waiting for the permission prompt that is showing. */
  private static final List<ResultListener> permissionListeners = new ArrayList<>();
  /** Taps that no app engine has taken yet, oldest first. Guarded by actionLock. */
  private static final List<String> pendingTaps = new ArrayList<>();

  private static final int MAX_PENDING_TAPS = 16;

  /** The tap that started the app's activity, and whether Dart read it. Guarded by actionLock. */
  @Nullable private static String launchTap;

  private static boolean launchTapRead;

  /** The app engines that read the launch tap. Guarded by actionLock. */
  private static final Set<Long> launchTapReaders = new java.util.HashSet<>();

  /** The engine of the app's activity when the launch tap was set up. Guarded by actionLock. */
  @Nullable private static Long launchEngine;

  /**
   * Engines that run the background action handler: they get events as they happen, but not the
   * starts and taps kept for the app's engine. Guarded by actionLock.
   */
  private static final Set<Long> backgroundEngines = new java.util.HashSet<>();

  /** Starts that no app engine has taken yet, oldest first. Guarded by actionLock. */
  private static final List<String> keptStarts = new ArrayList<>();

  private static final int MAX_KEPT_STARTS = 64;
  @Nullable private static volatile ActionListener actionListener;
  private static long actionEngine;
  /**
   * Updates whose presses Dart takes; {@code null} for all ({@code onAction}).
   * Other presses stay queued for the background handler.
   */
  @Nullable private static Set<String> actionFilter;
  /**
   * Updates whose presses wait for Dart; {@code null} for all. Paused listeners (such as an {@code
   * await for} loop busy with the previous press) hold them: they stay queued, also from the
   * background handler, until the listener resumes or stops.
   */
  @Nullable private static Set<String> actionHeld = java.util.Collections.emptySet();
  private static final Object actionLock = new Object();

  /**
   * Serializes every operation that changes which live updates are shown or what is known about
   * them: start, update, startOrUpdate, end, endAll, remote payloads, the endAt alarm and removal
   * broadcasts, and schedules (set, moved, cancelled, due, set again). Each one reads the shown
   * state, removal tokens and dismissals before it posts or cancels. Most calls come on the main
   * thread (receivers, and Dart on a Flutter engine's own isolate, which runs there by default),
   * but not all: Dart from a spawned isolate, Dart in an app that turned the merged platform thread
   * off, or Java on a messaging service's worker thread. Taken before any other lock of this class
   * and of LiveUpdatesScheduler; re-entrant, as an operation can lead to another (endAll ends each
   * update). Events are emitted while it is held: listeners are asynchronous, so none of them runs
   * here or blocks. Queries (such as stateOf, activeIds, keyForId) do not take it, so they can see
   * an operation of another thread half done.
   */
  static final Object stateLock = new Object();

  private static final String PREF_DISMISSED = "dismissedIds";
  private static final String PREF_REMOVAL_TOKENS = "removalTokens";
  private static final String PREF_INTENT_TOKEN = "intentToken";
  private static final String PREF_BG_DISPATCHER = "backgroundDispatcher";
  private static final String PREF_BG_HANDLER = "backgroundHandler";
  static final String EXTRA_TOKEN = "com.ttechapp.live_updates.TOKEN";

  /**
   * NotificationManager updates its active list asynchronously, so recent
   * posts and cancels are tracked here for a short while (id -> uptime ms).
   */
  private static final Map<String, Long> recentlyPosted = new HashMap<>();
  private static final Map<String, Long> recentlyEnded = new HashMap<>();
  private static final long RECENT_MS = 3000;

  private LiveUpdatesBridge() {}

  /** Whether notifications can be shown. */
  public static boolean isSupported() {
    Context c = context;
    return c != null && manager(c).areNotificationsEnabled();
  }

  /** Whether this app may post promoted notifications (Live Updates; the user can turn it off). */
  public static boolean canPostPromotedNotifications() {
    Context c = context;
    if (c == null || Build.VERSION.SDK_INT < 36) return false;
    return manager(c).canPostPromotedNotifications();
  }

  /**
   * Whether the system promoted the shown live update {@code id} to a Live
   * Update ({@code Notification.FLAG_PROMOTED_ONGOING}). This is the system's
   * actual decision, which also depends on the promotion requirements, the
   * user's settings and device maker criteria, unlike {@code
   * canPostPromotedNotifications()}. It reflects the notification as the
   * system currently lists it: the system decides on promotion after posting
   * and updates its list asynchronously, so this may be {@code false} for a
   * moment after a start or update. {@code false} below Android 16, when not
   * attached, or when {@code id} is not shown.
   */
  public static boolean isPromoted(@NonNull String id) {
    Context c = context;
    if (c == null || Build.VERSION.SDK_INT < 36) return false;
    // Ended in this process: the system may still list it for a moment, as
    // in activeIds().
    long now = SystemClock.uptimeMillis();
    synchronized (recentlyPosted) {
      recentlyEnded.values().removeIf(t -> now - t > RECENT_MS);
      if (recentlyEnded.containsKey(id)) return false;
    }
    for (StatusBarNotification n : manager(c).getActiveNotifications()) {
      if (n.getId() == NOTIFICATION_ID && (TAG_PREFIX + id).equals(n.getTag())) {
        return (n.getNotification().flags & Notification.FLAG_PROMOTED_ONGOING) != 0;
      }
    }
    return false;
  }

  /**
   * Requests the notification permission (Android 13+). {@code listener} is
   * called with the result; immediately when no prompt is needed.
   */
  public static void requestPermission(@NonNull ResultListener listener) {
    Context c = context;
    Activity a = activity;
    if (c == null) {
      listener.onResult(false);
      return;
    }
    if (Build.VERSION.SDK_INT < 33
        || c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
            == PackageManager.PERMISSION_GRANTED) {
      listener.onResult(manager(c).areNotificationsEnabled());
      return;
    }
    if (a == null) {
      listener.onResult(false);
      return;
    }
    synchronized (permissionListeners) {
      permissionListeners.add(listener);
      // A prompt is already showing: this caller gets its result too.
      if (permissionListeners.size() > 1) return;
    }
    a.runOnUiThread(
        () ->
            a.requestPermissions(
                new String[] {Manifest.permission.POST_NOTIFICATIONS}, PERMISSION_REQUEST_CODE));
  }

  /** Completes every waiting {@link #requestPermission} call. */
  static void permissionResult(boolean granted) {
    List<ResultListener> listeners;
    synchronized (permissionListeners) {
      listeners = new ArrayList<>(permissionListeners);
      permissionListeners.clear();
    }
    for (ResultListener l : listeners) l.onResult(granted);
  }

  /**
   * Whether the user turned off the channel the content posts to ({@code remote}: from a remote
   * payload, see {@link #channelId}).
   */
  private static boolean channelBlocked(Context c, String json, boolean remote) {
    if (Build.VERSION.SDK_INT < 26) return false;
    String channelId = DEFAULT_CHANNEL;
    try {
      channelId = channelId(c, new JSONObject(json), remote);
    } catch (JSONException e) {
      // Reported by post().
    }
    NotificationChannel channel = manager(c).getNotificationChannel(channelId);
    if (channel == null) return false;
    if (channel.getImportance() == NotificationManager.IMPORTANCE_NONE) return true;
    // The user can also turn off the channel's group (Android 9+).
    if (Build.VERSION.SDK_INT >= 28 && channel.getGroup() != null) {
      android.app.NotificationChannelGroup group =
          manager(c).getNotificationChannelGroup(channel.getGroup());
      return group != null && group.isBlocked();
    }
    return false;
  }

  /** Completes waiting permission requests with the current state. */
  static void permissionPromptGone() {
    Context c = context;
    boolean granted =
        c != null
            && (Build.VERSION.SDK_INT < 33
                || c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                    == PackageManager.PERMISSION_GRANTED)
            && manager(c).areNotificationsEnabled();
    permissionResult(granted);
  }

  /**
   * Fails, as iOS does when Live Activities are turned off, when nothing could be shown:
   * notifications are turned off for the app or for the channel of {@code json}.
   */
  private static void requireShowable(Context c, String json) {
    String reason = notShowableReason(c, json);
    if (reason != null) throw new NotShowableException(reason);
  }

  /** Thrown when notifications are turned off for the app or for the channel. */
  static final class NotShowableException extends IllegalStateException {
    NotShowableException(String message) {
      super(message);
    }

    // The message Dart shows, as before this class existed.
    @Override
    public String toString() {
      return "java.lang.IllegalStateException: " + getMessage();
    }
  }

  /** Thrown when the update to change no longer runs (see {@link #failureReason}). */
  static final class NotRunningException extends IllegalStateException {
    NotRunningException(String message) {
      super(message);
    }

    // The message Dart shows, as for other failures.
    @Override
    public String toString() {
      return "java.lang.IllegalStateException: " + getMessage();
    }
  }

  /**
   * Why {@code t}, thrown by a call of this class, failed: {@code "disabled"} when notifications
   * are turned off for the app or for the channel, {@code "ended"} when the update to change no
   * longer runs (it ended, the user dismissed it or the system no longer lists it), else {@code
   * "other"}. Dart maps it to LiveUpdateFailure.
   */
  @NonNull
  public static String failureReason(@NonNull Throwable t) {
    if (t instanceof NotShowableException) return "disabled";
    if (t instanceof NotRunningException) return "ended";
    return "other";
  }

  /** Why nothing posted with {@code json} could be shown, or {@code null}. */
  @Nullable
  private static String notShowableReason(Context c, String json) {
    return notShowableReason(c, json, false);
  }

  /** As above; {@code remote}: {@code json} comes from a remote payload. */
  @Nullable
  private static String notShowableReason(Context c, String json, boolean remote) {
    if (!manager(c).areNotificationsEnabled()) return "Notifications are turned off for this app";
    if (channelBlocked(c, json, remote)) {
      return "The notification channel of this live update is turned off";
    }
    return null;
  }

  /** Posts a new live update and returns its id. */
  @NonNull
  public static String start(@NonNull String json) throws JSONException {
    synchronized (stateLock) {
      String id = UUID.randomUUID().toString();
      Content content = new Content(requireContext(), id, json);
      nameChannel(requireContext(), json);
      requireShowable(requireContext(), json);
      post(content, false, false);
      return id;
    }
  }

  /**
   * Posts or replaces the live update whose id is {@code key}, and returns {@code key}; {@code
   * null} when the user dismissed it (nothing is shown). Keys share the id namespace with remote
   * payloads ({@code live_updates_id}).
   */
  @Nullable
  public static String startOrUpdate(@NonNull String key, @NonNull String json)
      throws JSONException {
    synchronized (stateLock) {
      return startOrUpdate(key, json, true);
    }
  }

  /**
   * {@code strict}: fail when nothing could be shown (calls from Dart), also for a key that is
   * already shown; a schedule whose time comes while notifications are off posts nothing, as
   * before.
   */
  @Nullable
  static String startOrUpdate(String key, String json, boolean strict) throws JSONException {
    synchronized (stateLock) {
      Context c = requireContext();
      Content content = new Content(c, key, json);
      if (strict) nameChannel(c, json);
      // A key the user dismissed stays hidden until the app ends it, calls endAll with
      // forgetDismissed or a remote start comes for it.
      if (isDismissed(c, key)) return null;
      // Nothing can be shown: fail, as start() and update() do. A schedule
      // posts nothing then, so no update is reported started.
      if (strict) {
        requireShowable(c, json);
      } else if (!isShown(key)) {
        String reason = notShowableReason(c, json);
        if (reason != null) {
          Log.w(LOG_TAG, "A scheduled live update was not shown: " + reason);
          return key;
        }
      }
      post(content, false, true);
      return key;
    }
  }

  /**
   * Key of the shown live update {@code id}: its id when it was started with
   * a key (startOrUpdate or a remote payload), else {@code null}.
   */
  @Nullable
  public static String keyForId(@NonNull String id) {
    return keyFor(context, id);
  }

  /** {@link #keyForId}, with the context of the caller (a receiver may run before an engine). */
  @Nullable
  private static String keyFor(@Nullable Context c, String id) {
    // Posted in this process: known right away (the system lists a new
    // notification only after a moment).
    synchronized (keyedIds) {
      if (keyedIds.contains(id)) return id;
    }
    if (c == null) return null;
    // After a process restart: the marker on the shown notification.
    for (android.service.notification.StatusBarNotification n :
        manager(c).getActiveNotifications()) {
      if (n.getId() == NOTIFICATION_ID && (TAG_PREFIX + id).equals(n.getTag())) {
        return n.getNotification().extras.getBoolean(EXTRA_KEYED, false) ? id : null;
      }
    }
    return null;
  }

  /**
   * Ids posted with a key in this process, while running or kept as an ended notification (the
   * system lists either only after a moment).
   */
  private static final Set<String> keyedIds = new java.util.HashSet<>();

  /** Notification extra marking updates whose id is an app or server key. */
  private static final String EXTRA_KEYED = "com.ttechapp.live_updates.KEYED";

  /** {@code key} if a live update with that id is shown, else {@code null}. */
  @Nullable
  public static String idForKey(@NonNull String key) {
    return isShown(key) ? key : null;
  }

  /**
   * {@code key} if a live update with that id is shown, running or ended (the notification kept
   * after the end), else {@code null}.
   */
  @Nullable
  public static String idForKeyIncludingEnded(@NonNull String key) {
    return isShownOrEnded(stateOf(key)) ? key : null;
  }

  /**
   * State of the live update {@code id} as the system shows it: {@code active}, {@code stale}
   * (past its endAt), {@code ended} (the notification kept after the end) or, when it is not
   * shown, {@code dismissed} if the user swiped it away (remembered until the app ends it, calls
   * endAll or a remote start comes for it); else {@code null}. The id of a keyed update is its key.
   */
  @Nullable
  public static String stateOf(@NonNull String id) {
    Context c = context;
    if (c == null) return null;
    boolean stale;
    synchronized (staleIds) {
      stale = staleIds.contains(id);
    }
    // Posted or ended a moment ago: the system list catches up only after a
    // moment, so this process's own record comes first.
    long now = SystemClock.uptimeMillis();
    boolean endedJustNow;
    boolean postedJustNow;
    synchronized (recentlyPosted) {
      Long ended = recentlyEnded.get(id);
      Long posted = recentlyPosted.get(id);
      endedJustNow = ended != null && now - ended <= RECENT_MS;
      postedJustNow = !endedJustNow && posted != null && now - posted <= RECENT_MS;
    }
    if (endedJustNow) {
      boolean kept;
      synchronized (keptEnded) {
        kept = keptEnded.contains(id);
      }
      if (kept) return "ended";
      return isDismissed(c, id) ? "dismissed" : null;
    }
    if (postedJustNow) return stale ? "stale" : "active";
    boolean knownHere;
    synchronized (lastPosted) {
      knownHere = lastPosted.containsKey(id);
    }
    for (StatusBarNotification n : manager(c).getActiveNotifications()) {
      if (n.getId() != NOTIFICATION_ID || !(TAG_PREFIX + id).equals(n.getTag())) continue;
      Notification notification = n.getNotification();
      boolean ongoing = (notification.flags & Notification.FLAG_ONGOING_EVENT) != 0;
      if (notification.extras.getBoolean(EXTRA_STALE, false)) return "stale";
      if (!ongoing) return "ended";
      // After a process restart the stale state is not known here: past the
      // endAt on the notification, it is stale (states reports it when the
      // end alarm runs).
      long endAt = notification.extras.getLong(EXTRA_END_AT, 0);
      boolean pastEndAt = !knownHere && endAt > 0 && System.currentTimeMillis() >= endAt;
      return stale || pastEndAt ? "stale" : "active";
    }
    return isDismissed(c, id) ? "dismissed" : null;
  }

  /** Notification extra with the endAt time (epoch ms) of an update that becomes stale then. */
  private static final String EXTRA_END_AT = "com.ttechapp.live_updates.END_AT";

  /** The most queued presses of buttons that open the app, per update. */
  private static final int MAX_OPEN_APP_PRESSES = 5;

  /**
   * The most queued presses, the latest kept (as on iOS), so that presses nothing takes (no
   * background handler, a paused listener) do not pile up.
   */
  static final int MAX_QUEUED_PRESSES = 100;

  /** How long a queued press waits at most (as on iOS). */
  private static final long MAX_PRESS_AGE_MS = 24L * 60 * 60 * 1000;

  /**
   * How long a press of a button that opens the app may wait for a Dart listener before {@code
   * diagnose()} reports it (and debug builds log it).
   */
  static final long OPEN_APP_PRESS_WAIT_MS = 10_000;

  /**
   * Calls {@code listener} with presses of {@code updateIds} ({@code null}: all) while the app is
   * in the foreground, starting with queued ones in order. Presses of {@code heldIds} ({@code
   * null}: all) wait queued for it (see {@link #setActionFilter}). Other presses stay queued for
   * the background handler, except presses of buttons that open the app, which wait for a
   * listener. One engine listens at a time, the last one that called this; calls from the
   * background handler's engine are ignored.
   */
  public static void observeActions(
      @NonNull ActionListener listener,
      long engineId,
      @Nullable String[] updateIds,
      @Nullable String[] heldIds) {
    synchronized (actionLock) {
      // The background handler gets its presses as arguments: its engine (such as code it shares
      // with the app) must not take the app's listener.
      if (backgroundEngines.contains(engineId)) return;
      actionListener = listener;
      actionEngine = engineId;
      actionFilter = idSet(updateIds);
      actionHeld = idSet(heldIds);
      drainActions();
    }
    runQueuedInBackground();
  }

  /**
   * Limits the presses Dart takes to those of {@code updateIds} ({@code null}: all). While the app
   * is in the foreground, presses of {@code heldIds} ({@code null}: all) that Dart does not take
   * stay queued for it, not for the background handler: their listeners are paused.
   */
  public static void setActionFilter(
      long engineId, @Nullable String[] updateIds, @Nullable String[] heldIds) {
    synchronized (actionLock) {
      if (actionEngine != engineId) return;
      actionFilter = idSet(updateIds);
      actionHeld = idSet(heldIds);
      drainActions();
    }
    runQueuedInBackground();
  }

  @Nullable
  private static Set<String> idSet(@Nullable String[] ids) {
    return ids == null ? null : new java.util.HashSet<>(Arrays.asList(ids));
  }

  /**
   * Queues presses again that reached Dart but no listener took (it stopped
   * listening in the meantime), for a listener that takes them or the
   * background handler.
   */
  public static void requeueActions(@NonNull String[] presses) {
    Context c = context;
    if (c == null) return;
    synchronized (actionLock) {
      List<JSONObject> pending = readPendingActions(c);
      for (String press : presses) {
        JSONObject p = parsePress(press);
        if (p != null) insertByTime(pending, p);
      }
      writePendingActions(c, pending);
      drainActions();
    }
    runQueuedInBackground();
  }

  /**
   * Puts {@code press} before the first queued press made after it (in front when its time is
   * unknown): presses handed back one at a time, while a listener is busy, keep the order they
   * were made in.
   */
  private static void insertByTime(List<JSONObject> queue, JSONObject press) {
    int i = 0;
    if (press.opt("at") instanceof Number) {
      long at = press.optLong("at");
      while (i < queue.size()) {
        JSONObject other = queue.get(i);
        if (other.opt("at") instanceof Number && other.optLong("at") > at) break;
        i++;
      }
    }
    queue.add(i, press);
  }

  /** A press as JSON, or {@code null} when it is malformed. */
  @Nullable
  private static JSONObject parsePress(@Nullable String press) {
    if (press == null) return null;
    try {
      JSONObject p = new JSONObject(press);
      return optString(p, "update") != null && optString(p, "action") != null ? p : null;
    } catch (JSONException e) {
      return null;
    }
  }

  /** Whether the Dart listener takes {@code press}; under actionLock. */
  private static boolean dartTakes(JSONObject press) {
    return dartTakes(press, null);
  }

  /** {@code foreground}: whether the app is in the foreground, {@code null} to find out. */
  private static boolean dartTakes(JSONObject press, @Nullable Boolean foreground) {
    // Not while the app is in the background: its process could be frozen
    // mid-handler, so the background handler (which holds the receiver) runs it.
    if (actionListener == null || !(foreground != null ? foreground : inForeground())) return false;
    Set<String> filter = actionFilter;
    return filter == null || filter.contains(press.optString("update"));
  }

  /**
   * Whether {@code press} waits for a paused Dart listener of the app (only in the foreground, as
   * for {@link #dartTakes}). Under actionLock.
   */
  private static boolean dartHolds(JSONObject press, @Nullable Boolean foreground) {
    if (actionListener == null || !(foreground != null ? foreground : inForeground())) return false;
    Set<String> held = actionHeld;
    return held == null || held.contains(press.optString("update"));
  }

  /**
   * Whether the background handler runs {@code press}: Dart neither takes nor holds it, and its
   * button does not open the app (those wait for Dart). Under actionLock.
   */
  private static boolean forBackground(JSONObject press) {
    return forBackground(press, null);
  }

  private static boolean forBackground(JSONObject press, @Nullable Boolean foreground) {
    return !press.optBoolean("openApp", false)
        && !dartTakes(press, foreground)
        && !dartHolds(press, foreground);
  }

  private static boolean inForeground() {
    android.app.ActivityManager.RunningAppProcessInfo info =
        new android.app.ActivityManager.RunningAppProcessInfo();
    android.app.ActivityManager.getMyMemoryState(info);
    return info.importance
            <= android.app.ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
        // The plugin's own activity puts the process in the foreground, not the app.
        && (!unlockActivityCounts() || appShown());
  }

  /** {@link LiveUpdatesUnlockActivity}s not destroyed yet. */
  private static final java.util.concurrent.atomic.AtomicInteger unlockActivities =
      new java.util.concurrent.atomic.AtomicInteger();

  static void unlockActivityCreated() {
    unlockActivities.incrementAndGet();
  }

  static void unlockActivityDestroyed() {
    unlockActivityGoneAt = android.os.SystemClock.elapsedRealtime();
    unlockActivities.decrementAndGet();
  }

  /** When the last of them was destroyed ({@code elapsedRealtime}), or 0. */
  private static volatile long unlockActivityGoneAt;

  /** How long the system may count the process as in the foreground after that. */
  private static final long UNLOCK_ACTIVITY_LINGER_MS = 3000;

  /** Whether the process can be in the foreground only for a {@link LiveUpdatesUnlockActivity}. */
  private static boolean unlockActivityCounts() {
    if (unlockActivities.get() > 0) return true;
    long goneAt = unlockActivityGoneAt;
    return goneAt != 0
        && android.os.SystemClock.elapsedRealtime() - goneAt < UNLOCK_ACTIVITY_LINGER_MS;
  }

  /** The app's started activities, without {@link LiveUpdatesUnlockActivity}. */
  private static final Set<Activity> startedActivities =
      java.util.Collections.newSetFromMap(new java.util.WeakHashMap<>());

  /** Forgets the activities seen so far (tests). */
  static void forgetActivitiesForTests() {
    synchronized (startedActivities) {
      startedActivities.clear();
    }
    unlockActivityGoneAt = 0;
  }

  /** Whether an activity of the app is on the screen (it can be paused, as below another). */
  static boolean appShown() {
    synchronized (startedActivities) {
      return !startedActivities.isEmpty();
    }
  }

  /** Hands the queued presses Dart takes over (for example when the app comes back). */
  static void deliverQueuedActions() {
    synchronized (actionLock) {
      drainActions();
    }
  }

  /** Hands Dart the queued presses it takes; the rest stay queued. Under actionLock. */
  private static void drainActions() {
    ActionListener listener = actionListener;
    Context c = context;
    if (listener == null || c == null) return;
    List<JSONObject> keep = new ArrayList<>();
    List<JSONObject> take = new ArrayList<>();
    for (JSONObject p : readPendingActions(c)) (dartTakes(p) ? take : keep).add(p);
    if (take.isEmpty()) return;
    writePendingActions(c, keep);
    for (JSONObject p : take) listener.onAction(p.toString());
  }

  /** Runs the background handler for queued presses no Dart listener takes. */
  static void runQueuedInBackground() {
    Context c = context;
    if (c == null || !hasQueuedBackgroundActions()) return;
    long dispatcher = prefs(c).getLong(PREF_BG_DISPATCHER, 0);
    if (dispatcher != 0) LiveUpdatesBackgroundRunner.run(c, dispatcher, null, null);
  }

  /**
   * Stops delivering presses to Dart (nothing listens any more): queued and later presses are run
   * by the background handler, except presses of buttons that open the app, which wait for the
   * next listener.
   */
  public static void unobserveActions(long engineId) {
    synchronized (actionLock) {
      if (actionEngine != engineId) return;
      actionListener = null;
      actionFilter = null;
      actionHeld = java.util.Collections.emptySet();
    }
    runQueuedInBackground();
  }

  static void emitAction(Context c, String updateId, String actionId) {
    emitAction(c, updateId, actionId, null, null);
  }

  /**
   * Delivers a press of a button that does not open the app to the Dart listener, or queues it
   * and, when a background handler is registered, runs it in a headless engine. [result] (from a
   * receiver's goAsync) is finished when that is done. {@code foreground}: whether the app was in
   * the foreground, {@code null} to find out now.
   */
  static void emitAction(
      Context c,
      String updateId,
      String actionId,
      @Nullable android.content.BroadcastReceiver.PendingResult result,
      @Nullable Boolean foreground) {
    emitAction(c, updateId, actionId, result, foreground, false);
  }

  /**
   * Delivers a press to the Dart listener, or queues it. Presses of buttons that open the app
   * ({@code openApp}) wait for the app's Dart listener, however long it takes to start, and never
   * run the background handler; only the latest few of an update wait.
   */
  private static void emitAction(
      Context c,
      String updateId,
      String actionId,
      @Nullable android.content.BroadcastReceiver.PendingResult result,
      @Nullable Boolean foreground,
      boolean openApp) {
    JSONObject press = new JSONObject();
    try {
      press
          .put("id", UUID.randomUUID().toString())
          .put("update", updateId)
          .put("action", actionId)
          .put("at", System.currentTimeMillis())
          .put("openApp", openApp);
      String key = keyFor(c, updateId);
      if (key != null) press.put("key", key);
    } catch (JSONException e) {
      throw new IllegalStateException(e); // Only for non-finite numbers.
    }
    long dispatcher;
    synchronized (actionLock) {
      ActionListener listener = actionListener;
      if (listener != null && dartTakes(press, foreground)) {
        listener.onAction(press.toString());
        if (result != null) result.finish();
        return;
      }
      List<JSONObject> pending = readPendingActions(c);
      pending.add(press);
      // Only the latest few of an update: older ones are stale.
      if (openApp) keepLatestOpenAppPresses(pending, updateId);
      if (pending.size() > MAX_QUEUED_PRESSES) {
        pending =
            new ArrayList<>(pending.subList(pending.size() - MAX_QUEUED_PRESSES, pending.size()));
      }
      writePendingActions(c, pending);
      // Not for one that waits for Dart (it opens the app, or a paused listener holds it).
      dispatcher = forBackground(press, foreground) ? prefs(c).getLong(PREF_BG_DISPATCHER, 0) : 0;
    }
    if (openApp) warnLaterIfOpenAppPressesWait(c);
    if (dispatcher != 0) {
      LiveUpdatesBackgroundRunner.run(c, dispatcher, result, press.optString("id"));
    } else if (result != null) {
      result.finish();
    }
  }

  private static boolean isOpenAppPress(JSONObject press, @Nullable String updateId) {
    return press.optBoolean("openApp", false)
        && (updateId == null || updateId.equals(press.optString("update")));
  }

  /**
   * The presses of {@code pending} made at most a day before {@code now} (epoch ms), in order.
   * Presses without a time, or with one after {@code now} (the device clock was set back), stay.
   */
  static List<JSONObject> recentPresses(List<JSONObject> pending, long now) {
    List<JSONObject> recent = new ArrayList<>();
    for (JSONObject p : pending) {
      if (!p.has("at") || p.optLong("at", now) >= now - MAX_PRESS_AGE_MS) recent.add(p);
    }
    return recent;
  }

  /** Drops the oldest presses of buttons that open the app of {@code updateId} beyond the most. */
  private static void keepLatestOpenAppPresses(List<JSONObject> pending, String updateId) {
    int count = 0;
    for (JSONObject p : pending) if (isOpenAppPress(p, updateId)) count++;
    for (java.util.Iterator<JSONObject> it = pending.iterator();
        count > MAX_OPEN_APP_PRESSES && it.hasNext(); ) {
      if (isOpenAppPress(it.next(), updateId)) {
        it.remove();
        count--;
      }
    }
  }

  /**
   * Drops the queued presses of buttons that open the app for the update {@code id} ({@code
   * null}: all updates), which is no longer shown.
   */
  static void dropOpenAppPresses(Context c, @Nullable String id) {
    synchronized (actionLock) {
      List<JSONObject> pending = readPendingActions(c);
      List<JSONObject> keep = new ArrayList<>();
      for (JSONObject p : pending) if (!isOpenAppPress(p, id)) keep.add(p);
      if (keep.size() != pending.size()) writePendingActions(c, keep);
    }
  }

  /**
   * How many presses of buttons that open the app have waited for a Dart listener for longer
   * than {@link #OPEN_APP_PRESS_WAIT_MS} (for {@code diagnose()}).
   */
  static int waitingOpenAppPresses(Context c) {
    long before = System.currentTimeMillis() - OPEN_APP_PRESS_WAIT_MS;
    int waiting = 0;
    synchronized (actionLock) {
      for (JSONObject p : readPendingActions(c)) {
        if (isOpenAppPress(p, null) && p.optLong("at", 0) <= before) waiting++;
      }
    }
    return waiting;
  }

  /** Whether this is a debug build of the app. */
  private static boolean isDebuggable(@Nullable Context c) {
    return c != null
        && (c.getApplicationInfo().flags & android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) != 0;
  }

  /**
   * Logs {@code message} as an error, with the type of {@code e} and, in debug builds only, its
   * message and stack trace, which can hold content.
   */
  static void logError(@Nullable Context c, String tag, String message, Throwable e) {
    String text = message + ": " + e.getClass().getName();
    if (isDebuggable(c)) Log.e(tag, text, e);
    else Log.e(tag, text);
  }

  /** As {@link #logError}, for a failure that leaves out only a part. */
  static void logWarning(@Nullable Context c, String tag, String message, Throwable e) {
    String text = message + ": " + e.getClass().getName();
    if (isDebuggable(c)) Log.w(tag, text, e);
    else Log.w(tag, text);
  }

  /** In debug builds, logs presses of buttons that open the app that still wait after a while. */
  private static void warnLaterIfOpenAppPressesWait(Context c) {
    if (!isDebuggable(c)) return;
    new android.os.Handler(android.os.Looper.getMainLooper())
        .postDelayed(
            () -> {
              int waiting = waitingOpenAppPresses(c);
              if (waiting > 0) {
                Log.w(
                    LOG_TAG,
                    waiting
                        + " press(es) of buttons that open the app wait for a listener. Listen to"
                        + " LiveUpdates.onAction (or LiveUpdate.actions) to receive them.");
              }
            },
            OPEN_APP_PRESS_WAIT_MS);
  }

  /** Stores the Dart callback handles of the background action handler. */
  public static void setBackgroundActionHandler(long dispatcher, long handler) {
    prefs(requireContext())
        .edit()
        .putLong(PREF_BG_DISPATCHER, dispatcher)
        .putLong(PREF_BG_HANDLER, handler)
        .apply();
  }

  /** Raw callback handle of the background handler, or 0. */
  public static long backgroundActionHandler() {
    Context c = context;
    return c == null ? 0 : prefs(c).getLong(PREF_BG_HANDLER, 0);
  }

  /**
   * Removes and returns the queued presses for the background handler, as JSON (as {@link
   * ActionListener} gets them). Presses a Dart listener of the app takes, and presses of buttons
   * that open the app, stay queued.
   */
  @NonNull
  public static String[] takeQueuedActions() {
    Context c = context;
    if (c == null) return new String[0];
    List<String> out = new ArrayList<>();
    synchronized (actionLock) {
      List<JSONObject> keep = new ArrayList<>();
      for (JSONObject p : readPendingActions(c)) {
        if (forBackground(p)) out.add(p.toString());
        else keep.add(p);
      }
      writePendingActions(c, keep);
    }
    return out.toArray(new String[0]);
  }

  /** How many runs of the background handler a press gets before it is dropped. */
  static final int MAX_PRESS_ATTEMPTS = 3;

  /**
   * Whether this process queued the presses an earlier one left in flight again. Guarded by
   * actionLock.
   */
  private static boolean inFlightRecovered;

  /**
   * Takes the oldest queued press for the background handler that it never took, else the oldest
   * one it took before (a press whose handler keeps running too long does not hold up the others),
   * as JSON (as {@link ActionListener} gets presses), or {@code null} when none is left. It is
   * kept until {@link #queuedActionHandled}: a press whose run stops before that is queued again
   * (see {@link #requeueActionsInFlight}).
   */
  @Nullable
  public static String takeQueuedAction() {
    Context c = context;
    if (c == null) return null;
    synchronized (actionLock) {
      List<JSONObject> pending = readPendingActions(c);
      int i = -1;
      for (int j = 0; j < pending.size(); j++) {
        JSONObject p = pending.get(j);
        if (!forBackground(p)) continue;
        if (p.optInt("attempts", 0) == 0) {
          i = j;
          break;
        }
        if (i < 0) i = j;
      }
      if (i >= 0) {
        JSONObject p = pending.get(i);
        pending.remove(i);
        try {
          // Stored presses have both; one handed back by Dart may lack them.
          if (optString(p, "id") == null) p.put("id", UUID.randomUUID().toString());
          if (!(p.opt("at") instanceof Number)) p.put("at", System.currentTimeMillis());
          p.put("attempts", p.optInt("attempts", 0) + 1);
        } catch (JSONException e) {
          throw new IllegalStateException(e); // Only for non-finite numbers.
        }
        // In flight first: a process that ends in between leaves it in both
        // places, which the next one merges (see requeueActionsInFlight).
        List<JSONObject> inFlight = readPresses(c, LiveUpdatesStore.ACTIONS_IN_FLIGHT);
        inFlight.add(p);
        writePresses(c, LiveUpdatesStore.ACTIONS_IN_FLIGHT, inFlight);
        writePendingActions(c, pending);
        return p.toString();
      }
      return null;
    }
  }

  /**
   * Called by the background handler when it finished the press {@code id} from {@link
   * #takeQueuedAction} (also when it threw): it does not run again.
   */
  public static void queuedActionHandled(@NonNull String id) {
    Context c = context;
    if (c == null) return;
    synchronized (actionLock) {
      List<JSONObject> inFlight = readPresses(c, LiveUpdatesStore.ACTIONS_IN_FLIGHT);
      if (removeById(inFlight, id)) writePresses(c, LiveUpdatesStore.ACTIONS_IN_FLIGHT, inFlight);
      // Queued again meanwhile (its run stopped just as the handler finished).
      List<JSONObject> pending = readPendingActions(c);
      if (removeById(pending, id)) writePendingActions(c, pending);
    }
  }

  private static boolean removeById(List<JSONObject> presses, String id) {
    boolean removed = false;
    for (java.util.Iterator<JSONObject> it = presses.iterator(); it.hasNext(); ) {
      if (id.equals(it.next().optString("id"))) {
        it.remove();
        removed = true;
      }
    }
    return removed;
  }

  /**
   * Queues the presses a run took and did not finish (it timed out, or its process ended) again,
   * after the others, so that a press whose handler keeps running too long does not hold up the
   * presses queued since. One that ran {@link #MAX_PRESS_ATTEMPTS} times is dropped. A Dart
   * listener of the app gets the ones it takes at once.
   */
  static void requeueActionsInFlight() {
    Context c = context;
    if (c == null) return;
    synchronized (actionLock) {
      requeueActionsInFlight(c);
      drainActions();
    }
  }

  /** Under actionLock. */
  private static void requeueActionsInFlight(Context c) {
    List<JSONObject> inFlight = readPresses(c, LiveUpdatesStore.ACTIONS_IN_FLIGHT);
    if (inFlight.isEmpty()) return;
    List<JSONObject> pending = readPresses(c, LiveUpdatesStore.PENDING_ACTIONS);
    Set<String> queued = new java.util.HashSet<>();
    for (JSONObject p : pending) queued.add(p.optString("id"));
    List<JSONObject> again = new ArrayList<>();
    for (JSONObject p : inFlight) {
      if (queued.contains(p.optString("id"))) continue;
      if (p.optInt("attempts", 0) >= MAX_PRESS_ATTEMPTS) {
        Log.w(
            LOG_TAG,
            "A button press was dropped: the background action handler did not finish it in "
                + MAX_PRESS_ATTEMPTS
                + " runs");
        continue;
      }
      again.add(p);
    }
    pending.addAll(again);
    // Queued first: a process that ends in between leaves them in both places.
    writePendingActions(c, pending);
    writePresses(c, LiveUpdatesStore.ACTIONS_IN_FLIGHT, new ArrayList<>());
  }

  /** Lets the next queue access recover presses in flight, as in a new process (tests). */
  @androidx.annotation.VisibleForTesting
  static void forgetInFlightRecoveryForTests() {
    synchronized (actionLock) {
      inFlightRecovered = false;
    }
  }

  /** Whether presses wait for the background handler (no Dart listener takes them). */
  static boolean hasQueuedBackgroundActions() {
    Context c = context;
    if (c == null) return false;
    synchronized (actionLock) {
      for (JSONObject p : readPendingActions(c)) if (forBackground(p)) return true;
      return false;
    }
  }

  /** Whether presses the background handler never took wait for it. */
  static boolean hasUntakenBackgroundActions() {
    return !untakenBackgroundActionIds().isEmpty();
  }

  /** The ids of the presses that wait for the background handler and that it never took. */
  static Set<String> untakenBackgroundActionIds() {
    Set<String> ids = new java.util.HashSet<>();
    Context c = context;
    if (c == null) return ids;
    synchronized (actionLock) {
      for (JSONObject p : readPendingActions(c)) {
        if (forBackground(p) && p.optInt("attempts", 0) == 0) ids.add(p.optString("id"));
      }
    }
    return ids;
  }

  /** Called by the background engine when the handler finished. */
  public static void backgroundActionsDone() {
    LiveUpdatesBackgroundRunner.finish();
  }

  private static void writePendingActions(Context c, List<JSONObject> presses) {
    writePresses(c, LiveUpdatesStore.PENDING_ACTIONS, presses);
  }

  private static void writePresses(Context c, String name, List<JSONObject> presses) {
    org.json.JSONArray a = new org.json.JSONArray();
    for (JSONObject p : presses) a.put(p);
    LiveUpdatesStore.putContent(c, name, a.length() == 0 ? null : a.toString());
  }

  /**
   * The queued presses, oldest first: {@code {"id","update","action","key","at","openApp"}}, and
   * {@code "attempts"} once the background handler took one. The first read in a process queues
   * the presses an earlier one left in flight again. Under actionLock.
   */
  private static List<JSONObject> readPendingActions(Context c) {
    if (!inFlightRecovered) {
      inFlightRecovered = true;
      requeueActionsInFlight(c);
    }
    // Older ones are left out here, so none is delivered or run, and dropped at the next write.
    return recentPresses(readPresses(c, LiveUpdatesStore.PENDING_ACTIONS), System.currentTimeMillis());
  }

  /**
   * Stored presses, oldest first. Versions before 0.8.0 stored {@code [update id, action id]}:
   * those are read as presses of buttons that do not open the app, made now.
   */
  private static List<JSONObject> readPresses(Context c, String name) {
    org.json.JSONArray pending = parseArray(LiveUpdatesStore.content(c, name));
    List<JSONObject> out = new ArrayList<>();
    for (int i = 0; i < pending.length(); i++) {
      JSONObject p = pending.optJSONObject(i);
      if (p != null) {
        if (optString(p, "update") != null && optString(p, "action") != null) out.add(p);
        continue;
      }
      org.json.JSONArray a = pending.optJSONArray(i);
      if (a == null || a.length() != 2) continue;
      try {
        out.add(
            new JSONObject()
                .put("id", UUID.randomUUID().toString())
                .put("update", a.optString(0))
                .put("action", a.optString(1))
                .put("at", System.currentTimeMillis())
                .put("openApp", false));
      } catch (JSONException e) {
        // Only for non-finite numbers.
      }
    }
    return out;
  }

  /** Called by the plugin when an engine attaches or detaches. */
  static void engineAttached(Context c) {
    context = c.getApplicationContext();
    defaultIconRes = 0;
    // Alarms are gone after a force stop, which sends no broadcast.
    LiveUpdatesScheduler.restoreAll(context);
    // Early updates whose start never came: their content can be personal.
    synchronized (stateLock) {
      pruneEarlyUpdates(context, readEarlyUpdates(context));
    }
  }

  /**
   * Called by the plugin for every engine it attaches to; {@code background}: the engine that
   * runs the background action handler.
   */
  static void engineAttached(Context c, long engineId, boolean background) {
    engineAttached(c);
    if (background) {
      synchronized (actionLock) {
        backgroundEngines.add(engineId);
      }
    }
    watchResumes(context);
  }

  /**
   * Called by the plugin when an engine attaches to the app's activity, before the activity's
   * intent. Another engine there runs a new Dart program, which has not read the launch tap yet.
   * Engines that never attach to the activity (such as the headless engines of other plugins)
   * leave the launch tap as it is.
   */
  static void activityAttached(long engineId) {
    // An engine attached to an activity already on the screen (Flutter added to an existing app)
    // was not there to see it start.
    Activity shown = activity;
    android.view.View view =
        shown == null || shown.getWindow() == null ? null : shown.getWindow().peekDecorView();
    if (view != null && view.getWindowVisibility() == android.view.View.VISIBLE) {
      synchronized (startedActivities) {
        startedActivities.add(shown);
      }
    }
    synchronized (actionLock) {
      if (launchEngine != null && launchEngine == engineId) return;
      // The first engine there may have run before the activity (as when
      // Flutter is added to an existing app) and read the launch tap
      // already: a tap now then goes to observeTaps. Any other engine has
      // not read it yet.
      boolean readHere = launchEngine == null && launchTapReaders.contains(engineId);
      launchTapRead = launchTapRead && readHere;
      launchEngine = engineId;
      launchTap = null;
    }
  }

  /**
   * Called by the Dart background action handler before it takes presses: its engine gets no
   * starts or taps kept for the app (also when the plugin did not see it start).
   */
  public static void markBackgroundEngine(long engineId) {
    synchronized (actionLock) {
      backgroundEngines.add(engineId);
    }
  }

  static void engineDetached(long engineId) {
    boolean background;
    // The listeners of this engine's isolate are gone: queue from now on.
    synchronized (actionLock) {
      if (actionEngine == engineId) {
        actionListener = null;
        actionFilter = null;
        actionHeld = java.util.Collections.emptySet();
      }
      routeListeners.remove(engineId);
      eventListeners.remove(engineId);
      launchTapReaders.remove(engineId);
      background = backgroundEngines.remove(engineId);
    }
    // The runner, which stops a background engine, decides whether the presses left get another
    // run.
    if (!background) runQueuedInBackground();
  }

  /** Forgets the starts, taps and engines kept for Dart (between tests). */
  @androidx.annotation.VisibleForTesting
  static void forgetKeptForTests() {
    synchronized (actionLock) {
      keptStarts.clear();
      pendingTaps.clear();
      launchTap = null;
      launchTapRead = false;
      launchTapReaders.clear();
      launchEngine = null;
      launchUndecided = false;
      undecidedLaunch = null;
      backgroundEngines.clear();
    }
  }

  /** The application whose activities are watched (tests make a new one each). */
  @Nullable private static Context watchedApp;

  /**
   * Hands queued presses to Dart whenever an activity of the app resumes: the app is in the
   * foreground again, for example after a button that opens the app. Also keeps track of the
   * activities on the screen (see {@link #appShown}).
   */
  private static void watchResumes(@Nullable Context c) {
    if (watchedApp == c || !(c instanceof android.app.Application)) return;
    watchedApp = c;
    ((android.app.Application) c).registerActivityLifecycleCallbacks(new ActivityWatcher());
  }

  private static final class ActivityWatcher
      implements android.app.Application.ActivityLifecycleCallbacks {
    private final android.os.Handler main =
        new android.os.Handler(android.os.Looper.getMainLooper());

    @Override
    public void onActivityResumed(@NonNull Activity activity) {
      if (activity instanceof LiveUpdatesUnlockActivity) return;
      started(activity);
      // After the resume: the process counts as in the foreground by then.
      main.post(LiveUpdatesBridge::deliverQueuedActions);
    }

    @Override
    public void onActivityCreated(@NonNull Activity activity, @Nullable android.os.Bundle state) {}

    @Override
    public void onActivityStarted(@NonNull Activity activity) {
      started(activity);
    }

    // A paused activity is still on the screen, until it stops. Also here (and in resumed) for one
    // that started before this watcher was there: it is paused before the unlock activity is
    // created above it.
    @Override
    public void onActivityPaused(@NonNull Activity activity) {
      started(activity);
    }

    private void started(Activity activity) {
      if (activity instanceof LiveUpdatesUnlockActivity) return;
      synchronized (startedActivities) {
        startedActivities.add(activity);
      }
    }

    @Override
    public void onActivityStopped(@NonNull Activity activity) {
      synchronized (startedActivities) {
        startedActivities.remove(activity);
      }
    }

    @Override
    public void onActivitySaveInstanceState(
        @NonNull Activity activity, @NonNull android.os.Bundle state) {}

    @Override
    public void onActivityDestroyed(@NonNull Activity activity) {}
  }

  /** At most this many dismissed ids are remembered (oldest are dropped). */
  private static final int MAX_DISMISSED = 200;

  /** Records that the user swiped the update away (see {@link #removed}). */
  static void markDismissed(Context c, String id) {
    changedOnDevice(c, id);
    synchronized (known) {
      known.remove(id);
    }
    forgetPostsInProcess(id);
    LiveUpdatesScheduler.cancelEnd(c, id);
    forgetStartTime(c, id);
    synchronized (staleIds) {
      staleIds.remove(id);
    }
    synchronized (actionLock) {
      List<String> ids = readStrings(c, PREF_DISMISSED);
      ids.remove(id);
      ids.add(id);
      while (ids.size() > MAX_DISMISSED) ids.remove(0);
      writeStrings(c, PREF_DISMISSED, ids);
    }
  }

  private static void clearDismissed(Context c, String id) {
    synchronized (actionLock) {
      List<String> ids = readStrings(c, PREF_DISMISSED);
      if (ids.remove(id)) writeStrings(c, PREF_DISMISSED, ids);
    }
  }

  /**
   * The timeout (time since boot, see DismissReceiver) of the update {@code id} as posted last in
   * this process, while its removal token is stored. Guarded by {@link #actionLock}.
   */
  private static final Map<String, Long> removalDeadlines = new HashMap<>();

  /**
   * The token for the delete intent of {@code id}: the stored one, else a new one. A token is
   * forgotten when the update ends (end, endAll, a counted removal) and when a remote start shows
   * the id again, so a removal broadcast that comes late counts only for the update the user
   * removed, also if the app posted it again in the meantime (the system unlists a swiped update
   * at once, before the broadcast comes). Also new at or within the receiver's slack of the
   * timeout of the update as posted last: a post at that moment (for example at the end of a
   * countdown) is new, and the timeout reported late must not remove it. Within that slack a
   * swipe cannot be told from the timeout: one reported after such a post is ignored, and the
   * receiver counts one reported from then on as the timeout.
   */
  private static String removalToken(Context c, String id, long elapsedNow) {
    synchronized (actionLock) {
      String stored = readObject(prefs(c), PREF_REMOVAL_TOKENS).optString(id, "");
      Long deadline = removalDeadlines.get(id);
      boolean timedOut =
          deadline != null
              && deadline > 0
              && elapsedNow >= deadline - LiveUpdatesDismissReceiver.DEADLINE_SLACK_MS;
      return stored.isEmpty() || timedOut ? UUID.randomUUID().toString() : stored;
    }
  }

  /**
   * Stores the token of the update {@code id} about to be posted, at once (commit), and its
   * timeout ({@code elapsedDeadline}: time since boot, or 0): a removal whose token is not stored is not counted. Tokens
   * of updates removed without a broadcast (for example after a reboot) are dropped once there are
   * many, the oldest first: not sooner, as a swipe is reported a moment after the update is no
   * longer listed.
   */
  private static void storeRemovalToken(
      Context c, String id, String token, long elapsedDeadline) {
    synchronized (actionLock) {
      removalDeadlines.put(id, elapsedDeadline);
      JSONObject tokens = readObject(prefs(c), PREF_REMOVAL_TOKENS);
      if (token.equals(tokens.optString(id, ""))) return;
      tokens.remove(id);
      if (tokens.length() >= MAX_DISMISSED) {
        Set<String> shown = new java.util.HashSet<>(Arrays.asList(activeIds()));
        List<String> gone = new ArrayList<>();
        // Oldest first: org.json keeps the order in which keys were added.
        for (java.util.Iterator<String> it = tokens.keys(); it.hasNext(); ) {
          String key = it.next();
          if (!shown.contains(key)) gone.add(key);
        }
        for (String key : gone) {
          if (tokens.length() < MAX_DISMISSED / 2) break;
          tokens.remove(key);
          removalDeadlines.remove(key);
        }
      }
      try {
        tokens.put(id, token);
      } catch (JSONException e) {
        // Not for a string.
      }
      prefs(c).edit().putString(PREF_REMOVAL_TOKENS, tokens.toString()).commit();
    }
  }

  /**
   * Forgets the removal token of {@code id} and returns it; only if it is {@code expected}, unless
   * that is {@code null}. Returns {@code null} when nothing was forgotten.
   */
  @Nullable
  private static String takeRemovalToken(Context c, String id, @Nullable String expected) {
    synchronized (actionLock) {
      JSONObject tokens = readObject(prefs(c), PREF_REMOVAL_TOKENS);
      String token = tokens.optString(id, "");
      if (expected != null && !expected.equals(token)) return null;
      removalDeadlines.remove(id);
      if (tokens.remove(id) == null) return null;
      // At once (commit), as when it is stored: a removal reported after a process restart must
      // not find it.
      prefs(c).edit().putString(PREF_REMOVAL_TOKENS, tokens.toString()).commit();
      return token.isEmpty() ? null : token;
    }
  }

  /**
   * The removal token of the running update {@code id} that end() replaced with an ended
   * notification (id -> token; guarded by {@link #stateLock}). The system unlists a swiped update
   * at once but reports the swipe a moment later, and end() counts an update posted a moment ago
   * as running although the system does not list it yet: so end() can bring back an update the
   * user has just swiped away, as an ended notification. A swipe then reported with this token
   * removes the ended notification (see {@link #removedBeforeEnd}). Forgotten when the id is
   * posted again (a removal of the earlier update must not remove the new one), when end() removes
   * the notification, when a removal with it comes and by endAll. Most are never used (few swipes
   * come just before an end), and the ended notification has no delete intent, so a swipe of it
   * does not forget one either: the oldest go once there are many. Kept in memory only: after a
   * process restart such a swipe is ignored and the ended notification stays.
   */
  private static final Map<String, String> endedRemovalTokens =
      new java.util.LinkedHashMap<String, String>() {
        @Override
        protected boolean removeEldestEntry(Map.Entry<String, String> eldest) {
          return size() > MAX_ENDED_REMOVAL_TOKENS;
        }
      };

  /** At most this many tokens of ended updates are remembered (see {@link #endedRemovalTokens}). */
  static final int MAX_ENDED_REMOVAL_TOKENS = 200;

  private static void rememberEndedRemovalToken(String id, String token) {
    // Newest last, also for an id remembered before.
    endedRemovalTokens.remove(id);
    endedRemovalTokens.put(id, token);
  }

  /**
   * A removal of an update that end() has since replaced with an ended notification (see {@link
   * #endedRemovalTokens}). A swipe: the user removed the update before the end, so the ended
   * notification goes too, as on iOS. Nothing is reported (end() reported {@code ended}) or
   * recorded (the app ended the update, so its key is not hidden). A timeout: the ended
   * notification stays, as when end() comes just before the timeout (an app often ends an update
   * with final content at the moment it times out, such as at the end of a countdown).
   */
  private static void removedBeforeEnd(Context c, String id, String token, boolean timeout) {
    if (!token.equals(endedRemovalTokens.get(id))) return;
    endedRemovalTokens.remove(id);
    // Its ended notification is gone too: presses that open the app for it are stale.
    dropOpenAppPresses(c, id);
    if (timeout) return;
    synchronized (keptEnded) {
      keptEnded.remove(id);
    }
    synchronized (keyedIds) {
      keyedIds.remove(id);
    }
    manager(c).cancel(TAG_PREFIX + id, NOTIFICATION_ID);
    // As after end(), the system may list it for a moment more.
    synchronized (recentlyPosted) {
      recentlyEnded.put(id, SystemClock.uptimeMillis());
    }
  }

  /**
   * The delete intent of {@code id} came (see DismissReceiver): a timeout, else the user's swipe.
   * It counts only with the stored token ({@code null}: posted by an earlier version). Otherwise
   * the broadcast came late: the app ended the update since (end, endAll), a remote start showed
   * the id again, or the app posted it again at its timeout (see {@link #removalToken}). The
   * removal is then not recorded (a key must not stay hidden after endAll) or reported, as the
   * update was already reported ended, or the id runs again; if end() replaced the update with an
   * ended notification, that one is removed (see {@link #removedBeforeEnd}). A removal that
   * counts wins over a post made after it, before the broadcast came: that post is removed too, as
   * the update is reported dismissed or ended.
   */
  static void removed(Context c, String id, @Nullable String token, boolean timeout) {
    synchronized (stateLock) {
      if (token != null && takeRemovalToken(c, id, token) == null) {
        removedBeforeEnd(c, id, token, timeout);
        return;
      }
      countRemoval(c, id, timeout);
    }
  }

  private static void countRemoval(Context c, String id, boolean timeout) {
    // No longer shown: presses that open the app for it are stale.
    dropOpenAppPresses(c, id);
    // If posted again since the removal, that post goes too. As after end(), the system may list
    // the id for a moment more.
    manager(c).cancel(TAG_PREFIX + id, NOTIFICATION_ID);
    synchronized (recentlyPosted) {
      recentlyPosted.remove(id);
      recentlyEnded.put(id, SystemClock.uptimeMillis());
    }
    if (timeout) {
      timedOut(c, id);
    } else {
      markDismissed(c, id);
      emit("dismissed", id);
    }
  }

  /**
   * Forgets every removal token and, with {@code dismissals}, every dismissal (endAll, before it
   * removes the updates). Nothing is reported: each dismissal was already reported.
   */
  private static void forgetAllRemovals(Context c, boolean dismissals) {
    synchronized (actionLock) {
      removalDeadlines.clear();
      // At once (commit): after a process restart a removal reported late must not find its
      // token and hide the key again.
      SharedPreferences.Editor edit = prefs(c).edit().remove(PREF_REMOVAL_TOKENS);
      if (dismissals) edit.remove(PREF_DISMISSED);
      edit.commit();
    }
  }

  private static boolean isDismissed(Context c, String id) {
    return readStrings(c, PREF_DISMISSED).contains(id);
  }

  private static List<String> readStrings(Context c, String key) {
    org.json.JSONArray a = parseArray(prefs(c).getString(key, null));
    List<String> out = new ArrayList<>();
    for (int i = 0; i < a.length(); i++) out.add(a.optString(i));
    return out;
  }

  private static void writeStrings(Context c, String key, List<String> values) {
    prefs(c).edit().putString(key, new org.json.JSONArray(values).toString()).apply();
  }

  /**
   * Random per-install secret put into the plugin's own launch intents. The
   * launcher activity is exported, so extras without it may come from another
   * app and are ignored.
   */
  static String intentToken(Context c) {
    SharedPreferences prefs = prefs(c);
    String token = prefs.getString(PREF_INTENT_TOKEN, null);
    if (token == null) {
      token = UUID.randomUUID().toString();
      prefs.edit().putString(PREF_INTENT_TOKEN, token).apply();
    }
    return token;
  }

  /** Whether {@code token} is the one in the plugin's own intents. */
  static boolean isIntentToken(Context c, @Nullable String token) {
    return intentToken(c).equals(token);
  }

  private static SharedPreferences prefs(Context c) {
    return LiveUpdatesStore.prefs(c);
  }

  /** {@code json} as an array: empty for {@code null} or malformed JSON. */
  private static org.json.JSONArray parseArray(@Nullable String json) {
    try {
      return json == null ? new org.json.JSONArray() : new org.json.JSONArray(json);
    } catch (JSONException e) {
      return new org.json.JSONArray();
    }
  }

  /**
   * Replaces the content of the live update {@code id}. Fails with {@link NotRunningException}
   * when the user dismissed it (platform guidance: never repost it) or when it is no longer shown
   * (it ended, or the system no longer lists it).
   */
  public static void update(@NonNull String id, @NonNull String json) throws JSONException {
    synchronized (stateLock) {
      Context c = requireContext();
      Content content = new Content(c, id, json);
      nameChannel(c, json);
      if (isDismissed(c, id)) {
        // Without the id, which is the key of a keyed update (the app's own id, such as an order
        // number) and reaches logs.
        throw new NotRunningException("This live update was dismissed by the user");
      }
      // Nothing can be shown (the system also stops listing the update).
      requireShowable(c, json);
      if (!isShown(id)) throw new NotRunningException("This live update is not running");
      post(content, false, false);
    }
  }

  private static boolean isShown(String id) {
    return java.util.Arrays.asList(activeIds()).contains(id);
  }

  /**
   * Ends the live update {@code id}. Unless {@code dismissAfterSeconds} is 0, the final content
   * (else the content shown last) stays as a regular notification for at most four hours.
   */
  public static void end(@NonNull String id, @Nullable String json, double dismissAfterSeconds)
      throws JSONException {
    synchronized (stateLock) {
      Context c = requireContext();
      Content content = json == null ? null : new Content(c, id, json);
      if (json != null) nameChannel(c, json);
      // Never bring back an update the user dismissed (it already reported
      // dismissed).
      boolean dismissed = isDismissed(c, id);
      end(id, dismissed ? null : content, dismissAfterSeconds, false, !dismissed);
    }
  }

  private static void end(
      String id,
      @Nullable Content content,
      double dismissAfterSeconds,
      boolean remote,
      boolean emit)
      throws JSONException {
    end(id, content, dismissAfterSeconds, remote, emit, false);
  }

  /**
   * Ends {@code id}. {@code keepDismissal}: a dismissal the user made stays remembered (a remote
   * end, as on iOS, where a push that ends an activity does not forget it either).
   */
  private static void end(
      String id,
      @Nullable Content content,
      double dismissAfterSeconds,
      boolean remote,
      boolean emit,
      boolean keepDismissal)
      throws JSONException {
    Context c = requireContext();
    JSONObject finalContent = content == null ? null : content.json;
    Object[] last;
    synchronized (lastPosted) {
      last = lastPosted.remove(id);
    }
    // Whether it is running: posted a moment ago (the system lists a new
    // notification only after a moment) or listed as running.
    // An update ended a moment ago may still be listed as running.
    boolean recent;
    boolean endedJustNow;
    long nowUptime = SystemClock.uptimeMillis();
    synchronized (recentlyPosted) {
      Long ended = recentlyEnded.get(id);
      Long posted = recentlyPosted.get(id);
      endedJustNow = ended != null && nowUptime - ended <= RECENT_MS;
      recent = posted != null && nowUptime - posted <= RECENT_MS && !endedJustNow;
    }
    Notification shown = recent || endedJustNow ? null : activeNotification(c, id);
    boolean running = recent || shown != null;
    synchronized (recentlyPosted) {
      recentlyPosted.remove(id);
      recentlyEnded.put(id, SystemClock.uptimeMillis());
    }
    boolean wasKnown;
    synchronized (known) {
      wasKnown = known.contains(id);
    }
    if (!remote) changedOnDevice(c, id);
    // The ended notification keeps the key, as an ended iOS activity does (keyedIds keeps it
    // until the notification is removed).
    boolean keyed = keyFor(c, id) != null;
    if (!keepDismissal) clearDismissed(c, id);
    String removalToken = takeRemovalToken(c, id, null);
    LiveUpdatesScheduler.cancelEnd(c, id);
    forgetStartTime(c, id);
    synchronized (staleIds) {
      staleIds.remove(id);
    }
    // As on iOS, the ended update stays as a regular notification (the final
    // content, else what was shown) and is removed after at most four hours.
    // Below Android 8 nothing can remove it later, so only final content
    // stays there (until the user dismisses it). Never for an update the
    // user dismissed (emit is false then).
    Notification.Builder builder = null;
    boolean keep = dismissAfterSeconds != 0;
    // An ended notification this process kept may be replaced by final
    // content; one cancelled a moment ago may still be listed.
    boolean keptBefore;
    synchronized (keptEnded) {
      keptBefore = keptEnded.contains(id);
    }
    boolean endedShown = endedJustNow ? keptBefore : isListed(c, id);
    if (finalContent != null && keep && (running || endedShown)) {
      // Final content replaces the update or its ended notification, but
      // does not bring back one that is gone.
      JSONObject ended = endedContent(finalContent);
      builder = builder(c, ended, remote, true, tapIntent(c, id, ended, keyed));
    } else if (keep && emit && running && Build.VERSION.SDK_INT >= 26) {
      if (last != null) {
        // The content posted last, also when the system does not list it yet.
        JSONObject ended = endedContent((JSONObject) last[0]);
        builder = builder(c, ended, (Boolean) last[1], true, tapIntent(c, id, ended, keyed));
      } else if (shown != null) {
        // After a process restart: rebuilt from the shown notification.
        builder = endedLook(c, shown);
      }
    }
    if (builder != null) {
      if (Build.VERSION.SDK_INT >= 26) {
        builder.setTimeoutAfter(keepEndedMillis(dismissAfterSeconds));
      }
      if (keyed) {
        android.os.Bundle extras = new android.os.Bundle();
        extras.putBoolean(EXTRA_KEYED, true);
        builder.addExtras(extras);
        synchronized (keyedIds) {
          keyedIds.add(id);
        }
      }
      synchronized (keptEnded) {
        keptEnded.add(id);
      }
      // A removal of the running update reported from now on removes this one (also final content
      // replacing an ended notification keeps the token of the update it replaced).
      if (removalToken != null) rememberEndedRemovalToken(id, removalToken);
      try {
        manager(c).notify(TAG_PREFIX + id, NOTIFICATION_ID, builder.build());
      } catch (RuntimeException e) {
        // What was shown before is still there and counts again: the same end can come again.
        synchronized (recentlyPosted) {
          recentlyEnded.remove(id);
        }
        throw e;
      }
    } else if (finalContent == null && keep && !running) {
      // Ended before (for example a repeated remote end): an ended
      // notification stays as it is.
    } else {
      // Removed: a later end with final content must not bring it back.
      synchronized (keptEnded) {
        keptEnded.remove(id);
      }
      synchronized (keyedIds) {
        keyedIds.remove(id);
      }
      endedRemovalTokens.remove(id);
      manager(c).cancel(TAG_PREFIX + id, NOTIFICATION_ID);
      // No longer shown: presses that open the app for it are stale.
      dropOpenAppPresses(c, id);
    }
    // Reported once, like the iOS activity state: not again for an update
    // that already ended (also when nothing is shown, for example with
    // notifications blocked, as long as it was reported started). Last: an end
    // that the system refused to show has not ended it.
    if (emit && (running || wasKnown)) emit("ended", id);
  }

  /** Whether the system shows a notification for {@code id}, running or ended. */
  private static boolean isListed(Context c, String id) {
    for (StatusBarNotification n : manager(c).getActiveNotifications()) {
      if (n.getId() == NOTIFICATION_ID && (TAG_PREFIX + id).equals(n.getTag())) return true;
    }
    return false;
  }

  /** Ids whose ended notification this process posted (endAll removes them). */
  private static final Set<String> keptEnded = new java.util.HashSet<>();

  /** Content and remote flag of the latest post of each running update, in this process. */
  private static final Map<String, Object[]> lastPosted = new HashMap<>();

  private static void forgetLastPosted(String id) {
    synchronized (lastPosted) {
      lastPosted.remove(id);
    }
  }

  /** Forgets what this process posted for {@code id} (also used by tests, as after a restart). */
  static void forgetPostsInProcess(String id) {
    forgetLastPosted(id);
    synchronized (recentlyPosted) {
      recentlyPosted.remove(id);
    }
  }

  /** Keys of the content that an ended update does not keep. */
  private static final String[] RUNNING_ONLY_KEYS = {
    "timerStart", "timerEnd", "showChronometer", "actions", "endAt", "endedContent",
    "removeAtEnd", "maxDurationMillis", "timeoutAfterMillis", "alert",
    "removeAtCountdownEnd",
  };

  /**
   * {@code content} as an ended update shows it: without running timers (a countdown would run
   * past zero), buttons and running-only options.
   */
  static JSONObject endedContent(JSONObject content) throws JSONException {
    JSONObject out = new JSONObject(content.toString());
    for (String key : RUNNING_ONLY_KEYS) out.remove(key);
    org.json.JSONArray metrics = out.optJSONArray("metrics");
    if (metrics != null) {
      org.json.JSONArray still = new org.json.JSONArray();
      for (int i = 0; i < metrics.length(); i++) {
        JSONObject m = metrics.optJSONObject(i);
        String type = m == null ? "" : m.optString("type");
        if (!type.equals("timer") && !type.equals("stopwatch")) still.put(metrics.get(i));
      }
      if (still.length() != metrics.length()) {
        out.remove("criticalMetric");
        if (still.length() == 0) out.remove("metrics");
        else out.put("metrics", still);
      }
    }
    return out;
  }

  /** How long an ended update stays at most, as on iOS (four hours). */
  static final long MAX_ENDED_MS = 4 * 60 * 60 * 1000L;

  /**
   * How long an ended update stays for {@code dismissAfterSeconds}: a
   * negative value (no duration given) keeps it the longest.
   */
  static long keepEndedMillis(double dismissAfterSeconds) {
    if (dismissAfterSeconds < 0 || Double.isNaN(dismissAfterSeconds)) return MAX_ENDED_MS;
    return Math.max(1, Math.min((long) (dismissAfterSeconds * 1000), MAX_ENDED_MS));
  }

  /** The running live update {@code id} as the system shows it, or {@code null}. */
  @Nullable
  private static Notification activeNotification(Context c, String id) {
    for (StatusBarNotification n : manager(c).getActiveNotifications()) {
      if (n.getId() == NOTIFICATION_ID && (TAG_PREFIX + id).equals(n.getTag())) {
        Notification notification = n.getNotification();
        boolean running =
            (notification.flags & Notification.FLAG_ONGOING_EVENT) != 0
                || notification.extras.getBoolean(EXTRA_STALE, false);
        return running ? notification : null;
      }
    }
    return null;
  }

  /**
   * {@code shown} as an ended update: the same content, but no longer ongoing
   * or promoted, without buttons or running chronometer, removed by a tap and
   * not reported as dismissed when swiped away.
   */
  @RequiresApi(26)
  private static Notification.Builder endedLook(Context c, Notification shown) {
    // The recovered builder writes into the notification it was made from,
    // and build() keeps its actions when the builder has none: drop them on
    // a copy.
    Notification copy = shown.clone();
    copy.actions = null;
    if (Build.VERSION.SDK_INT >= 36) copy.flags &= ~Notification.FLAG_PROMOTED_ONGOING;
    copy.extras.remove(EXTRA_STALE);
    copy.extras.remove(EXTRA_KEYED);
    copy.extras.remove(EXTRA_END_AT);
    Notification.Builder b =
        Notification.Builder.recoverBuilder(c, copy)
            .setOngoing(false)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setDeleteIntent(null)
            .setUsesChronometer(false)
            .setChronometerCountDown(false)
            .setActions();
    // A chronometer's base would show as a time in the future or the past.
    if (shown.extras.getBoolean(Notification.EXTRA_SHOW_CHRONOMETER, false)) {
      b.setWhen(System.currentTimeMillis());
    }
    // Time metrics (Android 17) would keep running: no metric style, unless
    // none runs (a notification posted before the mark existed has none).
    String template = copy.extras.getString(Notification.EXTRA_TEMPLATE);
    if (template != null
        && template.endsWith("MetricStyle")
        && !copy.extras.getBoolean(EXTRA_METRICS_FIXED, false)) {
      b.setStyle(null);
    }
    // A bar made from the time of a countdown with a start would stop where
    // it is: none, as in the ended content.
    if (copy.extras.getBoolean(EXTRA_TIMER_PROGRESS, false)) {
      if (template != null && template.endsWith("ProgressStyle")) {
        // The text wraps when expanded, as without a progress style.
        CharSequence text = copy.extras.getCharSequence(Notification.EXTRA_TEXT);
        b.setStyle(
            text == null || text.length() == 0
                ? null
                : new Notification.BigTextStyle().bigText(text));
      }
      b.setProgress(0, 0, false);
    }
    requestPromotedOngoing(b, false);
    // Custom layouts: the progress and timer views (the system template's
    // are handled above). A paused timer stays, as in the ended content.
    boolean pausedTimer = copy.extras.getBoolean(EXTRA_TIMER_PAUSED, false);
    LiveUpdatesCustomLayout.hideRunning(c, copy.contentView, pausedTimer);
    if (copy.bigContentView != copy.contentView) {
      LiveUpdatesCustomLayout.hideRunning(c, copy.bigContentView, pausedTimer);
    }
    android.os.Bundle extras = b.getExtras();
    extras.remove(EXTRA_STALE);
    extras.remove(EXTRA_KEYED);
    extras.remove(EXTRA_END_AT);
    if (copy.publicVersion != null) b.setPublicVersion(endedLook(c, copy.publicVersion).build());
    return b;
  }

  /** Directory where Dart stores images referenced by {@code "image"}. */
  @Nullable
  public static String imageDirectory() {
    Context c = context;
    return c == null ? null : imageDir(c).getPath();
  }

  static java.io.File imageDirectory(Context c) {
    return imageDir(c);
  }

  /**
   * Outside the cache, which the system may clear while a shown or scheduled update still needs an
   * image, and outside backups (Dart removes the files it no longer needs).
   */
  private static java.io.File imageDir(Context c) {
    return new java.io.File(c.getNoBackupFilesDir(), "live_updates");
  }

  /** Whether {@code name} is a file name in the image directory only, as on iOS. */
  static boolean isImageName(@Nullable String name) {
    return name != null && !name.isEmpty() && !name.contains("/") && !name.startsWith(".");
  }

  /**
   * The image file {@code name}: in {@link #imageDir}, else in the cache, where versions before
   * 0.8.0 stored images (content scheduled by such a version still names them), if it is there.
   */
  static java.io.File imageFile(Context c, String name) {
    java.io.File file = new java.io.File(imageDir(c), name);
    if (file.exists()) return file;
    java.io.File old = new java.io.File(new java.io.File(c.getCacheDir(), "live_updates"), name);
    return old.exists() ? old : file;
  }

  /** Ids of live updates currently shown. */
  @NonNull
  public static String[] activeIds() {
    Context c = context;
    if (c == null) return new String[0];
    Set<String> ids = new LinkedHashSet<>();
    for (StatusBarNotification n : manager(c).getActiveNotifications()) {
      String tag = n.getTag();
      if (n.getId() == NOTIFICATION_ID && tag != null && tag.startsWith(TAG_PREFIX)) {
        Notification notification = n.getNotification();
        if ((notification.flags & Notification.FLAG_ONGOING_EVENT) != 0
            || notification.extras.getBoolean(EXTRA_STALE, false)) {
          ids.add(tag.substring(TAG_PREFIX.length()));
        }
      }
    }
    long now = SystemClock.uptimeMillis();
    synchronized (recentlyPosted) {
      recentlyPosted.values().removeIf(t -> now - t > RECENT_MS);
      recentlyEnded.values().removeIf(t -> now - t > RECENT_MS);
      ids.addAll(recentlyPosted.keySet());
      ids.removeAll(recentlyEnded.keySet());
    }
    return ids.toArray(new String[0]);
  }

  /** Ids of live updates currently shown, running or ended (the notification kept after the end). */
  @NonNull
  public static String[] activeIdsIncludingEnded() {
    Context c = context;
    if (c == null) return new String[0];
    Set<String> ids = new LinkedHashSet<>(java.util.Arrays.asList(activeIds()));
    for (StatusBarNotification n : manager(c).getActiveNotifications()) {
      String tag = n.getTag();
      if (n.getId() == NOTIFICATION_ID && tag != null && tag.startsWith(TAG_PREFIX)) {
        ids.add(tag.substring(TAG_PREFIX.length()));
      }
    }
    // Ended a moment ago: the system may not list the kept notification yet.
    synchronized (keptEnded) {
      ids.addAll(keptEnded);
    }
    Set<String> shown = new LinkedHashSet<>();
    for (String id : ids) {
      if (isShownOrEnded(stateOf(id))) shown.add(id);
    }
    return shown.toArray(new String[0]);
  }

  private static boolean isShownOrEnded(@Nullable String state) {
    return "active".equals(state) || "stale".equals(state) || "ended".equals(state);
  }

  /**
   * Applies a remote payload, e.g. an FCM data message. Keys: {@code live_updates_event} (start,
   * update or end), {@code live_updates_id} and {@code live_updates_content} (content JSON).
   * Returns {@code false} when the payload is not a live_updates message (no {@code
   * live_updates_event}); throws {@link JSONException} for a live_updates message it cannot apply
   * (an unknown event, no id, start or update without content, content that is not a JSON
   * object) and for a payload that is not a JSON object itself, without quoting the payload.
   */
  public static boolean handleRemotePayload(@NonNull String json) throws JSONException {
    synchronized (stateLock) {
      return handleRemotePayloadLocked(json);
    }
  }

  /**
   * {@code json} as an object. For text that is not one, the error names it as {@code what} and
   * does not quote it, as the error of JSONObject does: it can hold private data, and errors reach
   * logs.
   */
  static JSONObject parse(String json, String what) throws JSONException {
    try {
      return new JSONObject(json);
    } catch (JSONException e) {
      throw new JSONException(what + " is not a JSON object");
    }
  }

  private static boolean handleRemotePayloadLocked(String json) throws JSONException {
    JSONObject data = parse(json, "The payload");
    if (!data.has("live_updates_event")) return false;
    // A live_updates message that cannot be applied fails, so a server's mistake shows up. The
    // errors do not quote the payload.
    String event = data.optString("live_updates_event", "");
    if (!event.equals("start") && !event.equals("update") && !event.equals("end")) {
      throw new JSONException("live_updates_event is not start, update or end");
    }
    // optString reads a null as the text "null".
    String id = data.isNull("live_updates_id") ? "" : data.optString("live_updates_id", "");
    if (id.isEmpty()) throw new JSONException("live_updates_id is missing");
    String content = data.has("live_updates_content") ? data.getString("live_updates_content") : null;
    if (content == null && !event.equals("end")) {
      throw new JSONException("live_updates_content is missing");
    }
    // Read before anything changes: content that is not a JSON object fails the payload and
    // changes nothing (no dismissal forgotten, no push time noted, nothing reported).
    if (content != null) parse(content, "live_updates_content");
    Context c = requireContext();
    // Early updates whose start never came: their content can be personal, and the preferences
    // are backed up, so they go once stale, whatever this message does.
    pruneEarlyUpdates(c, readEarlyUpdates(c));
    // Push messages can come late, twice or out of order: one sent before what was applied
    // last is dropped.
    Long sent = pushSeconds(data);
    if (sent != null && pushOutdated(c, id, sent)) {
      Log.i(LOG_TAG, "A remote " + event + " older than the one applied last was dropped");
      return true;
    }
    // First the buttons that the new content stops, whatever fails after that. Then its time is
    // written to disk (pushApplied), and only then it is shown: if showing it fails or the
    // process ends, an older push that comes later must not bring back what is over.
    Content arrived = null;
    if (content != null) {
      JSONObject sentContent = parse(content, "live_updates_content");
      arrived = new Content(c, id, event.equals("end") ? sentContent : remoteContent(c, content));
    }
    switch (event) {
      case "start":
        {
          clearDismissed(c, id);
          if (sent != null) pushApplied(c, id, sent);
          // An update sent after this start that came before it. It is kept until its own time is
          // written: if this start cannot be shown, it waits for the next one.
          JSONObject early = freshEarlyUpdate(c, id);
          // Nothing could be shown: post nothing, so nothing is reported
          // started (as for local starts and schedules).
          String reason = notShowableReason(c, content, true);
          if (reason != null) {
            Log.w(LOG_TAG, "A remote live update was not shown: " + reason);
            return true;
          }
          // A swipe of what was shown before, reported late, must not remove this one.
          takeRemovalToken(c, id, null);
          boolean newer = sent != null && early != null && early.optLong("t") > sent;
          String later = newer ? optString(early, "c") : null;
          JSONObject next = later == null ? null : remoteContent(c, later);
          if (next != null) askForTheUnlockOf(next, arrived.json);
          post(arrived, true, true);
          Content update = next == null ? null : new Content(c, id, next);
          if (update != null) pushApplied(c, id, early.optLong("t"));
          dropEarlyUpdate(c, id, null);
          if (update != null && notShowableReason(c, later, true) == null) {
            post(update, true, true);
          }
          return true;
        }
      case "update":
        // Do not bring back an update that ended or that the user dismissed. One that changed
        // nothing does not count: a start sent before it may still come, and then this one
        // (see keepEarlyUpdate).
        if (!isDismissed(c, id) && isShown(id)) {
          if (sent != null) pushApplied(c, id, sent);
          post(arrived, true, true);
        } else if (sent != null) {
          keepEarlyUpdate(c, id, sent, content);
        }
        return true;
      default:
        {
          // Final content only for an update that is shown: never bring back
          // one the user dismissed. Without a dismiss time it stays for four
          // hours, as with LiveUpdate.end().
          boolean dismissed = isDismissed(c, id);
          boolean visible = isShown(id) && !dismissed;
          // Also when nothing is shown: a start sent before it may still come.
          if (sent != null) pushApplied(c, id, sent);
          dropEarlyUpdate(c, id, sent);
          end(
              id,
              visible ? arrived : null,
              // Missing or not a number: the default (NaN keeps it the longest).
              data.has("live_updates_dismiss_after")
                  ? data.optDouble("live_updates_dismiss_after", Double.NaN)
                  : -1,
              true,
              // Reported once, as by LiveUpdate.end, also when it is no longer shown.
              !dismissed,
              // As on iOS: the key stays dismissed (a remote start shows it again).
              true);
          return true;
        }
    }
  }

  /**
   * Remote content as posted: without its alert when it has an {@code "androidAlert"} that is not
   * true (such as {@code false}), as servers sent before 0.8.0 to keep Android quiet (0.8.0
   * removed the key), so updating the app does not make their updates alert.
   */
  private static JSONObject remoteContent(Context c, String json) throws JSONException {
    JSONObject content = parse(json, "live_updates_content");
    if (content.has("androidAlert")) {
      // As before 0.8.0: a value that is not true (false, "false", null) kept it silent.
      boolean silent = !content.optBoolean("androidAlert", false);
      content.remove("androidAlert");
      if (silent && content.remove("alert") != null && isDebuggable(c)) {
        Log.w(
            LOG_TAG,
            "A remote update came with \"androidAlert\": false, which only keeps it silent for"
                + " servers written before 0.8.0: leave \"alert\" out of what you send to Android"
                + " instead.");
      }
    }
    return warnIfUntitled(content);
  }

  /** How long an update that came before its start is kept. */
  static final long EARLY_UPDATE_KEEP_MS = 60_000;

  /** At most this many updates that came before their start are kept (the oldest go first). */
  static final int MAX_EARLY_UPDATES = 16;

  /**
   * Keeps a remote update of {@code id}, which is not shown, unless a newer one is kept. Under
   * stateLock.
   */
  private static void keepEarlyUpdate(Context c, String id, long sent, String content) {
    try {
      new JSONObject(content);
    } catch (JSONException e) {
      return; // Malformed: dropped, as an update of an update that is not shown was before.
    }
    JSONObject all = readEarlyUpdates(c);
    JSONObject kept = all.optJSONObject(id);
    if (kept != null && kept.optLong("t") > sent) return;
    try {
      all.remove(id);
      all.put(
          id,
          new JSONObject().put("t", sent).put("c", content).put("s", System.currentTimeMillis()));
    } catch (JSONException e) {
      return;
    }
    writeEarlyUpdates(c, all);
  }

  /** The kept update of {@code id} if it is still fresh, else {@code null}. Under stateLock. */
  @Nullable
  private static JSONObject freshEarlyUpdate(Context c, String id) {
    JSONObject kept = readEarlyUpdates(c).optJSONObject(id);
    if (kept == null) return null;
    long age = System.currentTimeMillis() - kept.optLong("s");
    return age >= 0 && age <= EARLY_UPDATE_KEEP_MS ? kept : null;
  }

  /** Forgets the kept update of {@code id} sent at or before {@code sent} (all without). */
  private static void dropEarlyUpdate(Context c, String id, @Nullable Long sent) {
    JSONObject all = readEarlyUpdates(c);
    JSONObject kept = all.optJSONObject(id);
    if (kept == null || (sent != null && kept.optLong("t") > sent)) return;
    all.remove(id);
    writeEarlyUpdates(c, all);
  }

  /**
   * Remote updates of an update that is not shown, sent with a timestamp: id -> {"t": seconds
   * sent, "c": content, "s": ms when kept}. FCM may deliver an update before the start sent before
   * it; the start applies the latest one, if newer.
   */
  private static JSONObject readEarlyUpdates(Context c) {
    try {
      String stored = LiveUpdatesStore.content(c, LiveUpdatesStore.EARLY_UPDATES);
      return stored == null ? new JSONObject() : new JSONObject(stored);
    } catch (JSONException e) {
      return new JSONObject();
    }
  }

  /** Stores {@code all} again if any of it is stale, so that stale content does not stay. */
  private static void pruneEarlyUpdates(Context c, JSONObject all) {
    long now = System.currentTimeMillis();
    for (java.util.Iterator<String> it = all.keys(); it.hasNext(); ) {
      JSONObject entry = all.optJSONObject(it.next());
      long age = entry == null ? -1 : now - entry.optLong("s");
      if (age < 0 || age > EARLY_UPDATE_KEEP_MS) {
        writeEarlyUpdates(c, all);
        return;
      }
    }
  }

  /** Stores {@code all} without the stale ones, and without the oldest beyond the most. */
  private static void writeEarlyUpdates(Context c, JSONObject all) {
    long now = System.currentTimeMillis();
    List<String> ids = new ArrayList<>();
    for (java.util.Iterator<String> it = all.keys(); it.hasNext(); ) ids.add(it.next());
    for (String id : ids) {
      JSONObject entry = all.optJSONObject(id);
      long age = entry == null ? -1 : now - entry.optLong("s");
      if (age < 0 || age > EARLY_UPDATE_KEEP_MS) all.remove(id);
    }
    // Kept longest ago first (insertion order).
    for (String id : ids) {
      if (all.length() <= MAX_EARLY_UPDATES) break;
      all.remove(id);
    }
    LiveUpdatesStore.putContent(
        c, LiveUpdatesStore.EARLY_UPDATES, all.length() == 0 ? null : all.toString());
  }

  /** Stored push times: id -> {"t": seconds sent, "l": changed on the device since, "s": ms}. */
  private static final String PREF_PUSH_TIMES = "pushTimes";

  /** At most this many push times are kept (the ones changed longest ago go first). */
  static final int MAX_PUSH_TIMES = 200;

  /**
   * How long the push time of an update that is no longer shown is kept: longer than a message
   * can wait for delivery (at most four weeks).
   */
  static final long PUSH_TIMES_KEEP_MS = 30L * 24 * 60 * 60 * 1000;

  /**
   * The {@code live_updates_timestamp} of a payload in whole seconds (a number, or its text as data
   * messages carry it), or {@code null} without one: then it is applied as it comes.
   */
  @Nullable
  private static Long pushSeconds(JSONObject data) {
    if (!data.has("live_updates_timestamp")) return null;
    Object value = data.opt("live_updates_timestamp");
    double seconds = Double.NaN;
    if (value instanceof Number) {
      seconds = ((Number) value).doubleValue();
    } else if (value instanceof String) {
      try {
        seconds = Double.parseDouble(((String) value).trim());
      } catch (NumberFormatException e) {
        // Not a number.
      }
    }
    if (Double.isNaN(seconds) || Double.isInfinite(seconds)) {
      Log.w(LOG_TAG, "live_updates_timestamp is not a number of seconds; it is ignored");
      return null;
    }
    // Milliseconds taken for seconds would be far in the future and make every
    // later payload in seconds look older.
    if (seconds > MAX_PUSH_SECONDS) {
      Log.w(
          LOG_TAG,
          "live_updates_timestamp is too large for seconds (milliseconds?); it is ignored");
      return null;
    }
    return (long) Math.floor(seconds);
  }

  /** Larger {@code live_updates_timestamp} values (after the year 5000) are not seconds. */
  static final double MAX_PUSH_SECONDS = 1e11;

  /**
   * Whether a payload for {@code id} sent at {@code seconds} came too late: it was sent before the
   * payload applied last, or, after a change on the device since then (a call of the app, the
   * user's swipe, a timeout), in the same second or before. Only the server's times are compared,
   * so the device's clock does not matter.
   */
  private static boolean pushOutdated(Context c, String id, long seconds) {
    JSONObject entry = readPushTimes(c).optJSONObject(id);
    if (entry == null) return false;
    long last = entry.optLong("t");
    return seconds < last || (seconds == last && entry.optBoolean("l"));
  }

  /**
   * Guards each read and write of the push times: payloads are applied on a messaging thread, and
   * changes on the device come from the app and the system on others.
   */
  private static final Object pushTimesLock = new Object();

  /**
   * Records on disk that a payload for {@code id} sent at {@code seconds} is applied. Before it is
   * shown: the same payload may still come again then, but none sent before it.
   */
  private static void pushApplied(Context c, String id, long seconds) {
    synchronized (pushTimesLock) {
      JSONObject all = readPushTimes(c);
      try {
        // Last, as the newest change.
        all.remove(id);
        all.put(
            id,
            new JSONObject()
                .put("t", seconds)
                .put("l", false)
                .put("s", System.currentTimeMillis()));
      } catch (JSONException e) {
        return;
      }
      writePushTimes(c, all);
    }
  }

  /** A change of {@code id} on the device, after the payload applied last (see pushOutdated). */
  private static void changedOnDevice(Context c, String id) {
    synchronized (pushTimesLock) {
      JSONObject all = readPushTimes(c);
      JSONObject entry = all.optJSONObject(id);
      if (entry == null || entry.optBoolean("l")) return;
      try {
        all.remove(id);
        all.put(id, entry.put("l", true).put("s", System.currentTimeMillis()));
      } catch (JSONException e) {
        return;
      }
      writePushTimes(c, all);
    }
  }

  private static JSONObject readPushTimes(Context c) {
    try {
      return new JSONObject(prefs(c).getString(PREF_PUSH_TIMES, "{}"));
    } catch (JSONException e) {
      return new JSONObject();
    }
  }

  /**
   * Stores {@code all} without the times of updates no longer shown for {@link
   * #PUSH_TIMES_KEEP_MS}, and without the oldest beyond {@link #MAX_PUSH_TIMES}.
   */
  private static void writePushTimes(Context c, JSONObject all) {
    long now = System.currentTimeMillis();
    Set<String> listed = null;
    List<String> ids = new ArrayList<>();
    for (java.util.Iterator<String> it = all.keys(); it.hasNext(); ) ids.add(it.next());
    for (String id : ids) {
      JSONObject entry = all.optJSONObject(id);
      if (entry != null && now - entry.optLong("s") <= PUSH_TIMES_KEEP_MS) continue;
      if (listed == null) listed = listedIds(c);
      if (entry == null || !listed.contains(id)) all.remove(id);
    }
    // Changed longest ago first (insertion order).
    for (String id : ids) {
      if (all.length() <= MAX_PUSH_TIMES) break;
      all.remove(id);
    }
    // Written before returning: the process may end right after a remote
    // payload, and a redelivered one must still find the time.
    prefs(c).edit().putString(PREF_PUSH_TIMES, all.toString()).commit();
  }

  /** Ids the system lists, running or ended. */
  private static Set<String> listedIds(Context c) {
    Set<String> ids = new java.util.HashSet<>();
    for (StatusBarNotification n : manager(c).getActiveNotifications()) {
      String tag = n.getTag();
      if (n.getId() == NOTIFICATION_ID && tag != null && tag.startsWith(TAG_PREFIX)) {
        ids.add(tag.substring(TAG_PREFIX.length()));
      }
    }
    return ids;
  }

  /**
   * Calls {@code listener} with lifecycle events: {@code started} (new live update, local or
   * remote), {@code ended} (ended by the app, a payload or a timeout) and {@code dismissed}
   * (swiped away by the user). Starts in this process that no app engine has taken are given to
   * the first app engine that observes.
   */
  public static void observeEvents(@NonNull EventListener listener, long engineId) {
    List<String> kept;
    synchronized (actionLock) {
      eventListeners.put(engineId, listener);
      if (backgroundEngines.contains(engineId)) return;
      kept = new ArrayList<>(keptStarts);
      keptStarts.clear();
    }
    for (String id : kept) listener.onEvent("started:" + id);
  }

  /** Whether an engine other than a background one is in {@code listeners}; under actionLock. */
  private static boolean appEngineIn(Map<Long, ?> listeners) {
    for (Long engine : listeners.keySet()) if (!backgroundEngines.contains(engine)) return true;
    return false;
  }

  /** Called by the dismiss receiver when a timeout removed the update. */
  static void timedOut(Context c, String id) {
    changedOnDevice(c, id);
    forgetPostsInProcess(id);
    takeRemovalToken(c, id, null);
    LiveUpdatesScheduler.cancelEnd(c, id);
    forgetStartTime(c, id);
    synchronized (staleIds) {
      staleIds.remove(id);
    }
    synchronized (keyedIds) {
      keyedIds.remove(id);
    }
    emit("ended", id);
  }

  /**
   * Facts about the setup for {@code LiveUpdates.diagnose()}, as JSON: whether the plugin is
   * attached, the SDK level, whether notifications are enabled (and the permission granted on
   * Android 13+), the state of the notification channel {@code channelId} (Android 8.0+), whether
   * {@code POST_PROMOTED_NOTIFICATIONS} is declared and usable, exact alarms, the default icon
   * meta-data and how many presses of buttons that open the app wait for a listener.
   */
  @NonNull
  public static String diagnosticsJson(@NonNull String channelId) {
    JSONObject facts = new JSONObject();
    try {
      Context c = context;
      facts.put("attached", c != null);
      facts.put("sdk", Build.VERSION.SDK_INT);
      facts.put("release", Build.VERSION.RELEASE);
      if (c == null) return facts.toString();
      NotificationManager m = manager(c);
      facts.put("notificationsEnabled", m.areNotificationsEnabled());
      if (Build.VERSION.SDK_INT >= 33) {
        facts.put(
            "postNotificationsGranted",
            c.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                == PackageManager.PERMISSION_GRANTED);
      }
      if (Build.VERSION.SDK_INT >= 26) {
        JSONObject channel = new JSONObject();
        NotificationChannel ch = m.getNotificationChannel(channelId);
        channel.put("exists", ch != null);
        if (ch != null) {
          channel.put("importance", ch.getImportance());
          boolean groupBlocked = false;
          if (Build.VERSION.SDK_INT >= 28 && ch.getGroup() != null) {
            android.app.NotificationChannelGroup group =
                m.getNotificationChannelGroup(ch.getGroup());
            groupBlocked = group != null && group.isBlocked();
          }
          channel.put("groupBlocked", groupBlocked);
        }
        facts.put("channel", channel);
      }
      facts.put(
          "promotedDeclared",
          LiveUpdatesScheduler.declares(c, "android.permission.POST_PROMOTED_NOTIFICATIONS"));
      facts.put("canPostPromoted", canPostPromotedNotifications());
      facts.put(
          "exactAlarmDeclared",
          LiveUpdatesScheduler.declares(c, Manifest.permission.SCHEDULE_EXACT_ALARM)
              || LiveUpdatesScheduler.declares(c, "android.permission.USE_EXACT_ALARM"));
      facts.put("canScheduleExactly", LiveUpdatesScheduler.canScheduleExactly(c));
      facts.put("defaultIcon", defaultIconState(c));
      // Presses of buttons that open the app that no Dart listener took.
      facts.put("waitingOpenAppPresses", waitingOpenAppPresses(c));
    } catch (JSONException | RuntimeException | LinkageError e) {
      // JSONException only for non-finite numbers, which are not written here. A system call
      // that fails leaves the remaining facts out; Dart reports them as not found.
      logWarning(context, LOG_TAG, "Diagnostics incomplete", e);
    }
    return facts.toString();
  }

  /** Whether live updates can be scheduled: as {@link #isSupported}. */
  public static boolean canSchedule() {
    return isSupported();
  }

  /** Whether scheduled live updates are shown on time (exact alarms). */
  public static boolean canScheduleExactly() {
    Context c = context;
    return c != null && LiveUpdatesScheduler.canScheduleExactly(c);
  }

  /**
   * Opens the screen where the user allows exact alarms for this app (Android 12+); returns
   * whether it was opened.
   */
  public static boolean openExactAlarmSettings() {
    Context c = context;
    return c != null && LiveUpdatesScheduler.openExactAlarmSettings(c, activity);
  }

  /**
   * Opens the system screen where the user turns notifications for this app back on: the app's
   * notification settings (Android 8.0+), else its app details. Returns whether it was opened.
   */
  public static boolean openSettings() {
    Context c = context;
    if (c == null) return false;
    Intent intent;
    if (Build.VERSION.SDK_INT >= 26) {
      intent =
          new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
              .putExtra(Settings.EXTRA_APP_PACKAGE, c.getPackageName());
    } else {
      intent =
          new Intent(
              Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
              Uri.parse("package:" + c.getPackageName()));
    }
    Activity a = activity;
    try {
      if (a != null) {
        a.startActivity(intent);
      } else {
        c.startActivity(intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK));
      }
      return true;
    } catch (RuntimeException e) {
      // No matching screen, or an activity that is going away.
      return false;
    }
  }

  /**
   * Shows {@code json} as the live update {@code key} at {@code atMillis} (epoch ms), as {@link
   * #startOrUpdate} would then, replacing the schedule with that key. Uses an exact alarm when
   * {@code exact} and allowed, else an alarm within {@code windowMillis}.
   */
  public static void schedule(
      @NonNull String key, @NonNull String json, long atMillis, boolean exact, long windowMillis)
      throws JSONException {
    synchronized (stateLock) {
      requireShowableNow(key, json, atMillis);
      LiveUpdatesScheduler.schedule(requireContext(), key, json, atMillis, exact, windowMillis);
    }
  }

  /**
   * Moves the schedule with {@code key} to {@code atMillis}, with {@code json} as its content when
   * given. Throws when nothing is scheduled with {@code key}.
   */
  public static void reschedule(@NonNull String key, @Nullable String json, long atMillis)
      throws JSONException {
    synchronized (stateLock) {
      // Not for a key without a schedule: the scheduler reports that.
      String stored = LiveUpdatesScheduler.storedJson(requireContext(), key);
      if (stored != null) requireShowableNow(key, json != null ? json : stored, atMillis);
      LiveUpdatesScheduler.reschedule(requireContext(), key, json, atMillis);
    }
  }

  /**
   * A schedule for a time that has passed shows its update now: it fails as startOrUpdate does
   * (not for a key the user dismissed, which startOrUpdate leaves alone).
   */
  private static void requireShowableNow(String key, @Nullable String json, long atMillis)
      throws JSONException {
    Context c = requireContext();
    if (json == null || atMillis > System.currentTimeMillis()) return;
    // It arrives now, also when it is then refused.
    new Content(c, key, json);
    if (isDismissed(c, key)) return;
    requireShowable(c, json);
  }

  /** Scheduled live updates as a JSON array of {@code {"key", "at"}} (epoch seconds). */
  @NonNull
  public static String scheduledJson() {
    Context c = context;
    return c == null ? "[]" : LiveUpdatesScheduler.scheduledJson(c);
  }

  /** Cancels every schedule (not the endAt alarms of shown updates). */
  public static void cancelAllScheduled() {
    Context c = context;
    if (c == null) return;
    synchronized (stateLock) {
      LiveUpdatesScheduler.cancelAll(c);
    }
  }

  /** Cancels the schedule with {@code key}, if any. */
  public static void cancelScheduled(@NonNull String key) {
    synchronized (stateLock) {
      LiveUpdatesScheduler.cancel(requireContext(), key);
    }
  }

  /**
   * Removes every live update of this app, also ended ones (not the scheduled ones). Reports
   * {@code ended} for each running one, also when it is not shown (as far as this process knows).
   * The keys the user dismissed stay dismissed unless {@code forgetDismissed}: then startOrUpdate
   * shows them again (as on iOS, where endAll then ends the dismissed activities too).
   */
  public static void endAll(boolean forgetDismissed) throws JSONException {
    synchronized (stateLock) {
      Context c = requireContext();
      forgetAllRemovals(c, forgetDismissed);
      endedRemovalTokens.clear();
      // Also the updates reported started that are not listed, such as one removed when the
      // user turned notifications off, or one the user swiped away whose dismissal is not
      // reported yet: as after end(), the app ended it first, so a swipe reported later does
      // not hide its key.
      Set<String> ids = new LinkedHashSet<>(Arrays.asList(activeIds()));
      synchronized (known) {
        ids.addAll(known);
      }
      for (String id : ids) {
        // Never brought back, and its dismissal stays (end() would forget it).
        if (!forgetDismissed && isDismissed(c, id)) continue;
        end(id, null, 0);
      }
      // Ended notifications, also ones of an earlier process. As after end(), the system may
      // list them for a moment more.
      Set<String> removed = new LinkedHashSet<>();
      synchronized (keptEnded) {
        removed.addAll(keptEnded);
        keptEnded.clear();
      }
      for (StatusBarNotification n : manager(c).getActiveNotifications()) {
        String tag = n.getTag();
        if (n.getId() == NOTIFICATION_ID && tag != null && tag.startsWith(TAG_PREFIX)) {
          removed.add(tag.substring(TAG_PREFIX.length()));
        }
      }
      for (String id : removed) {
        manager(c).cancel(TAG_PREFIX + id, NOTIFICATION_ID);
        synchronized (keyedIds) {
          keyedIds.remove(id);
        }
        synchronized (recentlyPosted) {
          recentlyPosted.remove(id);
          recentlyEnded.put(id, SystemClock.uptimeMillis());
        }
      }
      // Nothing is shown any more: presses that open the app are stale.
      dropOpenAppPresses(c, null);
    }
  }

  /**
   * Removes the live update with {@code key} at once, running or ended, as {@code end(key, null,
   * 0)} does, also one this process knows but the system does not list (for example with
   * notifications turned off), which is reported ended. One the user dismissed stays dismissed,
   * and updates started without a key are left alone.
   */
  public static void remove(@NonNull String key) throws JSONException {
    synchronized (stateLock) {
      Context c = requireContext();
      if (isDismissed(c, key) || keyFor(c, key) == null) return;
      end(key, null, 0, false, true);
    }
  }

  static void emit(String event, String id) {
    boolean over = event.equals("ended") || event.equals("dismissed");
    if (over) {
      synchronized (known) {
        known.remove(id);
      }
    }
    List<EventListener> listeners;
    synchronized (actionLock) {
      listeners = new ArrayList<>(eventListeners.values());
      // Kept for the app's engine until it observes; not once it is over (a key that starts again
      // is a new start).
      if (event.equals("started") && !appEngineIn(eventListeners)) {
        keptStarts.add(id);
        while (keptStarts.size() > MAX_KEPT_STARTS) keptStarts.remove(0);
      } else if (over) {
        keptStarts.removeAll(java.util.Collections.singleton(id));
      }
    }
    for (EventListener l : listeners) l.onEvent(event + ":" + id);
  }

  /**
   * Calls {@code listener} with every tap as JSON ({@code {"update","key","route"}}), except the
   * tap that started the app's activity (see {@link #launchTap}). Taps that came before an app
   * engine observes are given to the first one. Each engine has its own listener.
   */
  public static void observeTaps(@NonNull RouteListener listener, long engineId) {
    List<String> pending;
    synchronized (actionLock) {
      routeListeners.put(engineId, listener);
      if (backgroundEngines.contains(engineId)) return;
      pending = new ArrayList<>(pendingTaps);
      pendingTaps.clear();
    }
    for (String tap : pending) listener.onRoute(tap);
  }

  /**
   * The tap that started the app's activity, as JSON (as {@link #observeTaps} gives taps), or
   * {@code null}. The same value until another app engine attaches.
   */
  @Nullable
  public static String launchTap(long engineId) {
    synchronized (actionLock) {
      // The background action handler's engine is not the app's.
      if (!backgroundEngines.contains(engineId)) {
        launchTapRead = true;
        launchTapReaders.add(engineId);
      }
      return launchTap;
    }
  }

  /** A tap (as JSON) or a press of a button that opens the app, read from an intent. */
  private static final class IntentEvent {
    @Nullable final String tap;
    @Nullable final String pressUpdate;
    @Nullable final String pressAction;

    IntentEvent(@Nullable String tap, @Nullable String pressUpdate, @Nullable String pressAction) {
      this.tap = tap;
      this.pressUpdate = pressUpdate;
      this.pressAction = pressAction;
    }
  }

  /**
   * The launch intent's tap or press until the plugin knows whether the activity was restored
   * ({@link #launchIntentDecided}). Guarded by actionLock.
   */
  @Nullable private static IntentEvent undecidedLaunch;

  private static boolean launchUndecided;

  /**
   * Called by the plugin with new intents (and in tests with the intent that started the activity,
   * {@code launch}): taps and presses of buttons that open the app.
   */
  static void handleIntent(@Nullable Intent intent, boolean launch) {
    IntentEvent event = readIntent(intent);
    if (event != null) deliverIntentEvent(event, launch);
  }

  /**
   * Called by the plugin with the intent that started the activity. Read (and cleared) now, before
   * Flutter reads a deep link from it; delivered by {@link #launchIntentDecided} unless the system
   * created the activity again from its saved state.
   */
  static void launchIntent(@Nullable Intent intent) {
    IntentEvent event = readIntent(intent);
    synchronized (actionLock) {
      undecidedLaunch = event;
      launchUndecided = true;
    }
  }

  /**
   * Delivers the tap or press of the intent that started the activity, unless the activity was
   * {@code restored}: the system creates an activity again with the intent that first started it
   * (after the process ended in the background, for example), which was handled then. Only the
   * first call after {@link #launchIntent} counts.
   */
  static void launchIntentDecided(boolean restored) {
    IntentEvent event;
    synchronized (actionLock) {
      if (!launchUndecided) return;
      launchUndecided = false;
      event = undecidedLaunch;
      undecidedLaunch = null;
    }
    if (event != null && !restored) deliverIntentEvent(event, true);
  }

  /**
   * The tap or press of a button that opens the app in {@code intent}, or {@code null}. Removes
   * the plugin's extras and data URI from the intent.
   */
  @Nullable
  private static IntentEvent readIntent(@Nullable Intent intent) {
    Context c = context;
    if (intent == null || c == null) return null;
    String token, actionId, updateId, route;
    boolean keyed;
    try {
      token = intent.getStringExtra(EXTRA_TOKEN);
      actionId = intent.getStringExtra(EXTRA_ACTION_ID);
      updateId = intent.getStringExtra(EXTRA_UPDATE_ID);
      route = intent.getStringExtra(EXTRA_ROUTE);
      keyed = intent.getBooleanExtra(EXTRA_TAP_KEYED, false);
    } catch (RuntimeException e) {
      return null; // Malformed extras from another app.
    }
    if (token == null && actionId == null && updateId == null && route == null) return null;
    intent.removeExtra(EXTRA_TOKEN);
    intent.removeExtra(EXTRA_ACTION_ID);
    intent.removeExtra(EXTRA_UPDATE_ID);
    intent.removeExtra(EXTRA_ROUTE);
    intent.removeExtra(EXTRA_TAP_KEYED);
    if (!isIntentToken(c, token)) return null; // Not from our notifications.
    // The data URI only keeps the PendingIntents apart; clear it before
    // Flutter reads it as a deep link (plugins see the intent first).
    Uri data = intent.getData();
    if (data != null && INTENT_SCHEME.equals(data.getScheme())) intent.setData(null);
    // Recreated from Recents: the original launch intent comes back; it was
    // handled when it first arrived.
    if ((intent.getFlags() & Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return null;
    if (actionId != null) {
      // A button that opens the app.
      return updateId != null ? new IntentEvent(null, updateId, actionId) : null;
    }
    String key;
    if (updateId != null) {
      key = keyed ? updateId : null;
    } else {
      // Notifications posted before 0.8.0 send only the route. One that
      // closed on the tap (an ended one) is no longer found.
      if (route != null) updateId = legacyTapUpdate(c, route);
      if (updateId == null) return null;
      key = keyFor(c, updateId);
    }
    JSONObject tap = new JSONObject();
    try {
      tap.put("update", updateId).put("key", key).put("route", route);
    } catch (JSONException e) {
      return null; // Only for non-finite numbers.
    }
    return new IntentEvent(tap.toString(), null, null);
  }

  private static void deliverIntentEvent(IntentEvent event, boolean launch) {
    Context c = context;
    if (c == null) return;
    if (event.pressUpdate != null && event.pressAction != null) {
      // The press waits for the app's Dart listener, however long it takes
      // to start.
      emitAction(c, event.pressUpdate, event.pressAction, null, null, true);
    } else if (event.tap != null) {
      deliverTap(event.tap, launch);
    }
  }

  /**
   * The launch tap: the first tap that started the activity while no app engine observes taps and
   * Dart has not read the launch tap. Any other tap goes to {@link #observeTaps}, so none is lost.
   */
  private static void deliverTap(String tap, boolean launch) {
    List<RouteListener> listeners;
    synchronized (actionLock) {
      boolean appObserves = appEngineIn(routeListeners);
      if (launch && !appObserves && !launchTapRead && launchTap == null) {
        launchTap = tap;
        return;
      }
      if (!appObserves) {
        pendingTaps.add(tap);
        while (pendingTaps.size() > MAX_PENDING_TAPS) pendingTaps.remove(0);
      }
      listeners = new ArrayList<>(routeListeners.values());
    }
    for (RouteListener l : listeners) l.onRoute(tap);
  }

  /**
   * The shown update whose notification an earlier version posted with a tap for {@code route}
   * (its tap carries only the route), or {@code null}.
   */
  @Nullable
  private static String legacyTapUpdate(Context c, String route) {
    Intent launch = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
    if (launch == null) return null;
    launch.setData(intentUri("tap", route, ""));
    PendingIntent tap =
        PendingIntent.getActivity(
            c, 0, launch, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_NO_CREATE);
    if (tap == null) return null;
    for (StatusBarNotification n : manager(c).getActiveNotifications()) {
      String tag = n.getTag();
      if (n.getId() == NOTIFICATION_ID
          && tag != null
          && tag.startsWith(TAG_PREFIX)
          && tap.equals(n.getNotification().contentIntent)) {
        return tag.substring(TAG_PREFIX.length());
      }
    }
    return null;
  }

  /** {@code keyed}: the id is a key (startOrUpdate, remote payloads). */
  private static void post(Content content, boolean remote, boolean keyed) {
    post(content, remote, keyed, false);
  }

  /**
   * {@code stale}: {@code content} is the ended content shown from endAt on, as a regular
   * notification that still counts as running (see {@link #EXTRA_STALE}).
   */
  private static void post(Content arrived, boolean remote, boolean keyed, boolean stale) {
    Context c = requireContext();
    String id = arrived.id;
    JSONObject content = arrived.json;
    if (!remote) changedOnDevice(c, id);
    // Survives process restarts: a notification already shown is not new.
    boolean wasShown = isShown(id);
    long now = System.currentTimeMillis();
    // When the update must be removed (maxDuration from its start, or endAt
    // with removeAtEnd), and when it becomes stale (endAt).
    long started = startTime(c, id, wasShown, now);
    long maxDuration = content.optLong("maxDurationMillis", DEFAULT_MAX_DURATION_MS);
    long removeAt = maxDuration > 0 ? started + maxDuration : 0;
    long endAt = epochMillis(content, "endAt");
    JSONObject endedContent = content.optJSONObject("endedContent");
    if (endedContent != null && optString(endedContent, "title") == null) endedContent = null;
    boolean removeAtEnd = content.optBoolean("removeAtEnd", false);
    if (endAt > 0 && removeAtEnd && (removeAt == 0 || endAt < removeAt)) removeAt = endAt;
    boolean staleAtEnd = !stale && endAt > 0 && !removeAtEnd;
    if (removeAt > 0 && removeAt <= now) {
      // Already over: never posted, and ended if it was shown.
      LiveUpdatesScheduler.cancelEnd(c, id);
      try {
        end(id, null, 0, remote, wasShown);
      } catch (JSONException e) {
        // Not without content.
      }
      return;
    }
    boolean staleNow = false;
    if (staleAtEnd) {
      JSONObject staleContent =
          endedContent == null ? null : staleContent(content, endedContent);
      if (endAt <= now) {
        // Already over: shown as stale right away.
        LiveUpdatesScheduler.cancelEnd(c, id);
        if (staleContent != null) {
          post(new Content(c, id, staleContent), remote, keyed, true);
          markStale(id);
          return;
        }
        staleNow = true;
      } else {
        LiveUpdatesScheduler.scheduleEnd(
            c, id, endAt, staleContent == null ? "" : staleContent.toString(), remote);
      }
    } else if (!stale) {
      LiveUpdatesScheduler.cancelEnd(c, id);
    }
    // New content that is not over makes a stale update active again.
    boolean activeAgain = false;
    if (!stale && !staleNow) {
      synchronized (staleIds) {
        activeAgain = staleIds.remove(id);
      }
      // After a process restart: the marker on the shown notification.
      if (!activeAgain && wasShown) activeAgain = showsStale(c, id);
    }
    synchronized (recentlyPosted) {
      recentlyEnded.remove(id);
      recentlyPosted.put(id, SystemClock.uptimeMillis());
    }
    // Runs again: a removal of what ended before must not remove it.
    endedRemovalTokens.remove(id);
    boolean isNew;
    synchronized (known) {
      isNew = known.add(id) && !wasShown;
    }
    // Before "started", so a listener can read the key at once.
    if (keyed) {
      synchronized (keyedIds) {
        keyedIds.add(id);
      }
    }
    // update() keeps the key of the shown notification.
    boolean marked = keyed || keyForId(id) != null;
    if (isNew) emit("started", id);
    // Stale: the ended content's look (not ongoing or promoted, dismissible),
    // but not cancelled by a tap, as the update keeps running.
    PendingIntent tap = tapIntent(c, id, content, marked);
    Notification.Builder b =
        stale
            ? builder(c, content, remote, true, tap).setAutoCancel(false)
            : builder(c, content, remote, false, tap);
    if (wantsAlert(content) && !mayAlert(id)) b.setOnlyAlertOnce(true);
    // The system sends the delete intent for timeouts too; the deadline lets
    // the receiver tell them from a swipe.
    long timeout = content.optLong("timeoutAfterMillis", 0);
    if (timeout > 0) timeout = Math.max(timeout, MIN_TIMEOUT_MS);
    if (removeAt > 0 && (timeout <= 0 || removeAt - now < timeout)) timeout = removeAt - now;
    // A notification's countdown cannot stop at zero and would run below it
    // (iOS stops at zero): the update is removed when it ends, unless
    // removeAtCountdownEnd is false, or endedContent replaces it by then
    // (without the timer) on time, which needs exact alarms.
    double countdownEnd = content.optDouble("timerEnd", Double.NaN);
    if (!stale
        && pausedTimerMillis(content) < 0
        && isTime(countdownEnd)
        && content.optBoolean("removeAtCountdownEnd", true)) {
      long end = (long) (countdownEnd * 1000);
      boolean replacedFirst =
          staleAtEnd
              && endedContent != null
              && endAt <= end
              && LiveUpdatesScheduler.canScheduleExactly(c);
      // When the ended content should replace it first, a later removal
      // still covers an alarm that never comes (the user can revoke exact
      // alarms, which cancels them); the replacement resets it.
      long left = (replacedFirst ? end + ENDED_CONTENT_GRACE_MS : end) - now;
      // A payload cannot make an update vanish at once (as timeoutAfter).
      if (remote) left = Math.max(left, MIN_TIMEOUT_MS);
      if (end > now && (timeout <= 0 || left < timeout)) timeout = left;
    }
    long deadline = 0;
    long elapsedDeadline = 0;
    long elapsedNow = SystemClock.elapsedRealtime();
    if (timeout > 0 && Build.VERSION.SDK_INT >= 26) {
      b.setTimeoutAfter(timeout);
      deadline = now + timeout;
      // The system counts the timeout in time since boot.
      elapsedDeadline = elapsedNow + timeout;
    }
    String removalToken = removalToken(c, id, elapsedNow);
    // Before the post: a removal of what is posted always finds its token.
    storeRemovalToken(c, id, removalToken, elapsedDeadline);
    b.setDeleteIntent(
        LiveUpdatesDismissReceiver.intent(c, id, deadline, elapsedDeadline, removalToken));
    android.os.Bundle extras = new android.os.Bundle();
    if (marked) extras.putBoolean(EXTRA_KEYED, true);
    if (stale) extras.putBoolean(EXTRA_STALE, true);
    // Lets stateOf() tell a stale update after a process restart.
    if (staleAtEnd) extras.putLong(EXTRA_END_AT, endAt);
    if (!extras.isEmpty()) b.addExtras(extras);
    if (!stale) addActions(c, b, id, content);
    synchronized (lastPosted) {
      lastPosted.put(id, new Object[] {content, remote});
    }
    boolean replacesEnded;
    synchronized (keptEnded) {
      replacesEnded = keptEnded.remove(id);
    }
    // A new update with the id of an ended one that is still shown: remove
    // that one first, so the start alerts like any other.
    if (!wasShown && !stale && (replacesEnded || isListed(c, id))) {
      manager(c).cancel(TAG_PREFIX + id, NOTIFICATION_ID);
    }
    manager(c).notify(TAG_PREFIX + id, NOTIFICATION_ID, b.build());
    if (staleNow) markStale(id);
    if (activeAgain) emit("active", id);
  }

  /**
   * Notification extra marking the ended content of a stale update: not ongoing, but still
   * listed by {@link #activeIds}.
   */
  static final String EXTRA_STALE = "com.ttechapp.live_updates.STALE";

  /**
   * Notification extra marking custom views whose {@code live_update_timer} shows a paused timer,
   * which stays when the update ends.
   */
  static final String EXTRA_TIMER_PAUSED = "com.ttechapp.live_updates.TIMER_PAUSED";

  /**
   * Notification extra marking a MetricStyle without running timers or stopwatches, which stays
   * when the update ends (a paused time it shows is left out of the text).
   */
  static final String EXTRA_METRICS_FIXED = "com.ttechapp.live_updates.METRICS_FIXED";

  /**
   * Notification extra marking a progress bar made from the time of a countdown with a start,
   * which goes when the update ends (the ended content has no running timer).
   */
  static final String EXTRA_TIMER_PROGRESS = "com.ttechapp.live_updates.TIMER_PROGRESS";

  /** Updates reported stale in this process, so each change is reported once. */
  private static final Set<String> staleIds = new java.util.HashSet<>();

  private static boolean showsStale(Context c, String id) {
    for (StatusBarNotification n : manager(c).getActiveNotifications()) {
      if (n.getId() == NOTIFICATION_ID && (TAG_PREFIX + id).equals(n.getTag())) {
        return n.getNotification().extras.getBoolean(EXTRA_STALE, false);
      }
    }
    return false;
  }

  private static void markStale(String id) {
    boolean changed;
    synchronized (staleIds) {
      changed = staleIds.add(id);
    }
    if (changed) emit("stale", id);
  }

  private static final String DEFAULT_CHANNEL = "live_updates";

  /** {@code AndroidLiveUpdateOptions.maxDuration} when the content has none: 8 hours. */
  static final long DEFAULT_MAX_DURATION_MS = 8 * 60 * 60_000L;

  private static final String PREF_START_TIMES = "startTimes";

  /**
   * When the live update {@code id} started (epoch ms), for maxDuration: now for a new one, the
   * stored time for one that is shown (later posts do not reset it).
   */
  private static long startTime(Context c, String id, boolean wasShown, long now) {
    synchronized (actionLock) {
      JSONObject times = readObject(prefs(c), PREF_START_TIMES);
      long stored = times.optLong(id, 0);
      if (wasShown && stored > 0 && stored <= now) return stored;
      try {
        if (!wasShown) {
          // Drop updates that are no longer shown.
          Set<String> shown = new java.util.HashSet<>(Arrays.asList(activeIds()));
          List<String> stale = new ArrayList<>();
          for (java.util.Iterator<String> it = times.keys(); it.hasNext(); ) {
            String key = it.next();
            if (!shown.contains(key)) stale.add(key);
          }
          for (String key : stale) times.remove(key);
        }
        times.put(id, now);
      } catch (JSONException e) {
        // Not for a number.
      }
      prefs(c).edit().putString(PREF_START_TIMES, times.toString()).apply();
      return now;
    }
  }

  private static void forgetStartTime(Context c, String id) {
    synchronized (actionLock) {
      JSONObject times = readObject(prefs(c), PREF_START_TIMES);
      if (times.remove(id) != null) {
        prefs(c).edit().putString(PREF_START_TIMES, times.toString()).apply();
      }
    }
  }

  private static JSONObject readObject(SharedPreferences prefs, String key) {
    try {
      return new JSONObject(prefs.getString(key, "{}"));
    } catch (JSONException e) {
      return new JSONObject();
    }
  }

  /** {@code key} in seconds since 1970 as epoch ms, or 0 when missing or out of range. */
  private static long epochMillis(JSONObject content, String key) {
    double seconds = content.optDouble(key, Double.NaN);
    return isTime(seconds) ? (long) (seconds * 1000) : 0;
  }

  /**
   * The notification shown from endAt on: {@code ended}'s title, body, icon (else the content's)
   * and image with the channel, small icon option, color, tap route, image shape, lock screen
   * setting, custom layout and time limits (maxDuration, timeoutAfter) of {@code content}.
   */
  static JSONObject staleContent(JSONObject content, JSONObject ended) {
    JSONObject out = new JSONObject();
    try {
      copy(
          content,
          out,
          new String[] {
            "channelId",
            "channelName",
            "icon",
            "androidSmallIcon",
            "colorArgb",
            "route",
            "imageShape",
            "androidLockScreenVisibility",
            "maxDurationMillis",
            "timeoutAfterMillis",
            "androidLayout",
            "androidExpandedLayout"
          });
      out.put("title", ended.optString("title"));
      String body = optString(ended, "body");
      if (body != null) out.put("body", body);
      // The ended icon replaces the content's icon (androidSmallIcon still
      // wins); the ended image is the only image.
      JSONObject icon = ended.optJSONObject("icon");
      if (icon != null) out.put("icon", icon);
      String image = optString(ended, "image");
      if (image != null) out.put("image", image);
    } catch (JSONException e) {
      // Cannot happen: values come from parsed JSON.
    }
    return out;
  }

  /**
   * The endAt alarm of {@code id} fired: the update becomes stale, showing its ended content
   * ({@code json}, empty for none) if it is still shown.
   */
  static void endAlarmFired(Context c, String id, String json, boolean remote) {
    if (context == null) context = c.getApplicationContext();
    synchronized (stateLock) {
      endAlarmFiredLocked(c, id, json, remote);
    }
  }

  private static void endAlarmFiredLocked(Context c, String id, String json, boolean remote) {
    if (!isShown(id) || isDismissed(c, id)) return;
    if (!json.isEmpty()) {
      try {
        post(new Content(c, id, json), remote, keyForId(id) != null, true);
      } catch (JSONException e) {
        Log.w(LOG_TAG, "endedContent: " + e.getClass().getName());
        return;
      }
    }
    markStale(id);
  }

  /**
   * Renames the channel of the content {@code json} to its {@code channelName} when the app passes
   * one that differs from the channel's name, such as after the user changed the language (Android
   * allows renaming a channel), also when the call then fails. Only for the app's own calls: not
   * for remote payloads, and not for posts of schedules and ended content, whose name may be out
   * of date. A channel that does not exist yet gets its name when the first post creates it.
   */
  private static void nameChannel(Context c, String json) throws JSONException {
    if (Build.VERSION.SDK_INT >= 26) nameChannel(c, parse(json, "The content"));
  }

  @RequiresApi(26)
  private static void nameChannel(Context c, JSONObject content) {
    String name = channelName(content);
    if (name == null) return;
    NotificationManager manager = manager(c);
    NotificationChannel channel =
        manager.getNotificationChannel(content.optString("channelId", DEFAULT_CHANNEL));
    if (channel == null || name.equals(String.valueOf(channel.getName()))) return;
    // Creating it again with its id changes its name and description, and its importance only to
    // a lower one: keep its importance and description, which are the user's to change, and its
    // group.
    NotificationChannel renamed =
        new NotificationChannel(channel.getId(), name, channel.getImportance());
    renamed.setDescription(channel.getDescription());
    renamed.setGroup(channel.getGroup());
    manager.createNotificationChannel(renamed);
  }

  /** The {@code channelName} of {@code content}; {@code null} when it has none or a blank one. */
  @Nullable
  private static String channelName(JSONObject content) {
    String name = optString(content, "channelName");
    return name == null || name.trim().isEmpty() ? null : name;
  }

  /**
   * The channel {@code content} posts to: its {@code channelId}, else the default one. Remote
   * payloads ({@code remote}) may only use the default channel or channels that already exist, so
   * a server cannot create arbitrary channels on the device: the default one instead.
   */
  @RequiresApi(26)
  private static String channelId(Context c, JSONObject content, boolean remote) {
    String channelId = content.optString("channelId", DEFAULT_CHANNEL);
    if (remote
        && !channelId.equals(DEFAULT_CHANNEL)
        && manager(c).getNotificationChannel(channelId) == null) {
      return DEFAULT_CHANNEL;
    }
    return channelId;
  }

  /**
   * Remote payloads post to {@link #channelId}. A new channel gets the
   * {@code channelName} of local content, else "Live updates"; {@link #nameChannel} renames it.
   *
   * <p>{@code ended}: final content of an ended update, no longer ongoing or promoted (its public
   * version too). {@code tap}: what a tap on the notification and on its public version opens,
   * from {@link #tapIntent}.
   */
  private static Notification.Builder builder(
      Context c,
      JSONObject content,
      boolean remote,
      boolean ended,
      @Nullable PendingIntent tap) {
    Notification.Builder b;
    if (Build.VERSION.SDK_INT >= 26) {
      String channelId = channelId(c, content, remote);
      NotificationManager manager = manager(c);
      if (manager.getNotificationChannel(channelId) == null) {
        String name = remote ? null : channelName(content);
        manager.createNotificationChannel(
            new NotificationChannel(
                channelId,
                name == null ? "Live updates" : name,
                NotificationManager.IMPORTANCE_DEFAULT));
      }
      b = new Notification.Builder(c, channelId);
    } else {
      b = new Notification.Builder(c);
    }
    b.setContentTitle(content.optString("title"))
        .setOngoing(true)
        // Only the first post alerts, unless this post asks to.
        .setOnlyAlertOnce(!wantsAlert(content))
        .setSmallIcon(smallIcon(c, content));
    String body = optString(content, "body");
    CharSequence bodyText =
        body == null
            ? null
            : LiveUpdatesApi37.styledText(
                c, body, LiveUpdatesApi37.semanticStyle(optString(content, "bodySemanticStyle")));
    if (bodyText != null) b.setContentText(bodyText);
    // Custom layouts (androidLayout) replace the system template: no progress
    // style, metrics, promotion or large icon (the layout shows the image).
    android.widget.RemoteViews[] custom =
        LiveUpdatesCustomLayout.views(c, content, ended, remote);
    String image = optString(content, "image");
    if (custom == null && isImageName(image)) {
      android.graphics.Bitmap bitmap =
          LiveUpdatesCustomLayout.decode(imageFile(c, image).getPath());
      if (bitmap != null && "circle".equals(optString(content, "imageShape"))) {
        bitmap = circleBitmap(bitmap);
      }
      if (bitmap != null) b.setLargeIcon(Icon.createWithBitmap(bitmap));
    }
    if (content.has("colorArgb")) b.setColor((int) content.optLong("colorArgb"));
    if (content.has("whenEpochMillis")) {
      b.setWhen(content.optLong("whenEpochMillis")).setShowWhen(true);
    }
    if (content.optBoolean("showChronometer", false)) b.setUsesChronometer(true);
    // LiveUpdateContent.timer: a chronometer counted by the system. A paused
    // timer has none: its time is text (the chip and the detail text).
    long paused = pausedTimerMillis(content);
    if (custom != null && paused >= 0) {
      // So that the ended look rebuilt from the shown notification keeps it.
      android.os.Bundle extras = new android.os.Bundle();
      extras.putBoolean(EXTRA_TIMER_PAUSED, true);
      b.addExtras(extras);
    }
    double timerEnd = content.optDouble("timerEnd", Double.NaN);
    double timerStart = content.optDouble("timerStart", Double.NaN);
    boolean countdown = isTime(timerEnd);
    // A countdown that is over would show below zero: no timer then.
    boolean over = countdown && timerEnd * 1000 <= System.currentTimeMillis();
    // A custom layout shows the timer in its own view (live_update_timer),
    // not a second time in the header.
    if (custom == null && paused < 0 && !over && (countdown || isTime(timerStart))) {
      b.setWhen((long) ((countdown ? timerEnd : timerStart) * 1000))
          .setShowWhen(true)
          .setUsesChronometer(true)
          .setChronometerCountDown(countdown);
    }
    // timeoutAfterMillis is applied by post(), with the other time limits.

    // The tap is made by the caller, which knows the id: tapIntent().
    if (tap != null) b.setContentIntent(tap);

    // Without a progress, a countdown with a start shows how far its time is
    // now: Android cannot fill a bar over time by itself.
    boolean ownProgress = content.has("progress") && !content.isNull("progress");
    double fraction =
        ownProgress
            ? content.optDouble("progress")
            : timerProgress(content, System.currentTimeMillis());
    boolean hasProgress = ownProgress || !Double.isNaN(fraction);
    int progress = hasProgress ? (int) Math.round(fraction * 100) : 0;
    if (custom == null && hasProgress && !ownProgress) {
      // So that the ended look rebuilt from the shown notification drops it.
      android.os.Bundle extras = new android.os.Bundle();
      extras.putBoolean(EXTRA_TIMER_PROGRESS, true);
      b.addExtras(extras);
    }
    JSONObject steps = content.optJSONObject("steps");
    int stepCount = steps == null ? 0 : stepLabels(steps).size();
    int currentStep =
        stepCount == 0 ? 0 : Math.max(0, Math.min(steps.optInt("current", 0), stepCount - 1));
    String mode = androidMode(content);
    boolean metrics = false;
    // The index of each metric that MetricStyle shows.
    List<Integer> styledMetrics = new ArrayList<>();
    boolean styled = false;
    boolean progressStyled = false;
    if (custom != null) {
      LiveUpdatesCustomLayout.apply(b, custom);
    } else if (Build.VERSION.SDK_INT >= 36 && !"classic".equals(mode)) {
      requestPromotedOngoing(b, "liveUpdate".equals(mode));
      String chip = optString(content, "shortCriticalText");
      if (chip != null) b.setShortCriticalText(chip);
      metrics =
          LiveUpdatesApi37.setMetricStyle(
              c,
              b,
              content.optJSONArray("metrics"),
              content.optInt("criticalMetric", -1),
              styledMetrics);
      if (metrics && !hasRunningMetric(content)) {
        // So that the ended look rebuilt from the shown notification keeps them.
        android.os.Bundle extras = new android.os.Bundle();
        extras.putBoolean(EXTRA_METRICS_FIXED, true);
        b.addExtras(extras);
      }
      // The chip shows a running timer by itself; a paused one as text (a
      // critical metric of MetricStyle comes first, as before a timer).
      if (chip == null && !metrics && paused >= 0) {
        b.setShortCriticalText(pausedTimerText(paused));
      }
      if (!metrics && (hasProgress || stepCount >= 2)) {
        progressStyled = true;
        b.setStyle(
            progressStyle(
                c, content, hasProgress ? fraction : (double) currentStep / (stepCount - 1)));
      }
      // Android 16+ (liveUpdate, ongoing) keeps the sub text in the header
      // (Android 17: in the title line), with or without a style.
      styled = true;
    } else if (hasProgress) {
      b.setProgress(100, progress, false);
    } else if (stepCount >= 2) {
      b.setProgress(stepCount - 1, currentStep, false);
    }
    // The body, the caption and the steps, journey and (unless MetricStyle
    // shows them) metrics as text, joined by the separator. On Android 16+
    // (liveUpdate, ongoing) they are the content text, on the line below the
    // title where iOS shows the body, the caption and the secondary row (the
    // sub text would be above it, in the header or the title line, and cut
    // off). The collapsed notification shows one line, so a long body can
    // cut off what follows; the expanded notification shows more of it (it
    // wraps the text without a progress style: BigTextStyle, which can be
    // promoted). MetricStyle shows no content text, so with it all but the
    // body are the sub text. The regular notification (classic, Android 15
    // and earlier) squeezes the sub text into the header, so there they are
    // the content text too, and lines of their own when expanded. A custom
    // layout shows each part in its own view.
    // A string only: a remote payload may send anything.
    Object captionValue = content.opt("caption");
    String caption =
        captionValue instanceof String && !((String) captionValue).isEmpty()
            ? clip((String) captionValue)
            : null;
    String separator = separator(content);
    String detail =
        custom != null
            ? null
            : detailText(content, !metrics, separator, metrics ? styledMetrics : null);
    List<CharSequence> lines = new ArrayList<>();
    boolean hasBody = body != null && !body.isEmpty();
    if (hasBody) lines.add(bodyText);
    if (caption != null) lines.add(caption);
    if (detail != null) lines.add(detail);
    if (custom == null && styled && !metrics) {
      if (!lines.isEmpty()) {
        CharSequence text = join(separator, lines);
        b.setContentText(text);
        if (!progressStyled) {
          b.setStyle(new Notification.BigTextStyle().bigText(text));
        }
      }
    } else if (custom == null) {
      if (!hasBody && !lines.isEmpty()) b.setContentText(lines.get(0));
      // MetricStyle shows no content text: without a body, the first line
      // is the sub text too, or it would not show at all. It stays the
      // content text for anything else that reads it, as the body does.
      int firstSub = metrics && !hasBody ? 0 : 1;
      if (lines.size() > firstSub) {
        if (styled) {
          b.setSubText(join(separator, lines.subList(firstSub, lines.size())));
        } else {
          // The collapsed notification shows one line: all parts on it, as
          // on Android 16+, so that values such as a paused time or a metric
          // show without expanding.
          b.setContentText(join(separator, lines));
          b.setStyle(new Notification.BigTextStyle().bigText(join("\n", lines)));
        }
      }
    }
    if (ended) {
      b.setOngoing(false).setAutoCancel(true);
      requestPromotedOngoing(b, false);
    }
    lockScreen(c, b, content, remote, ended, tap);
    return b;
  }

  /**
   * Visibility on a secure lock screen while the user hides sensitive content there: without {@code
   * androidLockScreenVisibility}, or with {@code private}, it is private, with a public version made
   * from {@code publicContent} when present (without it the system shows only basic information
   * without the content). So it is with {@code public}, which would show the content: the plugin has
   * no such setting. {@code secret} hides the notification, and so does any other value, such as a
   * misspelled {@code secret} that a server sends.
   */
  private static void lockScreen(
      Context c,
      Notification.Builder b,
      JSONObject content,
      boolean remote,
      boolean ended,
      @Nullable PendingIntent tap) {
    Object visibility =
        present(content, "androidLockScreenVisibility")
            ? content.opt("androidLockScreenVisibility")
            : "private";
    boolean secret = !"private".equals(visibility) && !"public".equals(visibility);
    b.setVisibility(secret ? Notification.VISIBILITY_SECRET : Notification.VISIBILITY_PRIVATE);
    JSONObject pub = secret ? null : content.optJSONObject("publicContent");
    if (pub == null || optString(pub, "title") == null) return;
    try {
      b.setPublicVersion(builder(c, publicContent(content, pub), remote, ended, tap).build());
    } catch (JSONException e) {
      // Cannot happen: only strings, numbers and parsed JSON values are put.
      logWarning(c, LOG_TAG, "publicContent left out", e);
    }
  }

  /** Keys of the full content that the public version keeps (the rest may be private). */
  private static final String[] PUBLIC_KEYS = {
    "channelId", "channelName", "androidSmallIcon", "icon", "colorArgb", "androidMode",
    "requestPromotion", "route", "androidSeparator",
  };

  private static final String[] PUBLIC_PROGRESS_KEYS = {
    "progress", "progressSegments", "progressPoints", "progressSemanticStyle",
  };

  private static final String[] PUBLIC_TIMER_KEYS = {
    "timerStart", "timerEnd", "timerPaused", "whenEpochMillis", "showChronometer",
  };

  /**
   * The content of the public version: {@code publicContent}'s title and body, the icon, color,
   * channel, mode and tap route of {@code content}, and its progress and timer unless {@code
   * keepProgress} or {@code keepTimer} is false (the progress of a countdown with a start needs
   * both). Images, actions, metrics, steps, the journey, the progress tracker icon and {@code
   * shortCriticalText} are left out.
   */
  static JSONObject publicContent(JSONObject content, JSONObject pub) throws JSONException {
    JSONObject out = new JSONObject();
    copy(content, out, PUBLIC_KEYS);
    boolean keepProgress = keep(pub, "keepProgress");
    if (keepProgress) copy(content, out, PUBLIC_PROGRESS_KEYS);
    if (keep(pub, "keepTimer")) copy(content, out, PUBLIC_TIMER_KEYS);
    // A countdown's start only gives its progress.
    if (!keepProgress && isTime(out.optDouble("timerEnd", Double.NaN))) out.remove("timerStart");
    out.put("title", optString(pub, "title"));
    String body = optString(pub, "body");
    if (body != null) out.put("body", body);
    return out;
  }

  /**
   * {@code true} when the key is missing or null; otherwise only a real {@code true} keeps the
   * value ({@code "false"} or {@code 0} hides it).
   */
  private static boolean keep(JSONObject pub, String key) {
    return !present(pub, key) || Boolean.TRUE.equals(pub.opt(key));
  }

  private static void copy(JSONObject from, JSONObject to, String[] keys) throws JSONException {
    for (String key : keys) {
      if (present(from, key)) to.put(key, from.get(key));
    }
  }

  static List<String> stepLabels(JSONObject steps) {
    List<String> labels = new ArrayList<>();
    org.json.JSONArray a = steps.optJSONArray("labels");
    for (int i = 0; a != null && i < a.length() && labels.size() < MAX_STEPS; i++) {
      labels.add(a.optString(i));
    }
    return labels;
  }

  private static final int MAX_DETAIL_TEXT = 80;

  /** Limit for remote payloads; more stages than segments are shown as text only. */
  private static final int MAX_STEPS = 100;

  /** Length of each segment made from steps, so {@code progress} keeps its resolution. */
  private static final int STEP_SEGMENT_LENGTH = 100;

  /** Parts joined by {@code separator}, keeping their styles. */
  private static CharSequence join(String separator, List<CharSequence> parts) {
    android.text.SpannableStringBuilder text = new android.text.SpannableStringBuilder();
    for (CharSequence part : parts) {
      if (text.length() > 0) text.append(separator);
      text.append(part);
    }
    return text;
  }

  /** The separator a {@code content} without its own uses. */
  static final String DEFAULT_SEPARATOR = " \u00b7 ";

  /** Longest {@code androidSeparator} used. */
  private static final int MAX_SEPARATOR = 10;

  /**
   * {@code androidSeparator} (AndroidLiveUpdateOptions.separator): a string of 1 to 10 UTF-16
   * code units, else the default " · ".
   */
  static String separator(JSONObject content) {
    Object value = content.opt("androidSeparator");
    return value instanceof String
            && !((String) value).isEmpty()
            && ((String) value).length() <= MAX_SEPARATOR
        ? (String) value
        : DEFAULT_SEPARATOR;
  }

  /** {@link #detailText(JSONObject, boolean, String, List)} with MetricStyle on the first three. */
  @Nullable
  static String detailText(JSONObject content, boolean withMetrics, String separator) {
    return detailText(content, withMetrics, separator, null);
  }

  /**
   * The time of a paused timer ("12:34", which has no chronometer; left out when a shown metric,
   * here or in MetricStyle, is a paused timer of the same time), "2/4 Preparing", "From → To" and,
   * with {@code withMetrics}, "Label: value unit" for numbers and text (timers are left to the
   * chronometer), joined with {@code separator}. Null when there is nothing to show.
   * {@code styledMetrics} is the index of each metric that MetricStyle shows (null: the first
   * three).
   */
  @Nullable
  static String detailText(
      JSONObject content,
      boolean withMetrics,
      String separator,
      @Nullable List<Integer> styledMetrics) {
    List<String> parts = new ArrayList<>();
    // The metrics are shown here or by MetricStyle: either way, a paused time is not repeated,
    // unless the ended look rebuilt after a restart drops the MetricStyle (a running metric).
    org.json.JSONArray all = content.optJSONArray("metrics");
    org.json.JSONArray metrics = withMetrics ? all : null;
    List<Integer> shown = new ArrayList<>();
    if (all != null && (withMetrics || !hasRunningMetric(content))) {
      if (withMetrics || styledMetrics == null) {
        for (int i = 0; i < all.length() && i < 3; i++) shown.add(i);
      } else {
        shown.addAll(styledMetrics);
      }
    }
    long paused = pausedTimerMillis(content);
    if (paused >= 0) {
      String time = pausedTimerText(paused);
      boolean inMetric = false;
      for (int i : shown) {
        JSONObject m = all.optJSONObject(i);
        String type = m == null ? "" : m.optString("type");
        boolean pausedMetric = "pausedTimer".equals(type) || "pausedStopwatch".equals(type);
        if (pausedMetric && time.equals(metricText(m))) inMetric = true;
      }
      if (!inMetric) parts.add(time);
    }
    JSONObject steps = content.optJSONObject("steps");
    if (steps != null) {
      List<String> labels = stepLabels(steps);
      if (labels.size() >= 2) {
        int current = Math.max(0, Math.min(steps.optInt("current", 0), labels.size() - 1));
        parts.add((current + 1) + "/" + labels.size() + " " + clip(labels.get(current)));
      }
    }
    JSONObject journey = content.optJSONObject("journey");
    String from = journey == null ? null : optString(journey, "from");
    String to = journey == null ? null : optString(journey, "to");
    if (from != null && to != null && !from.isEmpty() && !to.isEmpty()) {
      parts.add(clip(from) + " → " + clip(to));
    }
    for (int i = 0; metrics != null && i < metrics.length() && i < 3; i++) {
      JSONObject m = metrics.optJSONObject(i);
      String text = m == null ? null : metricText(m);
      if (text == null) continue;
      parts.add(clip(m.optString("label")) + ": " + text);
    }
    if (parts.isEmpty()) return null;
    return android.text.TextUtils.join(separator, parts);
  }

  /**
   * Whether a metric is a running timer or stopwatch. All are checked: MetricStyle shows the first
   * three that it accepts, which may come after rejected ones.
   */
  static boolean hasRunningMetric(JSONObject content) {
    org.json.JSONArray metrics = content.optJSONArray("metrics");
    for (int i = 0; metrics != null && i < metrics.length(); i++) {
      JSONObject m = metrics.optJSONObject(i);
      String type = m == null ? "" : m.optString("type");
      if ("timer".equals(type) || "stopwatch".equals(type)) return true;
    }
    return false;
  }

  /**
   * The value of metric {@code m} as text: a number or text with its unit ("4.2 km"), or the time
   * of a paused timer or stopwatch ("12:34"); null for a running timer (which text cannot count)
   * or a value of the wrong type.
   */
  @Nullable
  static String metricText(JSONObject m) {
    Object value = m.opt("value");
    String type = m.optString("type");
    if ("pausedTimer".equals(type) || "pausedStopwatch".equals(type)) {
      if (!(value instanceof Number)) return null;
      double ms = ((Number) value).doubleValue();
      if (Double.isNaN(ms) || Double.isInfinite(ms) || ms >= 1e12) return null;
      return pausedTimerText((long) Math.max(0, ms));
    }
    String text;
    if ("integer".equals(type) && value instanceof Number) {
      text = String.valueOf(((Number) value).longValue());
    } else if ("decimal".equals(type) && value instanceof Number) {
      double d = ((Number) value).doubleValue();
      if (Double.isNaN(d) || Double.isInfinite(d)) return null;
      int digits = Math.max(0, Math.min(m.optInt("fractionDigits", 1), 6));
      java.text.NumberFormat f = java.text.NumberFormat.getNumberInstance();
      f.setMaximumFractionDigits(digits);
      text = f.format(d);
    } else if ("text".equals(type) && value instanceof String) {
      text = clip((String) value);
    } else {
      return null;
    }
    String unit = optString(m, "unit");
    return text + (unit == null ? "" : " " + clip(unit));
  }

  /** {@code text} cut to the 80 UTF-16 code units the notification text uses of each part. */
  static String clip(String text) {
    if (text.length() <= MAX_DETAIL_TEXT) return text;
    int end = MAX_DETAIL_TEXT;
    // Do not split a surrogate pair.
    if (Character.isHighSurrogate(text.charAt(end - 1))) end--;
    return text.substring(0, end);
  }

  /**
   * {@code liveUpdate} (default), {@code ongoing} or {@code classic}. Payloads
   * from before {@code androidMode} existed may send {@code requestPromotion:
   * false}, which means {@code ongoing}.
   */
  static String androidMode(JSONObject content) {
    String mode = optString(content, "androidMode");
    if ("ongoing".equals(mode) || "classic".equals(mode)) return mode;
    if (mode == null && !content.optBoolean("requestPromotion", true)) return "ongoing";
    return "liveUpdate";
  }

  /**
   * Logs a warning when remote {@code content} asks for promotion without a
   * title, which Android requires to promote a notification; returns {@code
   * content}.
   */
  private static JSONObject warnIfUntitled(JSONObject content) {
    // A custom layout is never promoted (one that cannot be found falls back
    // to the system template, which can be).
    if ("liveUpdate".equals(androidMode(content))
        && !LiveUpdatesCustomLayout.found(requireContext(), content, true)
        && content.optString("title").isEmpty()) {
      Log.w(
          LOG_TAG,
          "title is empty; Android only promotes a notification to a Live Update when it has"
              + " a title.");
    }
    return content;
  }

  /** At most one requested alert per update in this interval (remote payloads included). */
  private static final long MIN_ALERT_INTERVAL_MS = 10_000;

  /**
   * Whether this post should alert: when the content has an {@code alert} object, the same one
   * that iOS shows, so one content alerts on both platforms.
   */
  static boolean wantsAlert(JSONObject content) {
    return content.optJSONObject("alert") != null;
  }

  private static final Map<String, Long> lastAlert = new HashMap<>();

  private static boolean mayAlert(String id) {
    long now = SystemClock.uptimeMillis();
    synchronized (lastAlert) {
      Long last = lastAlert.get(id);
      if (last != null && now - last < MIN_ALERT_INTERVAL_MS) return false;
      lastAlert.put(id, now);
      return true;
    }
  }

  private static boolean isTime(double seconds) {
    return !Double.isNaN(seconds) && !Double.isInfinite(seconds) && Math.abs(seconds) < 1e11;
  }

  /**
   * The milliseconds a paused timer shows ({@code timerPaused}, in seconds; at least 0), or -1
   * when the timer runs or there is none. A paused timer wins over {@code timerStart} and {@code
   * timerEnd}.
   */
  static long pausedTimerMillis(JSONObject content) {
    if (!present(content, "timerPaused")) return -1;
    double seconds = content.optDouble("timerPaused", Double.NaN);
    if (Double.isNaN(seconds) || Double.isInfinite(seconds) || seconds >= 1e9) return -1;
    return (long) (Math.max(0, seconds) * 1000);
  }

  /** {@code millis} as a chronometer shows it: "MM:SS" or "H:MM:SS". */
  static String pausedTimerText(long millis) {
    return android.text.format.DateUtils.formatElapsedTime(millis / 1000);
  }

  /**
   * How far the time of a countdown with a start ({@code timerStart} before {@code timerEnd}) is at
   * {@code nowMillis}, from 0 to 1; NaN for any other timer or none.
   */
  static double timerProgress(JSONObject content, long nowMillis) {
    if (pausedTimerMillis(content) >= 0) return Double.NaN;
    double start = content.optDouble("timerStart", Double.NaN);
    double end = content.optDouble("timerEnd", Double.NaN);
    if (!isTime(start) || !isTime(end) || start >= end) return Double.NaN;
    double fraction = (nowMillis / 1000.0 - start) / (end - start);
    return Math.max(0, Math.min(fraction, 1));
  }

  private static final long MIN_TIMEOUT_MS = 60_000;

  /** Longest window Android gives an inexact alarm: the ended content comes by then. */
  private static final long ENDED_CONTENT_GRACE_MS = 10 * 60_000;

  /**
   * {@code source} cut to a circle ({@code LiveUpdateContent.imageShape}): the middle square of the
   * picture, transparent outside the circle.
   */
  static Bitmap circleBitmap(Bitmap source) {
    int side = Math.min(source.getWidth(), source.getHeight());
    if (side <= 0) return source;
    Bitmap out = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888);
    android.graphics.BitmapShader shader =
        new android.graphics.BitmapShader(
            source,
            android.graphics.Shader.TileMode.CLAMP,
            android.graphics.Shader.TileMode.CLAMP);
    android.graphics.Matrix matrix = new android.graphics.Matrix();
    matrix.setTranslate(
        -(source.getWidth() - side) / 2f, -(source.getHeight() - side) / 2f);
    shader.setLocalMatrix(matrix);
    android.graphics.Paint paint = new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);
    paint.setShader(shader);
    new android.graphics.Canvas(out).drawCircle(side / 2f, side / 2f, side / 2f, paint);
    return out;
  }

  /** Limits for remote payloads; the system draws far fewer anyway. */
  private static final int MAX_PROGRESS_PARTS = 20;

  private static final int MAX_SEGMENT_LENGTH = 10_000;

  /**
   * Android 16 {@code ProgressStyle}: {@code progressSegments} (relative
   * lengths), {@code progressPoints} (positions from 0 to 1) and {@code
   * progressTrackerIcon}. {@code fraction} runs over the whole bar.
   */
  @androidx.annotation.RequiresApi(36)
  private static Notification.ProgressStyle progressStyle(
      Context c, JSONObject content, double fraction) {
    Notification.ProgressStyle style = new Notification.ProgressStyle();
    int total = 0;
    org.json.JSONArray segments = content.optJSONArray("progressSegments");
    if (segments != null) {
      for (int i = 0; i < segments.length() && i < MAX_PROGRESS_PARTS; i++) {
        JSONObject s = segments.optJSONObject(i);
        if (s == null) continue;
        int length = Math.max(1, Math.min(s.optInt("length", 1), MAX_SEGMENT_LENGTH));
        Notification.ProgressStyle.Segment segment = new Notification.ProgressStyle.Segment(length);
        if (s.has("colorArgb")) segment.setColor((int) s.optLong("colorArgb"));
        LiveUpdatesApi37.styleSegment(
            c, segment, LiveUpdatesApi37.semanticStyle(optString(s, "semanticStyle")));
        style.addProgressSegment(segment);
        total += length;
      }
    }
    JSONObject steps = content.optJSONObject("steps");
    int stepCount = steps == null ? 0 : stepLabels(steps).size();
    if (total == 0
        && stepCount >= 2
        && stepCount - 1 <= MAX_PROGRESS_PARTS
        && content.optJSONArray("progressPoints") == null) {
      // One segment between each pair of stages and a point at each stage
      // after the first (the system ignores a point at the start).
      int semantic = LiveUpdatesApi37.semanticStyle(optString(content, "progressSemanticStyle"));
      for (int i = 1; i < stepCount; i++) {
        Notification.ProgressStyle.Segment segment =
            new Notification.ProgressStyle.Segment(STEP_SEGMENT_LENGTH);
        LiveUpdatesApi37.styleSegment(c, segment, semantic);
        style.addProgressSegment(segment);
        style.addProgressPoint(new Notification.ProgressStyle.Point(i * STEP_SEGMENT_LENGTH));
      }
      total = (stepCount - 1) * STEP_SEGMENT_LENGTH;
    }
    if (total == 0) {
      total = 100;
      int semantic = LiveUpdatesApi37.semanticStyle(optString(content, "progressSemanticStyle"));
      if (semantic != 0 && LiveUpdatesApi37.available()) {
        Notification.ProgressStyle.Segment segment = new Notification.ProgressStyle.Segment(total);
        LiveUpdatesApi37.styleSegment(c, segment, semantic);
        style.addProgressSegment(segment);
      }
    }
    org.json.JSONArray points = content.optJSONArray("progressPoints");
    if (points != null) {
      for (int i = 0; i < points.length() && i < MAX_PROGRESS_PARTS; i++) {
        JSONObject p = points.optJSONObject(i);
        if (p == null) continue;
        double position = p.optDouble("position", Double.NaN);
        if (Double.isNaN(position)) continue;
        int at = (int) Math.round(Math.max(0, Math.min(position, 1)) * total);
        Notification.ProgressStyle.Point point = new Notification.ProgressStyle.Point(at);
        if (p.has("colorArgb")) point.setColor((int) p.optLong("colorArgb"));
        LiveUpdatesApi37.stylePoint(
            c, point, LiveUpdatesApi37.semanticStyle(optString(p, "semanticStyle")));
        style.addProgressPoint(point);
      }
    }
    JSONObject tracker = iconSpec(content, "progressTrackerIcon");
    Icon trackerIcon =
        tracker == null ? null : icon(c, tracker, TRACKER_ICON_PX, "progress tracker icon");
    if (trackerIcon != null) style.setProgressTrackerIcon(trackerIcon);
    double clamped = Double.isNaN(fraction) ? 0 : Math.max(0, Math.min(fraction, 1));
    return style.setProgress((int) Math.round(clamped * total));
  }

  /**
   * A flag of a button: off when {@code key} is missing or null, a boolean, or on for "true" in any
   * case as text. {@code null} when it cannot be read, such as a {@code 1} that a server sends for
   * {@code true}.
   */
  @Nullable
  private static Boolean flag(JSONObject action, String key) {
    if (!present(action, key)) return false;
    Object value = action.opt(key);
    if (value instanceof Boolean) return (Boolean) value;
    return "true".equalsIgnoreCase(String.valueOf(value)) ? true : null;
  }

  /** Which buttons of a content come with the unlock, by their ids. */
  private static final class UnlockIds {
    /**
     * Of those that ask for the unlock. Presses of buttons with the same id cannot be told apart,
     * so all of them do when one does.
     */
    final Set<String> asking = new HashSet<>();

    /**
     * Of those that open the app, for which the system asks for the unlock itself: they stay as
     * they are, and the others with the same id ask.
     */
    final Set<String> opening = new HashSet<>();

    UnlockIds(JSONObject content) {
      org.json.JSONArray actions = content.optJSONArray("actions");
      if (actions == null) return;
      for (int i = 0; i < actions.length(); i++) {
        JSONObject a = actions.optJSONObject(i);
        String id = a == null ? null : optString(a, "id");
        if (id == null) continue;
        Boolean opens = flag(a, "opensApp");
        // A flag that cannot be read does not open the app, but makes the system ask for the
        // unlock.
        if (opens == null || !Boolean.FALSE.equals(flag(a, "requiresUnlock"))) asking.add(id);
        if (Boolean.TRUE.equals(opens)) opening.add(id);
      }
    }

    /** Of those of which one asks for the unlock or opens the app. */
    Set<String> all() {
      Set<String> all = new HashSet<>(asking);
      all.addAll(opening);
      return all;
    }
  }

  /**
   * Content that arrived for the update {@code id}. post() and end() take nothing else, so all
   * content passes here first, wherever it comes from.
   *
   * <p>Making one stops the buttons without the unlock that the screen may still show for {@code
   * id}, when this content needs the unlock for them. So that comes before any of it is shown, and
   * also when it is not: it can be over already, end the update, or be refused, such as with
   * notifications off.
   */
  private static final class Content {
    final String id;
    final JSONObject json;

    /** Throws for text that is not a JSON object, which changes nothing. */
    Content(Context c, String id, String json) throws JSONException {
      this(c, id, parse(json, "The content"));
    }

    Content(Context c, String id, JSONObject json) {
      this.id = id;
      this.json = json;
      stopButtonsWithoutUnlock(c, id, json);
    }
  }

  /**
   * Makes the buttons without the unlock that the screen may still show for {@code id} do nothing
   * when {@code content} asks for the unlock for them, opens the app with them, or shares their id
   * with one that does. For {@link Content} only.
   *
   * <p>The system holds this, not the app: there is nothing to store that could fail or be lost
   * with the process. If the process ends right after, the old button stays without effect.
   */
  private static void stopButtonsWithoutUnlock(Context c, String id, JSONObject content) {
    if (!isValidText(id)) return;
    for (String actionId : new UnlockIds(content).all()) {
      if (isValidText(actionId)) LiveUpdatesActionReceiver.cancelWithoutUnlock(c, id, actionId);
    }
  }

  /**
   * Makes the buttons of {@code content} ask for the unlock that {@code next} needs for them, which
   * is shown right after it: the process can end in between, or {@code next} be refused.
   */
  private static void askForTheUnlockOf(JSONObject next, JSONObject content) throws JSONException {
    org.json.JSONArray actions = content.optJSONArray("actions");
    if (actions == null) return;
    Set<String> ids = new UnlockIds(next).all();
    for (int i = 0; i < actions.length(); i++) {
      JSONObject a = actions.optJSONObject(i);
      if (a != null && ids.contains(optString(a, "id"))) a.put("requiresUnlock", true);
    }
  }

  /** Whether {@code s} has no half of a surrogate pair alone, which UTF-8 cannot hold. */
  private static boolean isValidText(String s) {
    return StandardCharsets.UTF_8.newEncoder().canEncode(s);
  }

  /** Adds {@code actions} (at most three are shown by the system). */
  private static void addActions(
      Context c, Notification.Builder b, String id, JSONObject content) {
    org.json.JSONArray actions = content.optJSONArray("actions");
    if (actions == null) return;
    UnlockIds unlock = new UnlockIds(content);
    for (int i = 0; i < actions.length(); i++) {
      JSONObject a = actions.optJSONObject(i);
      if (a == null) continue;
      String actionId = optString(a, "id");
      // Its presses could not be told apart, and Dart drops them: such as remote content without
      // the id.
      if (actionId == null || actionId.isEmpty()) {
        Log.w(LOG_TAG, "A button without an id was left out");
        continue;
      }
      // Nor these: the intent of a press and the files get a "?" for what is not valid text.
      if (!isValidText(actionId) || !isValidText(id)) {
        Log.w(LOG_TAG, "A button was left out: its id or that of its update is not valid text");
        continue;
      }
      for (String key : new String[] {"opensApp", "requiresUnlock"}) {
        if (flag(a, key) == null && isDebuggable(c)) {
          Log.w(
              LOG_TAG,
              "\"" + key + "\" of a button is not true or false: its press asks for the unlock");
        }
      }
      boolean opensApp = Boolean.TRUE.equals(flag(a, "opensApp"));
      boolean requiresUnlock =
          unlock.asking.contains(actionId) || (!opensApp && unlock.opening.contains(actionId));
      PendingIntent pi;
      if (opensApp) {
        Intent launch = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
        if (launch == null) continue;
        // Added to the launch intent's flags, which start a new task.
        launch.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
        launch
            .putExtra(EXTRA_UPDATE_ID, id)
            .putExtra(EXTRA_ACTION_ID, actionId)
            .putExtra(EXTRA_TOKEN, intentToken(c));
        launch.setData(intentUri("action", id, actionId));
        pi =
            PendingIntent.getActivity(
                c, 0, launch, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
      } else if (requiresUnlock && Build.VERSION.SDK_INT < 31) {
        pi = LiveUpdatesUnlockActivity.intent(c, id, actionId);
      } else {
        pi = LiveUpdatesActionReceiver.intent(c, id, actionId, requiresUnlock);
      }
      Notification.Action.Builder action =
          new Notification.Action.Builder(actionIcon(c, a), a.optString("title"), pi);
      if (requiresUnlock && Build.VERSION.SDK_INT >= 31) {
        action.setAuthenticationRequired(true);
      }
      b.addAction(action.build());
    }
  }

  /**
   * Same as {@code Notification.Builder#setRequestPromotedOngoing}, which is
   * not in the API 36 stubs; the extra is honored from Android 16 on and is
   * not written on older versions.
   */
  private static void requestPromotedOngoing(Notification.Builder b, boolean value) {
    if (Build.VERSION.SDK_INT < 36) return;
    b.getExtras().putBoolean(EXTRA_REQUEST_PROMOTED_ONGOING, value);
  }

  private static final String EXTRA_REQUEST_PROMOTED_ONGOING = "android.requestPromotedOngoing";

  /**
   * Opens the app when the notification of the update {@code id} showing {@code content} is
   * tapped, and reports the tap with the id, the key and the content's route. {@code null} when
   * the app has no launch activity.
   */
  @Nullable
  private static PendingIntent tapIntent(Context c, String id, JSONObject content, boolean keyed) {
    Intent launch = c.getPackageManager().getLaunchIntentForPackage(c.getPackageName());
    if (launch == null) return null;
    // Added to the launch intent's flags, which start a new task.
    launch.addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP | Intent.FLAG_ACTIVITY_CLEAR_TOP);
    launch.putExtra(EXTRA_UPDATE_ID, id).putExtra(EXTRA_TOKEN, intentToken(c));
    // The tap carries the key itself: an ended notification is gone by the
    // time the app handles its tap, and with it the marker keyFor() reads.
    if (keyed) launch.putExtra(EXTRA_TAP_KEYED, true);
    String route = optString(content, "route");
    if (route != null) launch.putExtra(EXTRA_ROUTE, route);
    launch.setData(intentUri("tap", id, ""));
    return PendingIntent.getActivity(
        c, 0, launch, PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT);
  }

  /**
   * Makes each PendingIntent distinct by its data URI (request codes from
   * hashes can collide and FLAG_UPDATE_CURRENT would overwrite extras).
   */
  private static final String INTENT_SCHEME = "liveupdates";

  static Uri intentUri(String kind, String a, String b) {
    return new Uri.Builder()
        .scheme(INTENT_SCHEME)
        .authority(kind)
        .appendQueryParameter("a", a)
        .appendQueryParameter("b", b)
        .build();
  }

  /**
   * The small icon: {@code androidSmallIcon}, else {@code icon}, else the default. An icon that
   * cannot be shown falls back to the default (not to the next key), with a warning.
   */
  static Icon smallIcon(Context c, JSONObject content) {
    return iconOrDefault(c, content, "androidSmallIcon", "small icon");
  }

  private static final String ACTION_ICON = "action icon";

  /**
   * An action's icon: {@code androidIcon}, else {@code icon}, else the default. Android 7.0+
   * templates do not show it, but it is required and passed on (for example to watches).
   */
  private static Icon actionIcon(Context c, JSONObject action) {
    return iconOrDefault(c, action, "androidIcon", ACTION_ICON);
  }

  /**
   * The icon under {@code key} if present, else under {@code icon}, else the default. Only the
   * first present key is used: if it cannot be shown (including a value that is not an icon
   * object), the default is used, not the next key.
   */
  private static Icon iconOrDefault(Context c, JSONObject obj, String key, String what) {
    String chosen = present(obj, key) ? key : present(obj, "icon") ? "icon" : null;
    JSONObject spec = chosen == null ? null : iconSpec(obj, chosen);
    Icon icon = spec == null ? null : icon(c, spec, SMALL_ICON_PX, what);
    return icon != null ? icon : defaultIcon(c);
  }

  private static boolean present(JSONObject obj, String key) {
    return obj.has(key) && !obj.isNull(key);
  }

  /**
   * The drawable named by the {@link #DEFAULT_ICON_META} meta-data (or {@link
   * #FORMER_DEFAULT_ICON_META}), else the app icon. A meta-data value that is not a drawable or
   * mipmap is ignored with a warning: the system rejects a notification whose small icon cannot be
   * loaded.
   */
  static Icon defaultIcon(Context c) {
    int res = defaultIconRes;
    if (res == 0) {
      android.os.Bundle meta = appMetaData(c);
      String name = defaultIconMetaName(meta);
      if (name != null) {
        res = meta.getInt(name, 0);
        if (!isDrawable(c, res)) {
          Log.w(LOG_TAG, name + " must be android:resource=\"@drawable/...\"; using the app icon.");
          res = 0;
        }
      }
      if (res == 0) res = c.getApplicationInfo().icon;
      // An app without an icon: a system drawable, so the notification is still valid.
      if (res == 0) res = android.R.drawable.sym_def_app_icon;
      defaultIconRes = res;
    }
    return Icon.createWithResource(c, res);
  }

  /**
   * {@code "unset"} without the {@link #DEFAULT_ICON_META} meta-data, {@code "valid"} when it
   * names a drawable or mipmap, else {@code "invalid"} (the app icon is used, see {@link
   * #defaultIcon}). With only {@link #FORMER_DEFAULT_ICON_META}: {@code "formerName"} or {@code
   * "formerNameInvalid"}.
   */
  static String defaultIconState(Context c) {
    android.os.Bundle meta = appMetaData(c);
    String name = defaultIconMetaName(meta);
    if (name == null) return "unset";
    boolean valid = isDrawable(c, meta.getInt(name, 0));
    if (name.equals(FORMER_DEFAULT_ICON_META)) return valid ? "formerName" : "formerNameInvalid";
    return valid ? "valid" : "invalid";
  }

  /** The default icon meta-data the app sets: the current name first, else the former one. */
  @Nullable
  private static String defaultIconMetaName(@Nullable android.os.Bundle meta) {
    if (meta == null) return null;
    if (meta.containsKey(DEFAULT_ICON_META)) return DEFAULT_ICON_META;
    if (meta.containsKey(FORMER_DEFAULT_ICON_META)) return FORMER_DEFAULT_ICON_META;
    return null;
  }

  @Nullable
  private static android.os.Bundle appMetaData(Context c) {
    try {
      return c.getPackageManager()
          .getApplicationInfo(c.getPackageName(), PackageManager.GET_META_DATA)
          .metaData;
    } catch (PackageManager.NameNotFoundException e) {
      return null; // Our own package: cannot happen.
    }
  }

  /** Whether {@code res} is a drawable or mipmap resource. */
  private static boolean isDrawable(Context c, int res) {
    if (res == 0) return false;
    try {
      String type = c.getResources().getResourceTypeName(res);
      return "drawable".equals(type) || "mipmap".equals(type);
    } catch (RuntimeException e) {
      // Resources.NotFoundException: no such resource.
      return false;
    }
  }

  /** The icon object under {@code key}, or null (with a warning if it is not an object). */
  @Nullable
  private static JSONObject iconSpec(JSONObject content, String key) {
    if (!present(content, key)) return null;
    JSONObject spec = content.optJSONObject(key);
    if (spec == null) {
      Log.w(LOG_TAG, key + " must be an object with \"native\", \"asset\" or \"symbol\".");
    }
    return spec;
  }

  /**
   * The icon described by {@code spec} ({@code native}, {@code asset} or {@code symbol}), or null
   * with a warning when it cannot be shown.
   */
  @Nullable
  static Icon icon(Context c, JSONObject spec, int maxPx, String what) {
    String name = optString(spec, "native");
    if (name != null) {
      if (!isResourceName(name)) {
        // Without the name, which can come from a remote payload.
        Log.w(
            LOG_TAG,
            what
                + ": \"native\" is not a resource name ("
                + name.length()
                + " characters): give the name of a drawable or mipmap only.");
        return null;
      }
      Icon icon = drawable(c, name);
      if (icon == null) {
        Log.w(
            LOG_TAG,
            what
                + ": no drawable or mipmap named \""
                + name
                + "\" (give the resource name only, and keep it in release builds; see"
                + " https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/usage.md#android-icons).");
      }
      return icon;
    }
    String asset = optString(spec, "asset");
    if (asset != null) {
      if (!isAssetPath(asset)) {
        Log.w(
            LOG_TAG,
            what
                + ": \"asset\" is not the path of an asset ("
                + asset.length()
                + " characters): give the name in pubspec.yaml.");
        return null;
      }
      Icon icon = asset(c, asset, maxPx);
      if (icon == null) {
        // The name only in debug builds: unlike that of a resource it can be any text, also from a
        // remote payload.
        Log.w(
            LOG_TAG,
            what
                + ": Flutter asset "
                + (isDebuggable(c) ? "\"" + asset + "\"" : "(" + asset.length() + " characters)")
                + " not found or not an image.");
      }
      return icon;
    }
    if (optString(spec, "symbol") != null) {
      // A symbol is fine for an action: Android 7.0+ does not show action icons, so the default
      // passed on to other devices is enough. Elsewhere it is a mistake worth a warning.
      if (!ACTION_ICON.equals(what)) {
        Log.w(LOG_TAG, what + ": symbols are iOS only; using the default.");
      }
      return null;
    }
    Log.w(LOG_TAG, what + ": expected \"native\", \"asset\" or \"symbol\".");
    return null;
  }

  /**
   * Whether {@code path} is a plain relative path, so that only assets of this app can be meant: no
   * empty, "." or ".." segment, no backslash or control character.
   */
  private static boolean isAssetPath(String path) {
    if (path.isEmpty() || path.length() > 1024 || path.indexOf('\\') >= 0) return false;
    for (int i = 0; i < path.length(); i++) {
      if (Character.isISOControl(path.charAt(i))) return false;
    }
    for (String segment : path.split("/", -1)) {
      if (segment.isEmpty() || segment.equals(".") || segment.equals("..")) return false;
    }
    return true;
  }

  /** The Flutter asset {@code path} (see {@link #isAssetPath}), at most {@code maxPx}, or null. */
  @Nullable
  private static Icon asset(Context c, String path, int maxPx) {
    String key;
    try {
      key = FlutterInjector.instance().flutterLoader().getLookupKeyForAsset(path);
    } catch (RuntimeException | LinkageError e) {
      // Loader not initialized: the default location of Flutter assets.
      key = "flutter_assets/" + path;
    }
    BitmapFactory.Options bounds = new BitmapFactory.Options();
    bounds.inJustDecodeBounds = true;
    try (InputStream in = c.getAssets().open(key)) {
      BitmapFactory.decodeStream(in, null, bounds);
    } catch (IOException e) {
      return null;
    }
    if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null;
    BitmapFactory.Options options = new BitmapFactory.Options();
    options.inSampleSize = 1; // The default is 0.
    int longest = Math.max(bounds.outWidth, bounds.outHeight);
    while (longest / (options.inSampleSize * 2) >= maxPx) options.inSampleSize *= 2;
    Bitmap bitmap;
    try (InputStream in = c.getAssets().open(key)) {
      bitmap = BitmapFactory.decodeStream(in, null, options);
    } catch (IOException | RuntimeException | OutOfMemoryError e) {
      // Fall back to the default icon rather than failing the post.
      return null;
    }
    if (bitmap == null) return null;
    int w = bitmap.getWidth();
    int h = bitmap.getHeight();
    if (Math.max(w, h) > maxPx) {
      double scale = (double) maxPx / Math.max(w, h);
      bitmap =
          Bitmap.createScaledBitmap(
              bitmap,
              Math.max(1, (int) Math.round(w * scale)),
              Math.max(1, (int) Math.round(h * scale)),
              true);
    }
    return Icon.createWithBitmap(bitmap);
  }

  /** Whether {@code name} is a plain resource name: getIdentifier also accepts "pkg:type/name". */
  private static boolean isResourceName(String name) {
    return name.matches("[A-Za-z0-9_]{1,100}");
  }

  /** The app's drawable or mipmap {@code name} (see {@link #isResourceName}), or null. */
  @Nullable
  private static Icon drawable(Context c, String name) {
    int res = c.getResources().getIdentifier(name, "drawable", c.getPackageName());
    if (res == 0) res = c.getResources().getIdentifier(name, "mipmap", c.getPackageName());
    return res == 0 ? null : Icon.createWithResource(c, res);
  }

  @Nullable
  static String optString(JSONObject o, String key) {
    return o.has(key) && !o.isNull(key) ? o.optString(key) : null;
  }

  private static NotificationManager manager(Context c) {
    return (NotificationManager) c.getSystemService(Context.NOTIFICATION_SERVICE);
  }

  private static Context requireContext() {
    Context c = context;
    if (c == null) throw new IllegalStateException("live_updates is not attached to an engine");
    return c;
  }
}
