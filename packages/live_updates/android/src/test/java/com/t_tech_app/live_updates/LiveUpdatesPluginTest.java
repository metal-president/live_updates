package com.t_tech_app.live_updates;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;
import static org.robolectric.Shadows.shadowOf;

import android.app.Activity;
import android.app.Application;
import android.app.Notification;
import android.app.NotificationManager;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.os.Looper;
import android.service.notification.StatusBarNotification;
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding;
import java.lang.reflect.Proxy;
import java.util.ArrayList;
import java.util.List;
import org.json.JSONObject;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.Robolectric;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.RuntimeEnvironment;
import org.robolectric.annotation.Config;

/**
 * The launch intent of an activity that the system created again from its saved state (after the
 * process ended in the background) was handled when it first came: its tap and open-app press are
 * not delivered again.
 */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 36)
public class LiveUpdatesPluginTest {
  private final Application app = RuntimeEnvironment.getApplication();
  private final List<ActivityPluginBinding.OnSaveInstanceStateListener> saveListeners =
      new ArrayList<>();
  private NotificationManager manager;
  private LiveUpdatesPlugin plugin;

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
    manager = (NotificationManager) app.getSystemService(Context.NOTIFICATION_SERVICE);
    LiveUpdatesBridge.engineAttached(app);
    LiveUpdatesBridge.forgetKeptForTests();
    plugin = new LiveUpdatesPlugin();
  }

  @After
  public void tearDown() {
    plugin.onDetachedFromActivity();
    LiveUpdatesBridge.engineDetached(0);
  }

  /** The binding FlutterActivity gives plugins, as far as this plugin uses it. */
  private ActivityPluginBinding bindingFor(Activity activity) {
    return (ActivityPluginBinding)
        Proxy.newProxyInstance(
            ActivityPluginBinding.class.getClassLoader(),
            new Class<?>[] {ActivityPluginBinding.class},
            (proxy, method, args) -> {
              switch (method.getName()) {
                case "getActivity":
                  return activity;
                case "addOnSaveStateListener":
                  saveListeners.add((ActivityPluginBinding.OnSaveInstanceStateListener) args[0]);
                  return null;
                case "removeOnSaveStateListener":
                  saveListeners.remove(args[0]);
                  return null;
                case "hashCode":
                  return System.identityHashCode(proxy);
                case "equals":
                  return proxy == args[0];
                case "toString":
                  return "binding";
                default:
                  return null;
              }
            });
  }

  /** FlutterActivity's onCreate: attaches the engine, then passes the plugins' saved state. */
  private Activity create(Intent intent, Bundle pluginState) {
    Activity activity = Robolectric.buildActivity(Activity.class, intent).create().get();
    plugin.onAttachedToActivity(bindingFor(activity));
    for (ActivityPluginBinding.OnSaveInstanceStateListener l : new ArrayList<>(saveListeners)) {
      l.onRestoreInstanceState(pluginState);
    }
    return activity;
  }

  private Notification shown(String id) {
    for (StatusBarNotification n : manager.getActiveNotifications()) {
      if ((LiveUpdatesBridge.TAG_PREFIX + id).equals(n.getTag())) return n.getNotification();
    }
    return null;
  }

  private Intent tapIntentOf(String id) {
    return new Intent(shadowOf(shown(id).contentIntent).getSavedIntent());
  }

  private static String routeOf(String tap) throws Exception {
    return new JSONObject(tap).optString("route");
  }

  @Test
  public void aRestoredActivityDropsItsLaunchTap() throws Exception {
    String id = LiveUpdatesBridge.startOrUpdate("order-p", "{\"title\":\"A\",\"route\":\"/p\"}");
    Activity activity = create(tapIntentOf(id), new Bundle());
    shadowOf(Looper.getMainLooper()).idle();
    assertNull(LiveUpdatesBridge.launchTap(0));
    List<String> taps = new ArrayList<>();
    LiveUpdatesBridge.observeTaps(taps::add, 0);
    assertTrue(taps.isEmpty());
    // Its data URI still does not reach Flutter as a deep link.
    assertNull(activity.getIntent().getData());
  }

  @Test
  public void aRestoredActivityDropsItsOpenAppPress() throws Exception {
    String id =
        LiveUpdatesBridge.start(
            "{\"title\":\"A\",\"actions\":[{\"id\":\"track\",\"title\":\"Track\",\"opensApp\":true}]}");
    create(new Intent(shadowOf(shown(id).actions[0].actionIntent).getSavedIntent()), new Bundle());
    shadowOf(Looper.getMainLooper()).idle();
    List<String> got = new ArrayList<>();
    LiveUpdatesBridge.observeActions(got::add, 0, null, new String[0]);
    assertTrue(got.isEmpty());
  }

  @Test
  public void aNewActivityDeliversItsLaunchTap() throws Exception {
    String id = LiveUpdatesBridge.startOrUpdate("order-q", "{\"title\":\"A\",\"route\":\"/q\"}");
    create(tapIntentOf(id), null);
    shadowOf(Looper.getMainLooper()).idle();
    assertEquals("/q", routeOf(LiveUpdatesBridge.launchTap(0)));
  }

  @Test
  public void withoutSavedStateCallsTheLaunchTapIsDeliveredRightAfter() throws Exception {
    String id = LiveUpdatesBridge.startOrUpdate("order-s", "{\"title\":\"A\",\"route\":\"/s\"}");
    // A host that never passes the saved state to plugins.
    Activity activity = Robolectric.buildActivity(Activity.class, tapIntentOf(id)).create().get();
    plugin.onAttachedToActivity(bindingFor(activity));
    shadowOf(Looper.getMainLooper()).idle();
    assertEquals("/s", routeOf(LiveUpdatesBridge.launchTap(0)));
  }

  @Test
  public void theSaveStateListenerGoesWithTheActivity() {
    create(new Intent(), null);
    assertEquals(1, saveListeners.size());
    plugin.onDetachedFromActivity();
    assertTrue(saveListeners.isEmpty());
  }
}
