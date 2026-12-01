package com.t_tech_app.live_updates;

import android.content.Context;
import android.content.SharedPreferences;
import android.content.pm.PackageInfo;
import android.content.pm.PackageManager;
import androidx.annotation.Nullable;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.UUID;

/**
 * The plugin's stored data (scheduled updates, dismissed keys, queued presses and more), in
 * SharedPreferences.
 *
 * <p>An app's backup can restore these preferences on another device, where they do not apply:
 * schedules would be shown there and keys dismissed on the old device would stay hidden. So the
 * preferences hold an id of this install, and a copy of it is kept in {@link
 * Context#getNoBackupFilesDir()}, which backups leave out. When the two differ, the preferences
 * came from a backup and are cleared before first use.
 */
final class LiveUpdatesStore {
  /** The name keeps the package's former name, so that data of earlier versions is read. */
  private static final String PREFS = "com.ttechapp.live_updates";

  private static final String PREF_INSTALL_ID = "installId";
  private static final String INSTALL_ID_FILE = "live_updates.install";
  private static final Object lock = new Object();
  private static volatile boolean checked;

  private LiveUpdatesStore() {}

  /** The plugin's preferences, cleared first if they were restored from another device. */
  static SharedPreferences prefs(Context c) {
    if (!checked) {
      synchronized (lock) {
        if (!checked) {
          dropRestored(c.getApplicationContext());
          checked = true;
        }
      }
    }
    return c.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
  }

  /** Makes the next {@link #prefs} call check the preferences again (tests). */
  static void resetCheck() {
    checked = false;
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
