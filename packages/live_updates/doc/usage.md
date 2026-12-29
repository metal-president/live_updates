# Using live updates

Everything after the [quick start](../README.md#quick-start): permissions,
keys, the order of calls, and each part of a live update's content.

## Permissions and settings

The table lists what the user can allow or turn off, and how the app finds
out. Most apps
need only the first two rows: call `requestPermission()` before you start,
and offer `openSettings()` when a call fails with `disabled`.

| Setting | Platforms | Check | Ask or open | When it is off |
| --- | --- | --- | --- | --- |
| Notifications for the app (the `POST_NOTIFICATIONS` permission on Android 13+) | Android | `isSupported()` | `requestPermission()` (prompt on Android 13+), `openSettings()` | `start`, `startOrUpdate` and `update` throw a `LiveUpdateException` (`disabled`), as do `schedule` and `reschedule` with a past time; remote starts and schedules that come due show nothing ([source][android-permission]) |
| Live Activities for the app | iOS 16.2+ | `isSupported()` | `openSettings()`; `requestPermission()` only returns `isSupported()` | `start`, `startOrUpdate` and `schedule` throw a `LiveUpdateException` (`disabled`) ([source][ios-activitykit]); a schedule made before still starts (see [Scheduling](#scheduling)) |
| The notification channel | Android 8.0+ | none | `openSettings()` | `start`, `startOrUpdate` and `update` throw a `LiveUpdateException` (`disabled`), as do `schedule` and `reschedule` with a past time; schedules that come due show nothing ([source][android-channels]) |
| Live Update promotion (`POST_PROMOTED_NOTIFICATIONS`, granted at install) | Android 16 QPR1+ | `canPostPromotedNotifications()`, `LiveUpdate.isPromoted()` | none (see the promotion settings in [Platform limits](platform-limits.md)) | a regular ongoing notification ([source][android-live-update]) |
| Exact alarms (`SCHEDULE_EXACT_ALARM`, declared by your app) | Android 12+ | `canScheduleExactly()` | `openExactAlarmSettings()` | scheduled updates appear within `AndroidScheduleOptions.window`, `endedContent` within 10 minutes, or later while the device is in Doze ([source][android-alarms], [source][android-doze]) |
| Frequent updates (`NSSupportsLiveActivitiesFrequentUpdates` in the Runner `Info.plist`) | iOS | none | none | pushes with `apns-priority: 10` are limited to the hourly budget ([source][ios-push]) |

"none" means this plugin offers no call for it; the user changes the
setting in the system Settings app. `openSettings()` opens the app's page in
Settings on iOS ([source][ios-open-settings]), the app's notification
settings on Android 8.0 and later ([source][android-app-notification-settings]),
and the app's details below Android 8.0. `disabled` is the
[`reason`](../README.md#start-update-and-end) of the `LiveUpdateException`.

- **Settings change at any time,** and the plugin reports no event for it.
  Check again when the app returns to the foreground, for example with an
  `AppLifecycleListener`, before you show a "Track on Lock Screen" option.
- **Android prompt:** `requestPermission()` returns `false` without a prompt
  while no activity is attached (for example in a background handler; call
  it again from the foreground), when the user has denied the permission
  more than once ([source][android-permission-denial]), and when the
  permission is granted but notifications are turned off for the app. In
  the last two cases only Settings can turn notifications on
  (`openSettings()`).

## When the app is closed

Live updates keep showing after the user closes the app, for example by
swiping it away in the app switcher: that is what they are for, and remote
updates keep them current. The plugin does not end them then, because
neither platform tells an app reliably that it is being closed. iOS calls
`applicationWillTerminate` only when the app is not suspended
([source][ios-will-terminate]), and Android reports a removed task only to a
running service ([source][android-task-removed]), which the system stops in
the background ([source][android-background-limits]).

To make sure updates do not outlive their purpose, use what always works:

- **At the next start**, end what the previous session left, for example
  when your app only shows updates while it is in use:

  ```dart
  await LiveUpdates.endAll();
  ```

  The keys the user dismissed stay dismissed, so `startOrUpdate` still
  shows nothing for them (see [Platform guidelines](platform-limits.md#platform-guidelines)).
  When the user logs out or switches accounts, call
  `endAll(forgetDismissed: true)` to forget those too.

- **By time:** `endAt` with `endedContent`, a countdown (removed on Android
  when it ends), `AndroidLiveUpdateOptions.timeoutAfter` and `maxDuration`
  (Android 8.0 and later) end or remove an update the app never ends.
- **From your server:** send an `end` when the activity or the session is
  over (see [Remote updates](remote-updates.md)).

Live updates that start (`onStarted`) and taps (`onTap`) before your app
listens are kept for the first listener while the app's process runs: the
last 64 starts and the last 16 taps, on both platforms. The tap that
launched the app is not among them: read it with `LiveUpdates.launchTap()`.

## One live update per key

When your data already has an id, use it as the key. Calling
`startOrUpdate` again updates the same live update instead of starting a
duplicate, and `find` gets it back after an app restart. `start` starts a
new live update on every call, so use it only for something that has no id
of its own:

```dart
final shown = await LiveUpdates.startOrUpdate('order-1234', content);
if (shown == null) {
  // The user dismissed the live update with this key: nothing is shown.
}
final update = await LiveUpdates.find('order-1234');
```

`startOrUpdate` returns `null` for a key the user dismissed, and shows
nothing (see [Platform guidelines](platform-limits.md#platform-guidelines)).

`find` and `active` return running updates only. An ended update can still
be shown: after `end` for its `dismissAfter`, and on iOS also after the
system ends a Live Activity at its eight-hour limit (see
[Platform limits](platform-limits.md)). `includeEnded: true` returns those
too. To remove everything with a key, running, ended or scheduled, use
`remove`:

```dart
await LiveUpdates.remove('order-1234');
```

On Android the key is the update's id and is the same as `live_updates_id`
in remote payloads, so the app and the server address the same notification.
On iOS the key is stored in the activity's attributes; a push-to-start can set
it with `"attributes": {"key": "order-1234"}`. Unlike a remote `start` on Android,
which replaces the notification, a push-to-start with the key of a running
activity adds a second one (iOS cannot replace an activity, and does not say
which of the two is newer). Send a push-to-start only for a key that is not
running, and update a running one with its push token instead.

## Calls in order

Calls that change one live update run one after another, in the order the
app makes them, also when it does not wait for each one (for example in a
stream listener). The update then shows what was sent last:

```dart
final update = await LiveUpdates.start(content);
// Not awaited, yet applied in this order: the update ends with "Delivered".
update.update(const LiveUpdateContent(title: 'Order #1234', body: 'On the way'));
update.end(
  finalContent: const LiveUpdateContent(title: 'Order #1234', body: 'Delivered'),
);
```

- One order per live update: `LiveUpdate.update` and `LiveUpdate.end` of
  the update, and `startOrUpdate`, `remove`, `schedule`, `cancelScheduled`
  and `ScheduledLiveUpdate.reschedule` / `cancel` with its key.
- A failed call does not stop the next one, and one that takes longer than
  10 seconds no longer holds the ones after it.
- Calls to other live updates do not wait.
- `endAll` and `cancelAllScheduled` wait for the calls made before them, and
  calls made after them wait until they are done.
- Reads wait for the calls made before them, so they show what those did:
  `find`, `stateOf`, `findScheduled`, `LiveUpdate.state` and
  `LiveUpdate.isPromoted` for the calls to that live update, `active` and
  `scheduled` for all calls. A read returns once those calls are done, at
  most 10 seconds for each, for example after a `startOrUpdate` has
  downloaded its image.
- Calls made after a read do not wait for it. `active` and `scheduled` leave
  out what is added while they wait, by such a call or from elsewhere (a push,
  a schedule that comes due, the background handler), so an app that ends
  every update in the list does not end one that has just started. The next
  read has it, and `watchActive` and `onStarted` report an update that starts.
  A key that was in use already can stay in the list when a later call ends
  its update and starts it again: on Android, and for schedules, the key
  stands for whatever is shown or scheduled with it.
- Streams such as `watchActive` and `LiveUpdate.states` do not wait. They
  report each change when it happens, so use them for a screen that should
  not wait.
- All of this is for calls in one Flutter engine. The
  [background handler](#handling-presses-while-the-app-is-not-running) runs
  in another one: its calls and the app's calls to the same live update are
  applied one at a time, in the order they reach the platform, and reads do
  not wait for calls in the other engine.

## Timers

A countdown or a stopwatch keeps running between updates because the system
counts it: iOS draws it in the widget template, Android shows the
notification's chronometer. Use it instead of updating a text every second,
which uses up the update budget.

```dart
LiveUpdateContent(
  title: 'Order #1234',
  timer: LiveUpdateTimer.countdown(eta), // or LiveUpdateTimer.stopwatch(startedAt)
);
```

When a countdown ends, iOS stops it at zero and keeps showing the activity.
An Android notification's countdown cannot stop and would count below zero,
so Android 8.0 and later remove the notification when the countdown
ends: exactly, even if the app is not running, with no extra permission
([source][android-timeout-after]). The update then reports `ended`. Content
whose countdown is already over is still shown, without the timer. If an
`endedContent` is due at or before the countdown's end (see
[Ending at a time](#ending-at-a-time)), it replaces the notification instead
when the app may set exact alarms; should that alarm not come, the
notification is removed 10 minutes later. Without exact alarms the removal
wins, as the replacement could come up to 10 minutes late. Timer metrics
(`LiveUpdateMetric.timer`) do not remove the notification.

To show something else at that time on both platforms, update the content
from your server, for example to "Arrived", before the countdown ends. To
keep the Android notification after the countdown, pass
`AndroidLiveUpdateOptions(removeAtCountdownEnd: false)` (it then counts below
zero until you update it).

A countdown with a `start` also shows a progress bar for the time from
`start` to its end, such as a parking session, when the content has no
`progress` of its own:

```dart
LiveUpdateContent(
  title: 'Parking',
  timer: LiveUpdateTimer.countdown(eta, start: startedAt),
);
```

iOS fills the bar as time passes, also while the app is not running
([source][ios-progress-timer]). Android cannot fill a notification's
progress bar by itself: it shows how far the time was when the content was
posted, so update the content to move the bar (see
[Platform limits](platform-limits.md)). When the update ends, the bar goes
with the timer; to keep one, give the final content a `progress`.

`LiveUpdateTimer.paused(remaining)` shows a stopped time, such as a paused
workout. To resume, post a new `LiveUpdateTimer.countdown` that ends
`remaining` from now, or a `LiveUpdateTimer.stopwatch` that started that
long ago. Android shows a paused timer as text, in the status bar chip of
a promoted Live Update (unless `shortCriticalText` is set) and in the
notification text, because a notification's chronometer cannot be stopped
([source][android-chronometer]). A paused timer stays when the update ends.

To remove the timer, or any other value, from content you keep, use
`copyWithout`:

```dart
final arrived = content
    .copyWithout(timer: true, progress: true)
    .copyWith(body: 'At your door');
```

## Images

Pass a picture with the content. It becomes the thumbnail in the iOS widget
template (Lock Screen and Dynamic Island) and the large icon of the Android
notification (Android 17 does not show it with `metrics`):

```dart
const LiveUpdateContent(
  title: 'Courier on the way',
  image: LiveUpdateImage.asset('assets/courier.png'),
  // or LiveUpdateImage.file(path), .memory(bytes), .network(Uri.parse(url))
);
```

Images are scaled to `maxDimension` pixels (default 256), stored as PNG and
reused when the result is identical; files unused for a day are cleaned up.
`LiveUpdateImage.network` downloads the picture on every call that passes
it, so an `update` while the device is offline fails. For a picture that
stays the same across updates, download it once yourself and pass the
file or bytes. Beyond 200
files, the ones used least recently go first, but not those used within 12
hours (the longest a live update shows by default) or needed by a schedule. The images of
one call have 8 seconds, downloads and scaling together (a URL used twice
is downloaded once): a slower download fails the call, so that calls made
after it keep their order. Download from a slow source yourself and pass
the file or bytes. An image that cannot be read, downloaded or decoded, or
that has more than 52 million pixels (scale down photos of 108 or 200
megapixels first), fails the call with a `LiveUpdateException` that names
the image and the type of the error. A file is named by its path, and a URL
without its query but with its host and path, so keep secrets out of those.
A picture of `extraImages` that fails is left out instead.

To show a picture in a circle, such as a profile photo, pass
`imageShape: LiveUpdateImageShape.circle`. The middle of the picture fills
the circle. Android asks for a circle only when the large icon shows a
person, and for a square otherwise ([source][android-large-icon]):

```dart
const LiveUpdateContent(
  title: 'Courier on the way',
  image: LiveUpdateImage.asset('assets/courier.png'),
  imageShape: LiveUpdateImageShape.circle,
);
```

Where it applies:

- **iOS:** the Lock Screen thumbnail and the Dynamic Island icon, when they
  show a picture (`image`, or an icon from Flutter assets or the asset
  catalog). SF Symbols, and asset catalog images that are symbols or render
  as template, keep their shape. A logo given as a picture is cut too, also
  as `ios.islandIcon`; to keep its shape, use one of those instead.
- **Android:** the large icon. The small icon and the status bar chip keep
  the system's shape (see [Android icons](#android-icons)).
- **Custom layouts** draw pictures themselves. On iOS, pass
  `circle: state.liveUpdatesCircleImage` to `LiveUpdatesPhoto` (see
  [Fill the iOS layout](custom-layouts.md#fill-the-ios-layout)); on Android,
  `live_update_image` shows the picture uncut.

On iOS, run `dart run live_updates:create ios` again after updating the
package. Until then the widget draws the picture in its usual shape, and
[`diagnose()`](../README.md#when-nothing-appears) warns.

On iOS the widget extension cannot read the app's files, so images go through
an App Group. `create ios` sets one up by default (`group.<app bundle id>`,
or `--app-group <id>`): it adds the entitlement to both targets and writes the
`LiveUpdatesAppGroup` Info.plist key the plugin and the widget read. With
automatic signing Xcode registers the group; otherwise add it in your Apple
Developer account.

## Icons

Every icon is a `LiveUpdateIcon`: a native resource, a Flutter asset or an
SF Symbols name.

```dart
const LiveUpdateContent(
  title: 'Courier on the way',
  icon: LiveUpdateIcon.asset('assets/icons/parcel.png'), // both platforms
  ios: IosLiveUpdateOptions(
    islandIcon: LiveUpdateIcon.symbol('shippingbox.fill'), // Dynamic Island
  ),
  android: AndroidLiveUpdateOptions(
    smallIcon: LiveUpdateIcon.native('ic_stat_parcel'), // status bar
  ),
);
```

| | Android | iOS (widget template) |
| --- | --- | --- |
| `LiveUpdateIcon.native(name)` | a drawable (or mipmap): the name only, without extension or `@drawable/` | an image in the widget extension's asset catalog |
| `LiveUpdateIcon.asset(path)` | read from the app package | copied into the App Group, scaled to 120 pixels |
| `LiveUpdateIcon.symbol(name)` | not available | an SF Symbols name |

Each place shows the first icon that is set:

| Place | Icon |
| --- | --- |
| Android small icon (status bar, Live Update chip, notification header) | `android.smallIcon`, `icon`, the default |
| Android progress tracker (Android 16+) | `android.progressTrackerIcon`, else none |
| Android large icon | `image`, else none (none with a custom layout, which shows `image` itself) |
| iOS Lock Screen thumbnail | `image`, `ios.icon`, `icon`, the default |
| iOS Dynamic Island (leading side, `IosIslandContent.icon`) | `ios.islandIcon`, else the Lock Screen thumbnail |
| Buttons | `iosIcon` or `androidIcon`, `icon`; else none on iOS and the default on Android |

- **Default:** on Android, the drawable named by this meta-data in
  `AndroidManifest.xml` (inside `<application>`), else the app icon (also
  when the meta-data is not a drawable, with a warning). It also covers
  remote updates that name no icon. On iOS, a system symbol, which
  you can change in your layout file.

  ```xml
  <meta-data
      android:name="com.t_tech_app.live_updates.default_icon"
      android:resource="@drawable/ic_stat_parcel" />
  ```

  Versions before 0.6.0 named it `com.ttechapp.live_updates.default_icon`.
  That name is still read, and `LiveUpdates.diagnose()` asks you to rename it.

- **Not found:** an icon that cannot be shown (a missing resource or asset,
  a symbol as the Android small icon, or an asset a push names before the
  app stored it)
  is replaced by the default, not by the next icon of the list, and a
  warning is logged with the tag `live_updates` (Android) or by the widget
  (iOS). Debug builds also print obvious mistakes, such as `ic_stat.png`
  for a resource name.

### Android icons

- **Small icon:** Android draws it in one color: the shape is stenciled in
  white over the accent color, and it appears in monochrome in the status
  bar. From Android 12 the system derives its color from the accent color
  (`color`, see [Colors and the Dynamic Island](layouts.md#colors-and-the-dynamic-island);
  else the system theme). Use a single-color image with transparency; a
  full-color picture such as the app icon becomes a solid shape.
  ([source][android-notification-color], [source][android-notification-header],
  [source][android-icon-color])
- **Release builds:** R8 resource shrinking removes drawables that only Dart
  names. List them in a keep file with a unique name, such as
  `android/app/src/main/res/raw/keep_<your app>.xml`
  ([source][android-keep-resources]); drawables referenced from the manifest
  are kept anyway.

  ```xml
  <resources xmlns:tools="http://schemas.android.com/tools"
      tools:keep="@drawable/ic_stat_parcel,@drawable/ic_courier" />
  ```

- **Progress tracker:** an aspect ratio between 2:1 and 1:2; anything
  outside it is cropped. It is mirrored in right-to-left layouts.
  ([source][android-tracker-icon])
- **Buttons:** Android 7.0 and later show actions without icons, but the
  icon is still passed on, for example to watches.
  ([source][android-action-icons])
- **Image:** `image` becomes the large icon. Android recommends not using
  it for the app icon or branding. ([source][android-large-icon])

### iOS icons

- **Asset catalog:** `create ios` creates `Assets.xcassets` in the widget
  folder (`ios/LiveUpdatesWidget/`). Add `LiveUpdateIcon.native` images
  there: the widget extension is a separate target and loads images from
  its own bundle, not from the Runner asset catalog.
- **Size:** the widget template shows icons at up to 40 points. ActivityKit
  may fail to start an activity whose images are larger than its
  presentation, so asset icons are scaled to 120 pixels (40 points at 3x);
  size asset catalog images the same way. ([source][ios-activitykit-assets])
- **Dynamic Island:** Apple recommends compact and minimal content that
  fits a 28-point circle when the island is limited in width (for example
  in landscape), and a logo without a container rather than the whole app
  icon. `islandIcon` keeps a photo `image` on the Lock Screen
  while the island shows a simple shape. ([source][ios-hig-layouts],
  [source][ios-hig-best-practices])
- **Color:** symbols take the accent color (`color`, else the text
  color); images keep their colors, except asset catalog images set to
  render as template, which take the text color. Check the contrast as
  described in [Colors and the Dynamic Island](layouts.md#colors-and-the-dynamic-island).
  ([source][ios-hig-colors])
- **Remote updates:** a push updates the activity without running the app,
  so the widget only finds asset icons that the app stored before. `start`
  and `update` store their own; store the others at app start:

  ```dart
  await LiveUpdates.preloadIcons(['assets/icons/']); // or single assets
  ```


## Buttons

```dart
const LiveUpdateContent(
  title: 'Order #1234',
  actions: [
    LiveUpdateAction(
      id: 'cancel',
      title: 'Cancel',
      icon: LiveUpdateIcon.symbol('xmark'),
      requiresUnlock: true,
    ),
    LiveUpdateAction(id: 'track', title: 'Track', opensApp: true),
  ],
);

LiveUpdates.onAction.listen((event) {
  // event.actionId, event.updateId, event.key; event.id identifies the press
});
```

Where a press is delivered:

| Button | App in the foreground | App in the background or not running |
| --- | --- | --- |
| Without `opensApp` | `onAction`; the [background handler](#handling-presses-while-the-app-is-not-running) if no listener takes it | the background handler; without one, queued until the app listens in the foreground |
| `opensApp: true` | `onAction` | opens the app, then `onAction` once the app listens |

- Buttons without `opensApp` run without opening the app: on iOS through
  `LiveUpdatesActionIntent` (a `LiveActivityIntent` that `create ios`
  compiles into both the app and the widget), on Android through a broadcast
  receiver. Use `opensApp: true` when the press must open the app.
- Presses of `opensApp` buttons never go to the background handler: they
  wait until the app listens to `onAction` (or `LiveUpdate.actions`). Only
  the latest 5 presses of an update wait; they are dropped when the update
  is no longer shown and by `endAll`. In debug builds a warning is logged
  when one waits for 10 seconds, and `diagnose()` reports waiting presses.
- At most the latest 100 presses wait in all (for a listener or the
  background handler), none longer than a day: older ones are dropped.
- `LiveUpdate.actions` receives only that update's presses; presses of other
  updates go to `onAction` or the background handler.
- Give each button of a content its own `id`, which must not be empty:
  `check()` reports buttons with the same id. When one of them asks for the
  unlock or opens the app, the others ask for the unlock too.
- Presses reach the listeners of one Flutter engine. Inside the background
  handler, `onAction` and `LiveUpdate.actions` get no presses (debug builds
  say so), so code the handler shares with the app does not take the
  app's presses. In an app with more than one engine (Flutter added to an
  existing app), listen in one of them only: the last one that starts
  listening gets the presses.
- A press is delivered at least once: in rare cases the same press comes
  again. Use `event.id` to recognize it, for example as an idempotency key
  for your server.
  - The background handler gets presses one at a time. A press whose
    handler has not returned when the run stops (its time is up, or the app
    is stopped) comes again in a later run, at most three runs in all. That
    run starts when another press goes to the background handler, or when
    the app starts or stops listening to presses (a listener that takes the
    press gets it instead). Until then the press waits, possibly for hours,
    also after its update ended: check `event.pressedAt` before acting on a
    press that may be out of date. A handler that throws has handled its
    press.
  - A press handed to an `onAction` or `LiveUpdate.actions` listener is
    delivered: it normally does not come again, also when the app is stopped
    right after.
  - While the only listeners of a press are paused, such as an `await for`
    loop busy with the previous press, they do not take it: it waits until
    one of them resumes, and goes to the background handler once none of
    them listens any more. Presses made while the app is in the background
    go to the background handler; the run they start also takes the presses
    that were waiting.
- On Android, presses work on the lock screen without unlocking the device. A
  locked iPhone can ask for the unlock for every button, as it did in a test on
  iOS 27.3.1, but do not rely on it (see
  [iOS limits](platform-limits.md#ios-limits)). Set `requiresUnlock: true` on
  buttons with consequences, such as cancelling an order: Android then asks the
  user to unlock, and on iOS the button asks for Face ID or the passcode by
  itself. On Android 11 and earlier the notification shade closes when such a
  button is pressed (see
  [Android limits](platform-limits.md#android-limits)). In a push, send a JSON
  boolean: any other value except `null` asks for the unlock too. Set it from
  the start and in all content of that key (see [When a button starts to ask for
  the unlock](#when-a-button-starts-to-ask-for-the-unlock)).
  - On iOS, a press on another device on which the user is authenticated, such
    as an Apple Watch, counts too (see
    [iOS limits](platform-limits.md#ios-limits)).
  - On Android 12 and later the system asks when the user presses the button on
    the screen. An app that the user gave notification access can send the press
    without the unlock (see
    [Android limits](platform-limits.md#android-limits)).
- On iOS 16.2 to 16.x no buttons are shown: they use App Intents in Live
  Activities, which need iOS 17 ([source][ios-button-intent]). A tap on the
  activity still opens the app with its `route`.
- Android shows up to three actions. On iOS keep labels short: the whole
  content must stay under ActivityKit's 4 KB limit.

### When a button starts to ask for the unlock

**For a button with consequences, set `requiresUnlock: true` from the start and
in all content of that key:** what your app and your server send, what you
schedule, and what shows the update again after its `endedContent`. Then no
content of it has the button without the unlock, whichever is shown.

If you set it only in later content, this is what holds: the content applied
last to a live update decides whether its buttons ask for the unlock. The
screen can still show a button from before. When the new content asks for the
unlock for that button, opens the app with it, or has another button with the
same `id` that does, a press of the old one does nothing: it came without the
unlock. On iOS this goes by Live Activity, not by key (see [Two Live
Activities with one key](#two-live-activities-with-one-key)), and needs the
widget files of live_updates 0.8.2 or later (see
[Upgrading](upgrading.md#from-081-to-082)).

New content is applied:

- **By your app:** once `startOrUpdate`, `update` or `end` returned without an
  exception. Until then the old button may still work, also while the call
  prepares images, which takes up to about 8 seconds. On iOS it can take a moment
  longer, until the system took the content over, and the system drops content
  that is too large without telling (see [Older content that is applied
  last](#older-content-that-is-applied-last)). (On Android, a call that fails
  after the images are ready, for example because the notification channel is off,
  may have stopped the button already.)
- **By a message on Android:** once the plugin stored its
  `live_updates_timestamp`, just before it shows the content (without one:
  once `handleRemotePayload` returned). The old button stops even when the
  content cannot be shown.
- **By a push on iOS:** once the system shows its content.

New content can also no longer have the button at all. iOS ignores a press of
such a button (one with `opensApp` still opens the app). Android does not, on a
screen that still shows the button, also after the end of the live update. There
the press counts as the button was drawn:

- **drawn without the unlock:** it still works without the unlock. It does
  nothing once any content applied since asks for the unlock for that button,
  opens the app with it, or has another button with the same `id` that does.
- **drawn with `requiresUnlock` or `opensApp`:** it still asks for the unlock, or
  opens the app.

The change to `endedContent` at `endAt` stops no button, also on iOS.

On Android, a message that is dropped because a newer one or a later change was
applied (see [Remote updates](remote-updates.md#android)) stops no button. When
two `update` messages arrive before their `start`, only the newer one is
applied. The other one does not stop the button that the `start` shows.

The screen can show an earlier notification for longer than a moment: Android
limits how often a notification can be updated, and can drop updates that come
too fast, such as many in less than a second ([source][android-update-limit]).
The earlier notification then stays until a later update is shown or it is
removed. The plugin does not post the dropped one again. So for an action with
consequences:

- set `requiresUnlock: true` from the start and in all content of that key, and
- when a press arrives, check the current state in your app or on your server
  before you act on it, such as whether the order can still be cancelled. On
  Android, `event.key` can be `null` once the live update ended;
  `event.updateId` is that key, when the update had one.

#### Older content that is applied last

An older content brings its buttons with it, so they work as it says. That
happens, or the older content just stays, in these cases. On both platforms:

- `startOrUpdate` or `update` fails, for example because an image cannot be read
  or downloaded: the screen keeps what it showed. Call it again, without the
  image, or end the live update.
- `schedule` or `reschedule` fails: the earlier schedule stays, and shows its own
  content once its time comes. Cancel it.
- a live update scheduled before the change comes due: it shows the content that
  it was scheduled with.
- one call takes more than 10 seconds, for example because the storage is slow
  to read an icon: later calls no longer wait for it, so it can be applied after
  them (see [Calls in order](#calls-in-order)).
- your app and the background handler, or two processes of your app, change the
  update: the calls of one do not wait for those of the other, and a process does
  not see the times of the messages that another one applied.
- your app and your server both change it (see
  [Remote updates](remote-updates.md#when-the-app-and-your-server-change-the-same-update)).
- a message with newer content never arrives, or its content is not valid (such
  as no `title` for iOS, or more than ActivityKit's 4 KB).
- a server sends times (`live_updates_timestamp`, on iOS `timestamp`) that do not
  match the order of its messages, such as two servers whose clocks differ: the
  message with the latest time wins.

On iOS:

- the content of `update`, of `startOrUpdate` for a live update that is running,
  or of `end` (`finalContent`) is over ActivityKit's 4 KB limit: the system drops
  it, and the call returns without an exception (seen on iOS 27). The live update
  keeps its content and buttons, and still runs after such an `end`. So:
  - set `requiresUnlock: true` from the start and in all content of that key,
  - keep the content small, and let
    [`check()`](previews.md#check-content-in-tests) report content that is likely
    too large,
  - keep `finalContent` small, or call `end` without it when it can be large (see
    [iOS limits](platform-limits.md#ios-limits)), and
  - when a press arrives, check the current state in your app or on your server
    before you act on it.
- your server or the system ended the live update: it keeps its last content with
  the buttons, and `end` with `finalContent` does not change it any more. Remove it
  with `LiveUpdates.remove`.

On Android (see [Remote updates](remote-updates.md#android)):

- messages without `live_updates_timestamp`, or sent in the same second, apply in
  the order they arrive. After a change by the app or the user, one of the same
  second as the message before is dropped. (For iOS, Apple does not say what
  happens to pushes with the same `timestamp`.)
- an `update` that arrives before its `start` waits only with a timestamp later
  than that of the `start`, for 60 seconds, and among the latest 16. It is lost
  when the clock of the device changes meanwhile, or when the device cannot store
  it and the process ends. While it waits, a message sent before it can still be
  applied, and so can what the app shows by itself. When the `start` cannot be
  shown, or the process ends right after it, the update may not follow.
- an `update` arrives while the live update is not shown, for example because the
  user turned notifications off: it waits as one that comes before its `start`.
- the plugin no longer knows the time of the last message: it keeps those of 200
  ids, also of updates that are still shown, and drops one 30 days after the last
  message, or after the first change by the app or the user that followed it, once
  the update is no longer shown. When the device cannot store them, they are gone
  when the process ends. Clearing the data of the app removes them, and so can
  setting the clock forward by more than 30 days. Those of two ids that differ
  only in half of an emoji (a surrogate without its pair) can be mixed up.

#### Two Live Activities with one key

On iOS, each of the two goes by its own content. A button of the first works as
the first one says, also when the second one asks for the unlock. Two are shown
at the same time when:

- your server sends a push-to-start for a key that is running: iOS adds a second
  one. Update the running one with its own push token instead, and send a
  push-to-start only for a key that is not running.
- your server sends a push-to-start while the app itself starts the key: neither
  knows of the other. Let one of the two start a key.
- your server ended the first one, or the system did at its eight-hour limit, and
  it is still on the Lock Screen (for up to four hours) when the second one
  starts, by a push-to-start or, until the app runs, by a schedule. It keeps the
  buttons of the content that the `end` push brought, or the last ones when it
  brought none. Send the `end` before the eight hours are over, with a
  `content-state` without `actions` or with a `dismissal-date` in the past.
  (`LiveUpdate.end` leaves the buttons out by itself.) The first one also stays
  when `startOrUpdate` shows nothing, because the user dismissed the second one.
- a schedule comes due while an update with its key is running: the system shows
  both until the app runs, and the plugin then ends the older one. Schedule
  only a key that will not be running then: end the running one before that time,
  or change it with `update` instead of scheduling.

`LiveUpdates.remove` removes all live updates with a key.

#### What `requiresUnlock` cannot prevent

These stay, also when all content has it:

- On Android 12 and later, an app that the user gave notification access can send
  the press without the unlock (see
  [Android limits](platform-limits.md#android-limits)). For an action that must
  never run on a locked device, use `opensApp` and ask in your app.
- On iOS, the buttons of widget files made with live_updates 0.0.1 or 0.0.2
  never ask for the unlock by themselves. Run
  `dart run live_updates:create ios` again (see
  [Upgrading](upgrading.md#from-081-to-082)).
- On iOS, a press on another device on which the user is authenticated, such as
  an Apple Watch, runs also while the iPhone is locked (see
  [iOS limits](platform-limits.md#ios-limits)).

### Handling presses while the app is not running

Register a background handler to act on a press immediately, even when the
app is not running. The plugin starts a headless Flutter engine, runs the
handler and shuts the engine down:

```dart
import 'package:flutter/widgets.dart';
import 'package:live_updates/live_updates.dart';

@pragma('vm:entry-point')
Future<void> onBackgroundAction(LiveUpdateActionEvent event) async {
  if (event.actionId == 'cancel') {
    // The key of the update, such as your order id. On Android, event.key can
    // be null once the update ended, and event.updateId is the key then. The
    // server checks whether the order can still be cancelled.
    final orderId = event.key ?? event.updateId;
    await api.cancelOrder(orderId, idempotencyKey: event.id);
    final updates = await LiveUpdates.active();
    await updates
        .where((u) => u.id == event.updateId)
        .firstOrNull
        ?.end(dismissAfter: Duration.zero);
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LiveUpdates.setBackgroundActionHandler(onBackgroundAction);
  runApp(const App());
}
```

- It must be a top-level or static function with
  `@pragma('vm:entry-point')`, and it has limited time (about 9 seconds on
  Android, 25 seconds on iOS). Presses it did not finish in time come again
  in a later run (see [Buttons](#buttons)).
- It runs in its own isolate, where your `main` did not run: set up what it
  needs, such as the `api` above, in the handler.
- live_updates itself works in the handler. On iOS, other plugins that use
  platform channels need to be registered for the background engine:

  ```swift
  // AppDelegate.swift
  LiveUpdatesPlugin.setPluginRegistrantCallback { registry in
    GeneratedPluginRegistrant.register(with: registry)
  }
  ```

  On Android, plugins are registered automatically.

## Alerts

Set `alert` on content the user must notice, such as "Your order is here".
The device plays a sound and may light up the screen or show a banner:

```dart
await LiveUpdates.startOrUpdate(
  'order-1234',
  const LiveUpdateContent(
    title: 'Order #1234',
    body: 'At your door',
    alert: LiveUpdateAlert(), // or LiveUpdateAlert(title: ..., body: ...)
  ),
);
```

- **iOS:** an update (or a scheduled start) shows the alert, with the
  content's title and body unless the alert sets its own; the system shows
  them on devices without the Dynamic Island and on Apple Watch (with a
  `publicContent`, its title and body are the default). Starting
  a Live Activity from the app is always silent. `iosSound` plays a sound
  file of the app bundle instead of the default sound.
- **Android:** the post plays the sound and vibration of the notification
  channel. The first post of
  an update alerts anyway (see [Platform limits](platform-limits.md)), and Android allows
  one requested alert per update every 10 seconds.
- **Remote:** an `"alert": {"title": ..., "body": ...}` object in the
  Android content alerts too (`{}` is enough there), so one content works
  for both; on iOS the alert goes in `aps.alert`, next to
  `content-state`.
- `copyWith` does not carry `alert` over: it belongs to one post.
- `end` never alerts (iOS ends a Live Activity silently): to announce
  "Delivered", `update` with an alert first, then `end`.

## Hiding content on the Lock Screen

People can choose to hide sensitive content on a locked device. For those
moments, give the update a `publicContent` without personal details:

```dart
await LiveUpdates.start(
  const LiveUpdateContent(
    title: 'Order #1234',
    body: 'Courier at the door, gate code 4321',
    progress: 0.6,
    publicContent: LiveUpdatePublicContent(
      title: 'Delivery',
      body: 'On the way',
    ),
  ),
);
```

The library never hides content on its own; the person's settings decide:

- **Android:** when the person hides sensitive notification content on the
  lock screen, Android shows the public version of the notification
  ([`setPublicVersion`][android-public-version]) while the device is locked.
  By default, live_updates posts notifications as
  [`VISIBILITY_PRIVATE`][android-visibility] (Android's default). Without
  `publicContent`, a secure lock screen then shows only basic information
  without the content. People can also change lock screen visibility per
  notification channel ([lock screen visibility][android-lock-screen]).
- **iOS:** when the system hides private data, the widget sees the
  [`privacy`][ios-privacy] or [`placeholder`][ios-placeholder] redaction
  reason, and the generated widget shows `publicContent`. Without
  `publicContent`, the widget shows the full content, and the system may
  draw it as a placeholder.

  For widgets, Apple says people control this with Lock Screen widgets under
  Settings > Face ID & Passcode > Allow Access When Locked
  ([hide sensitive content][ios-hide-sensitive]). Apple does not document it
  for Live Activities. In tests on iOS 27, the Live Activity showed
  `publicContent` while the device was locked with Live Activities turned
  off under that setting, and the full content after unlocking.

The public version keeps the icon, the colors, the tap route and, unless you
pass `keepProgress: false` or `keepTimer: false`, the progress and the
timer. Images, buttons, metrics, steps, the journey, `extra` values and
Android's `shortCriticalText` are left out. An `endedContent` is hidden too:
from `endAt` on, iOS then shows the title of `publicContent` and no other text,
and Android shows only basic information. Icons are never hidden, also the one
of `endedContent`.

To always hide the whole notification on a secure Android lock screen,
whatever the person's setting, use
[`VISIBILITY_SECRET`][android-visibility-secret]. `publicContent` is then
not used on Android:

```dart
android: const AndroidLiveUpdateOptions(
  lockScreenVisibility: AndroidLockScreenVisibility.secret,
),
```

There is no option to always show the full content: it would override the
person's choice.

In remote payloads, put `publicContent` in the content (`content-state` on
iOS, `live_updates_content` on Android). It is an object with `title`,
optional `body`, and `keepProgress` / `keepTimer`, which default to `true`.
For Android, add `"androidLockScreenVisibility": "secret"` to the content.
A misspelled value hides the notification too (see
[Push payload format](push-format.md)).

## Scheduling

`schedule` shows a live update at a later time, even if the app is not
running then. At that time it behaves like `startOrUpdate`: a running update
with the key is updated, otherwise one starts.

```dart
if (await LiveUpdates.canSchedule()) {
  final scheduled = await LiveUpdates.schedule(
    'order-1234',
    content,
    at: DateTime.now().add(const Duration(hours: 1)),
  );
  // Later: move it, change it or cancel it.
  await scheduled.reschedule(at: DateTime.now().add(const Duration(hours: 2)));
  await scheduled.cancel();
}
final pending = await LiveUpdates.scheduled();
```

- Scheduling again with the same key replaces the schedule. A time that is
  not in the future shows the update now.
- Each key has its own schedule, so give each update its own key to
  schedule several (for example `order-1234-pickup` and
  `order-1234-delivery`). `scheduled()` lists them in the order they are
  due.
- A scheduled update is not part of `active()` or `find` until it is shown;
  then it appears on `onStarted` while the app runs. `startOrUpdate` does
  not cancel a schedule; use `cancelScheduled`, `ScheduledLiveUpdate.cancel`
  or `cancelAllScheduled`. `endAll()` ends running updates and cancels
  schedules too; `endAll(includeScheduled: false)` leaves schedules alone.
  When the user logs out or switches accounts, call
  `endAll(forgetDismissed: true)`, which also forgets the keys the user
  dismissed.
- Schedules live on the device, and only the app can cancel them. If the
  user is logged out on the server or does not open the app, a schedule
  still shows its update at its time; on iOS a push cannot cancel it either,
  because a scheduled activity gets its push token only once it starts. Call
  `endAll(forgetDismissed: true)` at logout, and at app start when the
  session is no longer valid, and keep sensitive details out of scheduled
  content (or give it a
  `publicContent`, see [Hiding content on the Lock Screen](#hiding-content-on-the-lock-screen)).
- **iOS 26 and later:** the system starts the Live Activity at that time
  ([source][ios-request-start]) and presents an alert:
  `LiveUpdateContent.alert`, else the public text (`publicContent`) or the
  title and body. Call `schedule`
  and `reschedule` while the app is in the foreground; they throw a
  `LiveUpdateException` in the background and before iOS 26 (check
  `canSchedule`). ActivityKit drops content updates made before the start,
  so `reschedule` replaces the scheduled activity. A scheduled activity
  counts toward the limit on Live Activities until it starts, so
  `schedule` can also throw with `limitReached` (see
  [Platform limits](platform-limits.md)). If the limit is reached when a new
  time in the future replaces a pending schedule with the same key, the
  plugin cancels the old schedule and retries; if the retry fails, it throws
  and restores the old schedule if the limit allows (check with
  `findScheduled`). `push` works as for `start`, except that a schedule
  cannot join a broadcast channel: `LiveUpdatePush.channel` throws a
  `LiveUpdateException` (`unsupported`), as Apple documents only token
  pushes for scheduled activities ([source][ios-request-start]). With
  `LiveUpdatePush.token` the activity's push token is issued only once it
  starts. If an update with the key is running at that time, the system
  shows both until the app runs; the plugin then ends the older one. If
  none is running and the user dismissed one with the key, the plugin ends
  the new one instead once the app runs, as `startOrUpdate` shows nothing
  then. In tests the activity started 3 to 4 seconds after the requested
  time. Turning off Live Activities for the app in Settings blocks new
  requests but does not cancel a schedule made before: in tests (iOS 27.2)
  it still started at its time, with its alert and sound. Call
  `cancelAllScheduled()` when the user opts out in your app.
- **Android:** an alarm posts the notification. It is on time only with
  exact alarms: add `SCHEDULE_EXACT_ALARM` to your app's manifest (this
  package does not declare it), ask the user with
  `LiveUpdates.openExactAlarmSettings()` (Android 14 and later deny it by
  default for most new installs, see [Platform limits](platform-limits.md)) and
  check `LiveUpdates.canScheduleExactly()`. Without it the update appears
  within `AndroidScheduleOptions.window` (10 minutes by
  default, which is also the shortest window Android allows from Android 12;
  [source][android-alarms]). While the device is in Doze, such an alarm
  waits until the device wakes or its next maintenance window
  ([source][android-doze]).
  Schedules survive reboots (through `RECEIVE_BOOT_COMPLETED`, see
  [Android](android-setup.md)), app updates and clock changes. Without that
  permission, an update scheduled before a reboot does not appear until the
  app (or a background handler of the plugin) runs again or the app is
  updated; it then appears at once if its time has passed. A force-stopped
  app gets no alarms; the plugin sets them again the next time the app
  starts and then shows overdue updates.

```xml
<!-- android/app/src/main/AndroidManifest.xml, for exact timing -->
<uses-permission android:name="android.permission.SCHEDULE_EXACT_ALARM" />
```

## Ending at a time

`endAt` says when the activity is over, such as the delivery time.
`endedContent` is what the update shows from then on, even if the app is not
running:

```dart
await LiveUpdates.startOrUpdate(
  'order-1234',
  LiveUpdateContent(
    title: 'Order #1234',
    body: 'On the way',
    timer: LiveUpdateTimer.countdown(eta),
    endAt: eta,
    endedContent: const LiveUpdateEndedContent(
      title: 'Order #1234',
      body: 'Delivered',
    ),
  ),
);
```

- At `endAt` the update reports `LiveUpdateState.stale` on both platforms
  and keeps running: it stays in `active()` and `find`, until the app ends
  it or it reaches its time limit. Updating it with new content makes it
  active again.
- Without `endedContent`, nothing visible changes at `endAt`.
- `LiveUpdateEndedContent` can also set an `icon` (used instead of the
  content's icon; platform icon options still win) and an `image` (without
  one, the ended display shows no image). Its image (and on iOS its icon)
  uses the content's `imageShape`.
- **iOS:** `endAt` becomes the activity's stale date (an explicit
  `IosLiveUpdateOptions.staleDate` wins), and the generated widget shows
  `endedContent` once the activity is stale ([source][ios-stale-date]). In
  tests the system marked the activity stale about a minute after the stale
  date. The activity keeps running until the app ends it or the system
  removes it after at most 8 hours (see [Platform limits](platform-limits.md)). The
  switch lives in your layout file; if yours lacks it, see
  [Upgrading](ios-setup.md#upgrading).
- **Android:** an alarm replaces the notification with `endedContent` as a
  regular notification (title, body, icon, image, color and tap route; no
  progress, timer or buttons) that is no longer ongoing or promoted, so the
  user can swipe it away (reported as `dismissed`; as with any dismissal,
  `startOrUpdate` then does not show the key again until the app calls
  `end` on that update or `endAll(forgetDismissed: true)`, or a remote
  `start` for it comes). As with scheduling, the switch
  is on time only with exact alarms (see [Platform limits](platform-limits.md)),
  otherwise within 10 minutes, or later while the device is in Doze.
  `AndroidLiveUpdateOptions(removeAtEnd: true)` removes the notification at
  `endAt` instead, exactly ([source][android-timeout-after]). With a
  countdown that ends by `endAt` (as in the example), the notification is
  removed at the countdown's end instead when the app may not set exact
  alarms, so it never counts below zero (see [Timers](#timers)).

[ios-will-terminate]: https://developer.apple.com/documentation/uikit/uiapplicationdelegate/applicationwillterminate(_:)
[android-task-removed]: https://developer.android.com/reference/android/app/Service#onTaskRemoved(android.content.Intent)
[android-background-limits]: https://developer.android.com/about/versions/oreo/background
[android-notification-color]: https://developer.android.com/reference/android/app/Notification#color
[android-notification-header]: https://developer.android.com/design/ui/mobile/guides/home-screen/notifications#notification-header
[android-icon-color]: https://developer.android.com/design/ui/mobile/guides/home-screen/notifications#apply-icon-color
[android-keep-resources]: https://developer.android.com/topic/performance/app-optimization/customize-which-resources-to-keep
[android-tracker-icon]: https://developer.android.com/reference/android/app/Notification.ProgressStyle#setProgressTrackerIcon(android.graphics.drawable.Icon)
[android-action-icons]: https://developer.android.com/design/ui/mobile/guides/home-screen/notifications#notification-actions
[android-large-icon]: https://developer.android.com/design/ui/mobile/guides/home-screen/notifications#large-icon
[ios-activitykit-assets]: https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities#Plan-for-Live-Activity-duration-and-asset-constraints
[ios-hig-layouts]: https://developer.apple.com/design/human-interface-guidelines/live-activities#Creating-Live-Activity-layouts
[ios-hig-best-practices]: https://developer.apple.com/design/human-interface-guidelines/live-activities#Best-practices
[ios-hig-colors]: https://developer.apple.com/design/human-interface-guidelines/live-activities#Choosing-colors
[android-public-version]: https://developer.android.com/reference/android/app/Notification.Builder#setPublicVersion(android.app.Notification)
[android-visibility]: https://developer.android.com/reference/android/app/Notification#visibility
[android-visibility-secret]: https://developer.android.com/reference/android/app/Notification#VISIBILITY_SECRET
[android-lock-screen]: https://developer.android.com/develop/ui/compose/notifications/create-notification#lockscreenNotification
[ios-privacy]: https://developer.apple.com/documentation/swiftui/redactionreasons/privacy
[ios-placeholder]: https://developer.apple.com/documentation/swiftui/redactionreasons/placeholder
[ios-hide-sensitive]: https://developer.apple.com/documentation/widgetkit/creating-a-widget-extension#Hide-sensitive-content
[ios-activitykit]: https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities
[ios-open-settings]: https://developer.apple.com/documentation/uikit/uiapplication/opensettingsurlstring
[android-app-notification-settings]: https://developer.android.com/reference/android/provider/Settings#ACTION_APP_NOTIFICATION_SETTINGS
[ios-button-intent]: https://developer.apple.com/documentation/swiftui/button/init(intent:label:)
[ios-request-start]: https://developer.apple.com/documentation/activitykit/activity/request(attributes:content:pushtype:style:alertconfiguration:start:)
[ios-stale-date]: https://developer.apple.com/documentation/activitykit/activitycontent/staledate
[android-alarms]: https://developer.android.com/develop/background-work/services/alarms
[android-channels]: https://developer.android.com/develop/ui/compose/notifications/channels
[android-update-limit]: https://developer.android.com/develop/ui/compose/notifications/create-notification#Updating
[android-timeout-after]: https://developer.android.com/reference/android/app/Notification.Builder#setTimeoutAfter(long)
[android-chronometer]: https://developer.android.com/reference/android/app/Notification.Builder#setUsesChronometer(boolean)
[ios-progress-timer]: https://developer.apple.com/documentation/swiftui/progressview/init(timerinterval:countsdown:label:currentvaluelabel:)
[ios-push]: https://developer.apple.com/documentation/activitykit/starting-and-updating-live-activities-with-activitykit-push-notifications
[android-live-update]: https://developer.android.com/develop/ui/views/notifications/live-update
[android-permission]: https://developer.android.com/develop/ui/compose/notifications/notification-permission
[android-permission-denial]: https://developer.android.com/training/permissions/requesting#handle-denial
[android-doze]: https://developer.android.com/training/monitoring-device-state/doze-standby
