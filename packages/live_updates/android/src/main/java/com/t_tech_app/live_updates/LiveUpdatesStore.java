package com.t_tech_app.live_updates;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import android.util.Log;
import androidx.annotation.Nullable;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;
import java.util.UUID;

/**
 * The plugin's stored data.
 *
 * <p>What holds content of live updates or presses ({@link #CONTENT_KEYS}) is in files in {@link
 * Context#getNoBackupFilesDir()}, which backups leave out: see {@link #content}. The rest
 * (dismissed keys, times, tokens) is in SharedPreferences.
 *
 * <p>An app's backup can restore these preferences on another device, where they do not apply: keys
 * dismissed on the old device would stay hidden, and versions before 0.8.1 kept the schedules there
 * too. So the preferences hold an id of this install, and a copy of it is kept in a file that is not
 * backed up. When the two differ, the preferences came from a backup and are cleared before first
 * use.
 */
final class LiveUpdatesStore {
  /** The name keeps the package's former name, so that data of earlier versions is read. */
  private static final String PREFS = "com.ttechapp.live_updates";

  private static final String PREF_INSTALL_ID = "installId";
  private static final String INSTALL_ID_FILE = "live_updates.install";
  private static final String CONTENT_DIR = "live_updates_data";
  private static final String LOG_TAG = "live_updates";

  /** Schedules by key. */
  static final String SCHEDULES = "schedules";

  /** Live update id -> {@code {"at", "json" (stale content, "" for none), "remote"}}. */
  static final String ENDS = "ends";

  /** Remote updates that came before their start. */
  static final String EARLY_UPDATES = "earlyUpdates";

  /** Presses that wait for a listener or the background handler. */
  static final String PENDING_ACTIONS = "pendingActions";

  /** Presses the background handler took and has not finished. */
  static final String ACTIONS_IN_FLIGHT = "actionsInFlight";

  /** The names for {@link #content}. Versions before 0.8.1 kept them in the preferences. */
  private static final String[] CONTENT_KEYS = {
    SCHEDULES, ENDS, EARLY_UPDATES, PENDING_ACTIONS, ACTIONS_IN_FLIGHT
  };

  /**
   * What the content files hold ({@code null} for no file), once read or written. As with
   * preferences, a file is read once per process, so that a read that fails later cannot pass for
   * no content, which the next write would then replace. Guarded by lock.
   */
  private static final Map<File, String> loaded = new HashMap<>();

  private static final Object lock = new Object();
  private static volatile boolean checked;

  private LiveUpdatesStore() {}

  /** The plugin's preferences, cleared first if they were restored from another device. */
  static SharedPreferences prefs(Context c) {
    if (!checked) {
      synchronized (lock) {
        if (!checked) {
          dropRestored(c.getApplicationContext());
          moveContent(c.getApplicationContext());
          checked = true;
        }
      }
    }
    return c.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
  }

  /** Makes the next {@link #prefs} call check the preferences again (tests). */
  static void resetCheck() {
    synchronized (lock) {
      checked = false;
      loaded.clear();
    }
  }

  /** The JSON stored as {@code key} (one of {@link #CONTENT_KEYS}), or {@code null}. */
  @Nullable
  static String content(Context c, String key) {
    SharedPreferences prefs = prefs(c);
    File file = contentFile(c, key);
    synchronized (lock) {
      // Only there while its file could not be written.
      String value = prefs.getString(key, null);
      if (value != null) return value.isEmpty() ? null : value;
      if (!loaded.containsKey(file)) {
        try {
          loaded.put(file, readContent(file));
        } catch (IOException e) {
          LiveUpdatesBridge.logError(c, LOG_TAG, "Could not read stored data (" + key + ")", e);
        }
      }
      return loaded.get(file);
    }
  }

  /**
   * Stores {@code json} as {@code key} ({@code null} removes it). It is on the disk when this
   * returns: the process may end right after, such as in a receiver.
   */
  static void putContent(Context c, String key, @Nullable String json) {
    SharedPreferences prefs = prefs(c);
    synchronized (lock) {
      String value = json == null ? "" : json;
      // A value the preferences still hold wins at the next start, so it must not be an older one,
      // also when the process ends between these steps.
      boolean inPrefs = prefs.contains(key);
      if (inPrefs) prefs.edit().putString(key, value).commit();
      if (writeContent(c, key, json)) {
        if (inPrefs) removeMoved(prefs, key, value);
      } else if (!inPrefs) {
        // Such as a full disk: the preferences keep it at least for this process. The next start
        // tries to move it.
        prefs.edit().putString(key, value).commit();
      }
    }
  }

  /**
   * Moves the content an earlier version kept in the preferences into its files. A value leaves the
   * preferences only once its file is written, so that none is lost when the process ends in
   * between or the write fails: {@link #content} reads it from the preferences until then, and the
   * next start moves it.
   */
  private static void moveContent(Context c) {
    SharedPreferences prefs = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    for (String key : CONTENT_KEYS) {
      String value = prefs.getString(key, null);
      if (value == null || !writeContent(c, key, value.isEmpty() ? null : value)) continue;
      removeMoved(prefs, key, value);
    }
  }

  /**
   * Removes {@code key}, whose {@code value} is in its file. When the preferences cannot be
   * written, their file still has it: so does this process then, for {@link #putContent} to replace
   * it there first.
   */
  private static void removeMoved(SharedPreferences prefs, String key, String value) {
    if (!prefs.edit().remove(key).commit()) prefs.edit().putString(key, value).commit();
  }

  private static File contentFile(Context c, String key) {
    return new File(new File(c.getNoBackupFilesDir(), CONTENT_DIR), key + ".json");
  }

  @Nullable
  private static String readContent(File file) throws IOException {
    if (!file.exists()) return null;
    try (FileInputStream in = new FileInputStream(file)) {
      ByteArrayOutputStream out = new ByteArrayOutputStream();
      byte[] buffer = new byte[8192];
      for (int n; (n = in.read(buffer)) > 0; ) out.write(buffer, 0, n);
      return new String(out.toByteArray(), StandardCharsets.UTF_8);
    }
  }

  /**
   * Writes {@code json} to the file of {@code key} ({@code null} deletes it); {@code false} when
   * that fails. The new file replaces the old one in one step once it is on the disk, so the file
   * is never half written.
   */
  private static boolean writeContent(Context c, String key, @Nullable String json) {
    File file = contentFile(c, key);
    if (json == null) {
      if (!file.delete() && file.exists()) return false;
      loaded.put(file, null);
      return true;
    }
    File temporary = new File(file.getPath() + ".tmp");
    file.getParentFile().mkdirs();
    try (FileOutputStream out = new FileOutputStream(temporary)) {
      out.write(json.getBytes(StandardCharsets.UTF_8));
      out.getFD().sync();
    } catch (IOException e) {
      LiveUpdatesBridge.logError(c, LOG_TAG, "Could not store data (" + key + ")", e);
      return false;
    }
    if (temporary.renameTo(file)) {
      loaded.put(file, json);
      return true;
    }
    Log.w(LOG_TAG, "Could not store data (" + key + ")");
    return false;
  }

  private static void dropRestored(Context c) {
    SharedPreferences prefs = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    File file = new File(c.getNoBackupFilesDir(), INSTALL_ID_FILE);
    String stored = prefs.getString(PREF_INSTALL_ID, null);
    String local = read(file);
    if (stored != null && stored.equals(local)) return;
    boolean restored;
    if (stored != null) {
      // Written by another install: this one never kept the id.
      restored = true;
    } else if (local != null) {
      // This install wrote the file but not the preferences (it ended in between).
      restored = false;
    } else {
      // No id yet: written by an earlier version of the plugin. On a fresh install they can only
      // come from a backup.
      restored = !prefs.getAll().isEmpty() && !updatedSinceInstall(c);
    }
    if (restored) prefs.edit().clear().commit();
    String id = local != null && !restored ? local : UUID.randomUUID().toString();
    // Without the file, the id in the preferences would make the next start drop them.
    if (id.equals(local) || write(file, id)) {
      prefs.edit().putString(PREF_INSTALL_ID, id).commit();
    }
  }

  /**
   * Whether the app was updated on this device since its first install, so that preferences
   * without an id may come from an earlier version that ran here. A backup restored at install
   * and followed by an update before this version first runs is taken as this device's own:
   * Android gives no way to tell.
   */
  private static boolean updatedSinceInstall(Context c) {
    try {
      PackageInfo info = c.getPackageManager().getPackageInfo(c.getPackageName(), 0);
      return info.lastUpdateTime > info.firstInstallTime;
    } catch (PackageManager.NameNotFoundException e) {
      return false;
    }
  }

  @Nullable
  private static String read(File file) {
    if (!file.isFile()) return null;
    try (FileInputStream in = new FileInputStream(file)) {
      byte[] bytes = new byte[64];
      int n = in.read(bytes);
      if (n <= 0) return null;
      String id = new String(bytes, 0, n, StandardCharsets.UTF_8).trim();
      return id.isEmpty() ? null : id;
    } catch (IOException e) {
      return null;
    }
  }

  private static boolean write(File file, String id) {
    try (FileOutputStream out = new FileOutputStream(file)) {
      out.write(id.getBytes(StandardCharsets.UTF_8));
      out.getFD().sync();
      return true;
    } catch (IOException e) {
      return false;
    }
  }
}
