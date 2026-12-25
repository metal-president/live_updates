# live_updates

iOS **Live Activities** and Android **Live Update** notifications with one Dart API.
In these docs, a *live update* is either of them.

| iOS Lock Screen | iOS Dynamic Island |
| --- | --- |
| <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/packages/live_updates/doc/screenshots/ios_lock_screen.png" alt="Live Activity on the iOS Lock Screen" width="360"> | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/packages/live_updates/doc/screenshots/ios_dynamic_island.png" alt="Live Activity in the Dynamic Island" width="240"> |
| **Android 16** | **Android 17** |
| <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/packages/live_updates/doc/screenshots/android_16.png" alt="Android 16 Live Update with progress stages" width="360"> | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/packages/live_updates/doc/screenshots/android_17.png" alt="Android 17 Live Update with metrics" width="360"> |

Screenshots of the example app in this repository. See also the
[built-in layouts](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/layouts.md#layouts) and a [custom layout](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/custom-layouts.md).

- **One API for both platforms:** start, update and end with a title, body,
  progress, a system-counted timer, an image, buttons and a tap route.
- **Scheduling and ending at a time:** show a live update later, even if
  the app is not running then (iOS 26+ and Android), and switch it to ended
  content such as "Delivered" at a set time ([Scheduling](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/usage.md#scheduling),
  [Ending at a time](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/usage.md#ending-at-a-time)).
- **iOS 16.2+:** Lock Screen and Dynamic Island, with five built-in
  [layouts](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/layouts.md#layouts) (standard, timer, metrics, stepper, journey) and a
  SwiftUI widget you generate with one command and can customize.
- **Android:** `ProgressStyle` notifications on Android 16+, promoted to a
  Live Update with a status bar chip when the system allows it (Android 16
  QPR1 and later), and an ongoing notification with a progress bar on older
  versions.
- **[Custom layouts](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/custom-layouts.md):** draw the iOS widget in SwiftUI and
  the Android notification with XML layouts of your own (Android shows them
  as an ongoing notification), both filled from the same content.
- **[Previews and tests](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/previews.md):** approximate
  previews drawn in Flutter (`package:live_updates/preview.dart`), a fake
  backend for unit and widget tests (`package:live_updates/testing.dart`),
  content checks (`check()`) and a setup report (`diagnose()`).
- **[Remote updates](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/remote-updates.md):** start, update and end from your
  server (APNs on iOS, a data message on Android; optional FCM helper:
  [`live_updates_fcm`](https://pub.dev/packages/live_updates_fcm)).
- **Lightweight:** no platform channels (native code is called through
  [FFIgen](https://pub.dev/packages/ffigen) and
  [JNIgen](https://pub.dev/packages/jnigen)), and runtime dependencies are only
  Dart and Flutter team packages (`ffi`, `objective_c`, `jni`, `crypto`,
  `meta`). Other platforms are a safe no-op.

## Contents

- [Requirements](#requirements)
- [Getting started](#getting-started)
- [Quick start](#quick-start)
- [When nothing appears](#when-nothing-appears)
- [Guides](#guides)
- [Stability](#stability)
- [Upgrading](#upgrading)
- [How it works](#how-it-works)

## Requirements

Flutter 3.50+ (the plugin's Android and iOS build settings follow the
defaults of that release), iOS 15.0+, Android 7.0 (API 24)+, and
Xcode 26+ to build (the plugin builds against iOS 26 APIs). Live Activities
need iOS 16.2: on iOS 15.0 to 16.1 `start` and `startOrUpdate` return a
`LiveUpdate` but show nothing, `schedule` throws as on every iOS before 26,
and `isSupported()` returns `false`, as it does on iOS 16 when the app's widget
extension targets a newer iOS. Some features need a newer iOS: buttons need
iOS 17.0 (before that none are shown; a tap on the activity still opens the
app with its route), and push-to-start needs iOS 17.2.

| | iOS 16.2+ | Android 16+ | Android 7–15 | iOS 15.0–16.1, other |
| --- | --- | --- | --- | --- |
| Start / update / end | Live Activity | Live Update (when promoted) | Ongoing notification | no-op |
| Progress, timer, image | ✓ | ✓ (`ProgressStyle`) | ✓ | |
| [Layouts](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/layouts.md#layouts) (metrics, steps, journey) | five layouts | Android 16 progress segments and points, Android 17 `MetricStyle`, else text | progress bar, text | |
| Buttons (`actions`) | iOS 17+ | ✓ | ✓ | |
| [Custom layout](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/custom-layouts.md) | SwiftUI | XML layout (not promoted) | XML layout | |
| Scheduled start (`schedule`) | iOS 26+ | ✓ (alarm) | ✓ (alarm) | |
| Ended content at a time (`endAt`) | ✓ (stale date) | ✓ (alarm) | ✓ (alarm) | |
| [Remote updates](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/remote-updates.md) | APNs or FCM (push-to-start iOS 17.2+), no app code | data message → `handleRemotePayload` (FCM: `live_updates_fcm`) | data message → `handleRemotePayload` (FCM: `live_updates_fcm`) | |
| One push to many devices | broadcast channels (iOS 18+) | FCM topics | FCM topics | |

Taps (`onTap`, `launchTap`) and lifecycle events (`states`, `onStarted`,
`watchActive`) work wherever live updates do.

## Getting started

```bash
flutter pub add live_updates
```

### iOS

1. From your app's root directory, generate the widget extension:

   ```bash
   dart run live_updates:create ios
   ```

   This writes `ios/LiveUpdatesWidget/` and adds a *LiveUpdatesWidget*
   extension target (iOS 16.2; the app can target iOS 15.0) with the
   `Info.plist` keys, URL scheme and App Group the plugin needs. It needs
   Ruby with the `xcodeproj` gem (included with CocoaPods). For flavors and
   setup without changing the Xcode project, see
   [iOS setup](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/ios-setup.md).

2. Open the project in Xcode once and select a signing team for the new target.

3. For push updates, add the **Push Notifications** capability to the Runner
   target.

### Android

No native setup is required. Add a single-color status bar icon and make
it the default icon (see [Icons](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/usage.md#android-icons)); without one,
Android shows the app icon as a solid shape. The permissions the plugin
declares, and which of them you can remove, are listed in
[Android setup](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/android-setup.md).

## Quick start

### Start, update and end

```dart
import 'package:flutter/foundation.dart';
import 'package:live_updates/live_updates.dart';

Future<void> trackOrder() async {
  if (!await LiveUpdates.requestPermission()) return;

  // One live update per key: after an app restart or a second tap, the
  // same order updates the one shown instead of showing another.
  final update = await LiveUpdates.startOrUpdate(
    'order-1234',
    const LiveUpdateContent(
      title: 'Order #1234',
      body: 'Preparing',
      progress: 0.1,
      route: '/orders/1234',
      android: AndroidLiveUpdateOptions(shortCriticalText: '10 min'),
    ),
  );
  if (update == null) return; // the user dismissed this key: nothing shows

  await update.update(
    const LiveUpdateContent(title: 'Order #1234', body: 'On the way', progress: 0.6),
  );

  // Lifecycle: stale (at endAt), ended, dismissed (e.g. swiped away).
  update.states.listen((state) => debugPrint('$state'));

  // The last content stays for 5 minutes: on the iOS Lock Screen, and on
  // Android as a regular notification the user can swipe away. Without
  // dismissAfter it stays up to 4 hours; Duration.zero removes it now.
  await update.end(dismissAfter: const Duration(minutes: 5));
}
```

`LiveUpdates.start` shows a live update without a key, for one that the app
shows once and never needs to find again.

`LiveUpdates.start`, `startOrUpdate` and `schedule`, `LiveUpdate.update` and
`ScheduledLiveUpdate.reschedule` throw a `LiveUpdateException` when the
system refuses. Its `reason` (a `LiveUpdateFailure`) says why:

- `disabled`: the user turned live updates off (see
  [Permissions and settings](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/usage.md#permissions-and-settings)). Offer
  `LiveUpdates.openSettings()`.
- `limitReached`, `notInForeground`, `unsupported` (iOS only): too many
  activities, the app is in the background, or the device or iOS version
  does not support the call ([source][ios-authorization-error]).
- `ended`: `LiveUpdate.update` of an update that ended, that the user
  dismissed or that the system no longer lists. Start a new one if it is
  still needed.
- `other`: anything else; see `message`.

New reasons may be added in minor releases, so give a `switch` on the
reason a default branch.

```dart
try {
  await LiveUpdates.startOrUpdate(
    'order-1234',
    const LiveUpdateContent(title: 'Order #1234'),
  );
} on LiveUpdateException catch (e) {
  if (e.reason != LiveUpdateFailure.disabled) rethrow;
  await LiveUpdates.openSettings(); // check again when the app resumes
}
```

### Taps and running updates

```dart
// The tap that launched the app, if any (the same tap on every call).
final launch = await LiveUpdates.launchTap();
if (launch?.route case final route?) router.go(route);

// Taps while the app runs. A tap carries the update's id and key, and the
// route of the content it showed. Only taps on the app's own live updates
// are delivered, but treat routes like any deep link: validate before
// acting on them.
LiveUpdates.onTap.listen((tap) {
  if (tap.route case final route?) router.go(route);
});

// Live updates still running, e.g. after an app restart. With
// includeEnded: true, also ended ones that are still shown.
final running = await LiveUpdates.active();

// The current state, to set up your UI after a restart (null when gone):
// active, stale (past endAt), ended (still shown after end) or dismissed.
final state = await LiveUpdates.stateOf('order-1234'); // or update.state()
// update.states gives the current state first, then each change.

// Live updates that appear while the app runs, including remote and
// scheduled starts. Starts made before anything listens reach the first
// listener.
LiveUpdates.onStarted.listen((update) => track(update));

// Or the running live updates, now and whenever one starts or ends, for a
// screen that lists them.
LiveUpdates.watchActive().listen(
  (updates) => debugPrint('${updates.length} running'),
);

await LiveUpdates.endAll();
```

Taps and starts that came before anything listened go to the first
listener of `onTap` or `onStarted` only. Listen to each in one place and
pass the events on in your app if several parts need them (a router and
analytics, for example). `launchTap()`, `active()` and `watchActive()` give
the same answer wherever they are called.

On iOS, in an app with more than one Flutter engine (Flutter added to an
existing app), taps and presses of `opensApp` buttons reach the plugin
through the first engine that registers it: keep that engine while the app
runs. An engine created after it was destroyed does not bring them back.

## When nothing appears

When a live update does not appear, `LiveUpdates.diagnose()` checks the
setup in one call and returns one item per check, each with a status (`ok`,
`warning`, `problem` or `notApplicable`) and, where it helps, a hint:

```dart
final diagnostics = await LiveUpdates.diagnose();
debugPrint('$diagnostics'); // a summary line, then one line per check
for (final problem in diagnostics.problems) {
  // Show problem.hint; for a settings problem offer
  // LiveUpdates.openSettings().
}
```

- **iOS:** the iOS version (Live Activities need 16.2; buttons 17.0,
  push-to-start 17.2, scheduling 26; see
  [Requirements](#requirements)), the widget extension made by
  `create ios`, whether it supports the running iOS and whether its files
  are as new as the plugin (else run `create ios` again),
  `NSSupportsLiveActivities`, whether the user allows Live Activities for
  the app, the App Group and the tap URL scheme.
- **Android:** whether the plugin is attached to a Flutter engine (if it is
  not, for example in an engine created without plugin registration, it
  reports only that), the Android version (`ProgressStyle` from Android 16,
  promotion to a Live Update from Android 16 QPR1, an ongoing notification
  before; see [Requirements](#requirements)), whether notifications are enabled, the
  notification channel (pass `androidChannelId` if you use your own),
  `POST_PROMOTED_NOTIFICATIONS` and whether the app may post promoted
  notifications, exact alarms and the default icon meta-data.
- **Other platforms:** a single item saying that live updates do nothing
  there.

Settings change at any time, so diagnose again when something changes. A
passing check does not promise that the system shows every update (the
[platform limits](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/platform-limits.md) still apply).

## Guides

| Guide | What it covers |
| --- | --- |
| [iOS setup](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/ios-setup.md) | `create ios` options, manual setup in Xcode, upgrading the widget files |
| [Android setup](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/android-setup.md) | permissions the plugin declares and which you can remove |
| [Using live updates](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/usage.md) | permissions and settings, the app closed, keys, call order, timers, images, icons, buttons, alerts, hiding content, scheduling, ending at a time |
| [Layouts and platform options](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/layouts.md) | the five built-in layouts, adjusting them, colors, the Dynamic Island, Android modes, stages and metrics |
| [Custom layouts](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/custom-layouts.md) | your own SwiftUI widget and Android XML layouts |
| [Recipes](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/recipes.md) | delivery, ride, timers, a sports score and a trip, built from the layouts |
| [Previewing, checking and testing](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/previews.md) | simulators, Xcode and Android Studio previews, previews in Flutter, `check()` |
| [Testing with a fake](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/testing.md) | `FakeLiveUpdates` for unit and widget tests |
| [Remote updates](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/remote-updates.md) | start, update and end from your server (APNs, data messages) |
| [Push payload format](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/push-format.md) | every key and value a push can carry |
| [Platform guidelines and limits](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/platform-limits.md) | what the platforms allow and the limits they set |
| [Migrating](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/migrating.md) | moving from your own Live Activity and `RemoteViews` code |
| [Stability](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/stability.md) | what stays stable, what is experimental |
| [Upgrading](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/upgrading.md) | what to change for each version |

## Stability

From 1.0.0 the package follows [semantic versioning](https://semver.org):
breaking changes come only in a major version, and deprecated APIs stay
until at least the next major version. APIs marked `@experimental` (Android
custom layouts, how Android 17 shows metrics, and semantic colors) may change
in a minor version. Raising the lowest Flutter, Dart, iOS or Android version
is done in a minor version and noted in the CHANGELOG. Before 1.0.0, breaking
changes come with a new minor version, never in a patch release, and a
deprecated API may be removed in the next minor version. The
details, including the push payload format and the generated widget files,
are in [Stability](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/stability.md).

## Upgrading

[Upgrading](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/upgrading.md) lists what to change in your app for each
version. If your app supports iOS, also generate the widget again after
every update (see [Upgrading the widget](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/ios-setup.md#upgrading)):

```bash
dart run live_updates:create ios
```

## How it works

- **iOS:** a small `@objc` Swift class (`LiveUpdatesBridge`) wraps ActivityKit
  for one fixed `ActivityAttributes` type, `LiveUpdatesAttributes`. Dart calls
  it through FFIgen-generated Objective-C bindings.
- **Android:** a Java class (`LiveUpdatesBridge`) builds the notifications.
  Dart calls it through JNIgen-generated bindings.

## License

MIT

[ios-authorization-error]: https://developer.apple.com/documentation/activitykit/activityauthorizationerror
