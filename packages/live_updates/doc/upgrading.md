# Upgrading live_updates

What to change when you move to a new version. Breaking changes come with a
new minor version. If your app supports iOS, also run
`dart run live_updates:create ios` again after every update (see
[Upgrading](ios-setup.md#upgrading) in the iOS setup): it keeps your layout
file and replaces the plugin's own widget files with those of the new
version. If you skip versions, apply each section from your current version
upward, oldest first.

## From 0.8.1 to 0.8.2

- **iOS: run `create ios` again.** Run `dart run live_updates:create ios`, with
  the options you used the first time (see
  [Upgrading](ios-setup.md#upgrading) in the iOS setup), and release the app
  with the new widget files, also if you made no other change. The widget
  itself reads the content of a push and draws the Lock Screen, so without its
  new files the problems that this version fixes are not fixed on iOS:
  - Buttons whose `requiresUnlock` or `opensApp` is not a boolean, and buttons
    with the same `id` as one that asks for the unlock or opens the app, ask
    for the unlock. Until then the app ignores their presses and logs why,
    also with the text `"true"` for `requiresUnlock`. Widget files made with
    live_updates 0.0.1 or 0.0.2 never ask for the unlock, not even for `true`,
    and the app cannot tell: only the new files help. (On a locked iPhone, the
    system can ask for every button by itself: see
    [iOS limits](platform-limits.md#ios-limits).)
  - A button from before the content changed does nothing once the button asks
    for the unlock. Until then the app cannot tell a press of the old one when
    the new one has `requiresUnlock: true` and an `id` of its own, so the press
    runs.
  - A locked device that hides private content shows the title of
    `publicContent`, and no other text, once the update shows its
    `endedContent`. Until then the app sends that title in place of its own
    `endedContent`, also for an unlocked device. A server's push can still show
    its `endedContent` on a locked device, until the app ends the live update:
    if it is private, leave it out until your users have the new widget files.
    So can what your app sent or scheduled before it was updated: with the
    earlier widget files, update the live updates that are shown and schedule
    the planned ones again at the first start.

  Until then `LiveUpdates.diagnose()` warns that the widget files are older
  than the plugin. If you set up the widget in Xcode by hand, also set
  `LiveUpdatesTemplateVersion` in its `Info.plist` to 10. Your layout file
  needs no change. If it has Lock Screen views of your own, check that they
  show `LiveUpdatesPublicLockScreen` while
  `state.liveUpdatesShowsPublic(redactionReasons)` is true (see [iOS
  notes](custom-layouts.md#ios-notes)): that now covers `endedContent` too.
- **Servers that send `requiresUnlock` or `opensApp`:** send a JSON boolean,
  or leave the key out. `0`, `""`, `"no"` and `"false"` turned these flags off
  before and ask for the unlock now, and an `opensApp` such as `1` or `"yes"`
  does not open the app. `"true"` as text still counts as `true`, and `null` as
  an absent key.
- **Servers that send `androidLockScreenVisibility`:** send `"private"` or
  `"secret"`, or leave the key out. `"public"` still counts as `"private"`.
  Any other value now hides the notification on a secure lock screen.
- **Buttons with the same `id`:** give each button of a content its own.
  When one of them asks for the unlock or opens the app, the others ask for the
  unlock now. On Android, a button whose `id` (or whose `live_updates_id`) has
  half of a surrogate pair alone, such as an emoji cut in two, is left out.
- **Buttons that start to ask for the unlock:** the screen can still show a
  button from before the content changed. Its press does nothing now once new
  content is applied in which the button asks for the unlock or opens the app,
  also when the call that brought it fails because the notification channel is
  off. The content applied last decides, and that can be an older one: best set
  `requiresUnlock` from the start and in all content of that key. When content
  is applied, and what can still go wrong, is in [When a button starts to ask
  for the unlock](usage.md#when-a-button-starts-to-ask-for-the-unlock).
- **Android remote messages:** the time of a message
  (`live_updates_timestamp`) now counts even when its content cannot be shown:
  an older message that arrives later is dropped, and the same message is
  applied when it is delivered again (see
  [Remote updates](remote-updates.md#android)).
- **Android: buttons on a locked device.** A notification that the app posted
  before the update keeps its old buttons, which may not ask for the unlock
  although they should. While the device is locked, the app ignores them and
  logs that. They work again once the live update changes, or once the device
  is unlocked; a press right after the unlock can still be ignored. A
  misspelled `androidLockScreenVisibility` hides such a notification only once
  the live update gets new content.

## From 0.8.0 to 0.8.1

- **iOS: buttons in the expanded Dynamic Island with a large text size.**
  Run `dart run live_updates:create ios` (as after every update), so that
  the island limits its text size, keeps a long body to one line above a
  caption or a progress bar, and no longer cuts off the buttons.
  Until then the widget works as before and `LiveUpdates.diagnose()` warns
  that the widget files are older than the plugin. Your layout file needs
  no change; if you show views of your own in the expanded regions, see
  [Dynamic Island](ios-building-blocks.md#dynamic-island) for the same
  limit.
- **iOS: taps with only a route.** The same command also makes the app
  ignore tap URLs that have only a route, which another app or a web page
  could open, if your layout file has layout version 3 and every tap URL of
  your widget sends the activity id. When a Swift file in the widget's folder
  still uses `state.liveUpdatesTapURL`, it records layout version 2 and taps
  work as before; replace it with
  `state.liveUpdatesTapURL(activityID: context.activityID)` and run the
  command again. It does not see code outside that folder: replace it there
  first, since taps with the older URL are not reported then, only logged in
  a debug build (see
  [Upgrading the layout file](ios-setup.md#upgrading-the-layout-file)).
- **Reads wait for earlier calls.** `LiveUpdates.find`, `stateOf`,
  `findScheduled`, `LiveUpdate.state` and `isPromoted` return after the calls
  made before them to the same live update are done, `LiveUpdates.active` and
  `scheduled` after all calls made before them, at most 10 seconds for each
  call (see [Calls in order](usage.md#calls-in-order)).
  - A `find` after a `startOrUpdate` that is not awaited returned `null`; now
    it returns the update.
  - A screen that awaits `active` while a `startOrUpdate` prepares an image
    shows later than before. If it should not wait, listen to
    `LiveUpdates.watchActive` or `LiveUpdate.states`.
  - A test with a platform of its own that holds a call back: awaiting a read
    of that live update, or a list, before the call is released waits for it.
    Release the call first, or await the read after that.
- **Large images:** an image with more than 52 million pixels is refused.
  If your app shows photos as the user took them, scale down those of 108 or
  200 megapixels first; 48 and 50 megapixels still work.
- **`create ios` and `create android` in a script:** they stop with exit
  code 73 and write nothing when a file or folder they would write is a
  symbolic link. Replace the link with a real file or folder.
- **Android: going back to 0.8.0 or earlier.** If you release an app with an
  earlier version of the plugin again, the schedules that exist then are not
  shown, also those made with 0.8.0. Schedules made after going back are
  shown as usual, so set the ones you need again.

## From 0.7.x to 0.8.0

- **Taps:** `LiveUpdates.onTap` gives a `LiveUpdateTap` instead of the
  route. Read `tap.route` (now nullable: taps on updates without a route
  are reported too); `tap.key` and `tap.updateId` tell which update was
  tapped. To keep the old stream:

  ```dart
  LiveUpdates.onTap
      .where((t) => t.route != null)
      .map((t) => t.route!)
      .listen(router.go);
  ```

- **The tap that launched the app** no longer comes from `onTap`. Read it
  once the app is ready to navigate, for example after your router is set
  up:

  ```dart
  final launch = await LiveUpdates.launchTap();
  if (launch?.route case final route?) router.go(route);
  ```

  It returns the same tap on every call, so several parts of the app can
  read it.
- **Button presses:** `LiveUpdate.actions` gives `LiveUpdateActionEvent`s
  instead of action ids (`event.actionId`). Tests that build a
  `LiveUpdateActionEvent` pass `id` and `pressedAt` as well.
- **Buttons that open the app:** apps that handled `opensApp` presses only
  in the background action handler must now listen to
  `LiveUpdates.onAction` (or `LiveUpdate.actions`): these presses wait for
  the app and never reach the handler. `diagnose()` reports presses that
  are waiting.
- **`LiveUpdate.states`** first gives the current state. If your listener
  treats every event as a change (for example, ending something on
  `LiveUpdateState.ended`), it also runs for the state the update already
  has when you listen.
- **`LiveUpdates.onStarted`** also reports updates that started before you
  listened (since the app started). If you call `LiveUpdates.active()` and
  then listen to `onStarted`, an update can come from both: skip ids you
  already have, or use `LiveUpdates.watchActive()`, which gives the whole
  list each time.
- **Push settings:** `start`, `startOrUpdate` and `schedule` take `push`
  instead of `pushUpdates` and `iosChannelId`: replace
  `pushUpdates: true` with `push: LiveUpdatePush.token`, and
  `iosChannelId: id` with `push: LiveUpdatePush.channel(id)`. `schedule`
  does not accept a channel: it throws `unsupported` (on every platform).
- **`startOrUpdate`** returns `LiveUpdate?`: `null` when the user dismissed
  the live update with that key, which stays hidden (before, it returned
  the dismissed update):

  ```dart
  final update = await LiveUpdates.startOrUpdate('order-1234', content);
  if (update == null) return; // dismissed by the user: nothing is shown
  ```

  Code that ended the returned update to show the key again can no longer
  do so: use a new key for a new activity, or
  `endAll(forgetDismissed: true)`.

- **`endAll`** keeps the keys the user dismissed: `startOrUpdate` still
  shows nothing for them. Where you relied on `endAll` to show them again,
  such as at logout, call `endAll(forgetDismissed: true)`. A record of
  dismissed keys kept around `endAll` (as suggested for 0.7.0) is no longer
  needed. On iOS the plugin keeps a key when the app is told of the
  dismissal (see the `startOrUpdate` documentation); a dismissal made while
  the app was terminated is not reported, and one made while it was
  suspended may not be if it is terminated before it runs again, so that
  key shows again.
- **`LiveUpdate.update`** of an update that ended, that the user dismissed
  or that the system no longer lists throws a `LiveUpdateException` with
  the new reason `LiveUpdateFailure.ended` instead of `other`. A `switch`
  on the reason needs a case or a default branch for it.
- **Calls to one live update** run in the order they are made (see
  [Calls in order](usage.md#calls-in-order)): a call waits until the
  earlier calls to that update, and an `endAll` made before it, are done.
- **Images:** preparing the images of one call takes at most 8 seconds;
  a slower download fails the call. An image that cannot be read,
  downloaded or decoded fails it with a `LiveUpdateException`: code that
  caught `SocketException`, `FileSystemException` or other errors of the
  file system, the connection or the decoder catches
  `LiveUpdateException` instead.
- **Background action handler:** a press whose handler had not returned
  when its run stopped comes again in a later run (at most three runs).
  Tell presses apart by `event.id`, and check `event.pressedAt` before
  acting on one that may be out of date.
- **Alerts:** replace `IosLiveUpdateOptions(alert: IosAlert(title: t,
  body: b, sound: s))` with `LiveUpdateContent(alert: LiveUpdateAlert(title:
  t, body: b, iosSound: s))`, and `AndroidLiveUpdateOptions(alert: true)`
  with `LiveUpdateContent(alert: LiveUpdateAlert())`. The shared alert
  alerts on both platforms; to alert on one only, set it on the content you
  post on that platform. Android schedules made before the upgrade alert
  as they would have.
- **Android remote messages with an alert:** the content alerts when it
  has an `alert` object (`"alert": {}` is enough); `"androidAlert": true`
  without one no longer alerts. To keep an Android update silent, leave
  `alert` out of the content you send to Android: change the server first,
  as earlier versions of the app stay silent then too. `"androidAlert":
  false` still keeps an update silent, so devices that update the app
  before the server changes do not start alerting; debug builds log a
  warning for it.
- **`IosLiveUpdateOptions.extra` and `extraImages`** are removed: move them
  to `LiveUpdateContent.extra` and `extraImages` (Android reads them too,
  for custom layouts).
- **`AndroidLiveUpdateOptions.channelName`** is a `String?` that is `null`
  by default: code that reads it handles `null`. Passing a name now also
  renames an existing channel, so pass the name you want the user to see,
  in their language, and again after the language changes.
- **Empty keys:** `startOrUpdate`, `stateOf`, `find`, `remove`, `schedule`,
  `findScheduled` and `cancelScheduled` throw an `ArgumentError` for an
  empty key. Give every update a key that is not empty, such as
  `'order-$id'`; a `LiveUpdateAction` needs an id that is not empty too.
- **Android remote `end`** no longer forgets that the user dismissed the
  key, as on iOS: `startOrUpdate` with that key still shows nothing
  afterwards (a remote `start` shows it again).
- **Android remote messages that cannot be applied:**
  `LiveUpdates.handleRemotePayload` throws a `LiveUpdateException` for a
  message with `live_updates_event` that it cannot apply, instead of
  returning `false`. Wrap a direct call, such as in a background message
  handler, in `try`; `LiveUpdatesFcm.listen` passes the error to its
  `onError`.
- **Android remote messages (optional):** send `live_updates_timestamp`
  (seconds) with each message so that late ones are dropped (see
  [Remote updates](remote-updates.md)).
- **Push tokens:** `LiveUpdates.tokens` has every iOS token in one stream,
  with the update's key, from the app's start. Apps that listened to
  `onStarted` to subscribe to each `LiveUpdate.pushTokens` can use it
  instead (both keep working).
- **live_updates_fcm:** rename `LiveUpdatesToken` to `LiveUpdateToken` and
  `LiveUpdatesTokenType` to `LiveUpdateTokenType` (import
  `package:live_updates/live_updates.dart`).
- **iOS, layout file (optional):** to report taps on updates without a
  `route`, replace both `.widgetURL(state.liveUpdatesTapURL)` lines in
  `ios/LiveUpdatesWidget/LiveUpdatesWidgetLiveActivity.swift` with
  `.widgetURL(state.liveUpdatesTapURL(activityID: context.activityID))`,
  then run `dart run live_updates:create ios` again (see
  [Upgrading the layout file](ios-setup.md#upgrading-the-layout-file)).
  Without it, taps on updates with a route still reach `onTap`, with the
  id and key of the update that shows that route, and `diagnose()` warns
  about the layout file. When several updates show the same route (such
  as `/orders`), the tap may name another of them than the one tapped.
- **iOS, layout file (optional):** files generated by 0.8.0 have a
  `switch state.layout` in every Dynamic Island region, so a layout of
  your own can replace a region. An older file keeps working; wrap a
  region in the same switch when you need it (see
  [Choose the iOS layout](custom-layouts.md#choose-the-ios-layout)).
- **iOS pushes, colors:** once `dart run live_updates:create ios` updated
  the widget files, a push without `tintArgb` takes the accent color from
  `colorArgb`. A server that sends `colorArgb` for Android alone sends
  `"tintArgb": null` too to keep the default accent on iOS (the `toJson()`
  of 0.8.0 does so).
- **Android text on Android 16+:** the steps, the journey, the metrics as
  text and a paused timer now follow the body and the caption in the
  notification text instead of being the sub text in the header. Check
  that the body is short enough for what follows to show in the collapsed
  notification, or set `AndroidLiveUpdateOptions.separator`. Android 17
  `MetricStyle` keeps them in the sub text.
- **Android custom layouts:** `mode: AndroidLiveUpdateMode.ongoing` is no
  longer needed next to `customLayout` (a custom layout is an ongoing
  notification in every mode, without a warning), and
  `LiveUpdateIssueCode.customLayoutNotPromoted` is deprecated, as `check()`
  no longer reports it, and will be removed in 0.9.0. Metrics, steps and
  the journey now fill views of their own (`live_update_metric_0_value` and
  others, see
  [Fill the Android layouts](custom-layouts.md#fill-the-android-layouts)),
  so a layout can show them without passing them in `extra`.
- **Experimental APIs:** `AndroidCustomLayout`,
  `AndroidLiveUpdateOptions.customLayout`, `criticalMetric` and the
  semantic styles (`LiveUpdateSemanticStyle` and the `semanticStyle`
  options) are marked `@experimental` (see
  [Stability](stability.md#experimental-apis)). The analyzer now reports
  their use with the `experimental_member_use` warning, which fails
  `flutter analyze`. Add `// ignore: experimental_member_use` before each
  use, or set `experimental_member_use: ignore` under `analyzer: errors:`
  in `analysis_options.yaml`.
- **Android, notifications shown before the update:** their taps still
  reach `onTap`, with the update's id and key, while the update is shown.
  A tap on one that had already ended is not reported, because such a
  notification closes when tapped and the plugin can no longer tell which
  update it was.
- **Custom platform implementations** (`LiveUpdatesPlatform`): `actions`
  and `takeQueuedActions` use `LiveUpdateActionEvent`, `taps` is a
  `Stream<LiveUpdateTap>`, and `tokens` replaces `pushTokens(id)` and
  `pushToStartTokens`. `start`, `startOrUpdate` and `schedule` take a
  `LiveUpdatePush push`, `startOrUpdate` returns `Future<String?>` (`null`
  for a dismissed key), and `endAll` takes `forgetDismissed`. `startedIds`,
  `launchTap` and the new `remove(key)` have defaults.
- **Tests with `FakeLiveUpdates`:** `simulateTap` takes the id of a shown
  update (`fake.byKey('order-1')!.id`) instead of a route; use
  `simulateLaunchTap` for the tap that launched the app.
  `FakeLiveUpdate.push` and `FakeScheduledLiveUpdate.push` replace
  `pushUpdates` and `iosChannelId`, and the recorded `start`,
  `startOrUpdate` and `schedule` calls have a `push` argument instead.
  `endAll` records `forgetDismissed`. The fake follows the new behavior
  above: `startOrUpdate` returns `null` for a dismissed key, `endAll` keeps
  dismissed keys, and `update` of an update that is not running fails with
  `LiveUpdateFailure.ended`.

## From 0.7.4 to 0.7.5

- **iOS, apps with CocoaPods:** running `dart run live_updates:create ios`
  (as after every update) sets `OTHER_LDFLAGS` and `OTHER_SWIFT_FLAGS` of
  the widget extension to an empty value, so the widget no longer inherits
  the settings of the app's pods. With static frameworks
  (`use_frameworks! :linkage => :static`) the widget no longer contains
  the plugins and Flutter, which could make it fail to link. Apps that
  build now keep working without running it again. A widget whose code
  imports a module that is not in the iOS SDK (such as a pod) is left as
  it is; if it fails to build, set only what it needs in these settings of
  the widget target. If your layout depends on Swift flags that Runner's
  settings define (such as `-D STAGING`), add them to the widget.
  `create ios` keeps a value that is already set. With `--no-xcode` it
  does not change the Xcode project, and `diagnose()` stops warning once
  the new widget files are written: set both to an empty value yourself
  (step 8 of [Manual setup](ios-setup.md#manual-setup)).
- **iOS, only to use the button border**
  (`IosLiveUpdateOptions.buttonBorderColor` and `buttonBorderWidth`): the
  widget draws it once you have run `dart run live_updates:create ios`.
  Until then the buttons have no border, so buttons with a fully transparent
  `buttonBackgroundColor` show only their text, in white (hard to read on a
  light background): run it before you use such a fill.
  `LiveUpdates.diagnose()` also warns that the widget files are older than
  the plugin. The generated layout file needs no change; a custom layout of
  your own that shows `LiveUpdatesActionButtons` can also pass
  `border: palette.buttonBorder, borderWidth: palette.buttonBorderWidth`.

## From 0.7.1 to 0.7.2

- **iOS, only to use the button colors**
  (`IosLiveUpdateOptions.buttonBackgroundColor` and
  `buttonForegroundColor`): the widget draws them once you have run
  `dart run live_updates:create ios` (as after every update). Until then
  the buttons keep their usual colors and `LiveUpdates.diagnose()` warns
  that the widget files are older than the plugin. The generated layout
  file needs no change; a custom layout of your own that shows
  `LiveUpdatesActionButtons` can pass
  `background: palette.buttonBackground, foreground: palette.buttonForeground`
  from a `LiveUpdatesPalette(state, luminanceReduced: ...)`.

## From 0.6.x to 0.7.0

- **Android: `endAll` no longer keeps swiped-away keys hidden.** After
  `LiveUpdates.endAll()`, `startOrUpdate` (and a schedule kept with
  `includeScheduled: false`) shows a key again even if the user had swiped
  its live update away, as on iOS. Before, Android kept such a key hidden
  until `LiveUpdate.end` or a remote `end` or `start`. If your app calls
  `endAll` at every launch (see
  [When the app is closed](usage.md#when-the-app-is-closed)) and then
  starts keys again from your data, note what the user swiped away before
  calling `endAll`, and keep that record yourself:

  ```dart
  for (final key in orderKeys) {
    if (await LiveUpdates.stateOf(key) == LiveUpdateState.dismissed) {
      dismissedKeys.add(key); // keep it, for example in your storage
    }
  }
  await LiveUpdates.endAll();

  // Later, when you start keys again:
  if (!dismissedKeys.contains(key)) {
    await LiveUpdates.startOrUpdate(key, content);
  }
  ```

  Take a key out of the record when you use it for something new to
  follow, such as a new delivery under the same key; until then it stays
  hidden.

  On iOS, `stateOf` reports `dismissed` only while the system still lists
  the activity, so the record can miss keys dismissed while the app was not
  running.

- **Android: more `ended` events.** `endAll()` and a remote `end` now
  also report `LiveUpdateState.ended` on `LiveUpdate.states` for a live
  update that is no longer on screen (for example because the user turned
  off the app's notifications), as `LiveUpdate.end` already did. This
  covers live updates started or updated since the app's process last
  started (Android can stop it while the app is in the background). If you
  listen to `states`, make sure your handler expects this event.
- **iOS, only to use `LiveUpdateContent.imageShape`:** the widget draws the
  picture in a circle once you have run `dart run live_updates:create ios`
  (as after every update). Until then the picture keeps its usual shape and
  `LiveUpdates.diagnose()` warns that the widget files are older than the
  plugin. The generated layout file needs no change; a custom layout of
  your own can pass `circle: state.liveUpdatesCircleImage` to
  `LiveUpdatesPhoto`.

## From 0.5.x to 0.6.0

- **Android package name:** the plugin's Java and Kotlin package is now
  `com.t_tech_app.live_updates` (was `com.ttechapp.live_updates`). Most
  apps need no change. Update keep rules (ProGuard / R8) and code that name
  the old package, such as `LiveUpdatesBridge.EXTRA_ROUTE`.
- **Android default icon:** rename the meta-data
  `com.ttechapp.live_updates.default_icon` in `AndroidManifest.xml` to
  `com.t_tech_app.live_updates.default_icon`. The old name still works for
  now, and `LiveUpdates.diagnose()` warns about it.
- **Right after the app update:** on Android, the buttons of live updates
  already shown work again once the app updates or replaces them. On iOS,
  presses still waiting and the record of scheduled live updates are not
  carried over, and the background handler applies again once the app has
  registered it at its next launch. See the CHANGELOG for details.

## From 0.5.6 to 0.5.7

- **Not breaking; only for `IosLiveUpdateOptions.expandedLeading`:** the
  new option needs a change in your iOS layout file, which `create ios`
  keeps. Without it the option has no effect and `LiveUpdates.diagnose()`
  warns. See
  [Upgrading the layout file](ios-setup.md#upgrading-the-layout-file).

## From 0.4.x to 0.5.0

- **`create_widget` is now `create ios`:** replace
  `dart run live_updates:create_widget` with
  `dart run live_updates:create ios`. The options and the behavior are the
  same, and your layout file and other edited files are kept.
  `dart run live_updates:create` with no platform sets up every platform
  the app has, including the optional
  [Android custom layouts](custom-layouts.md#customizing-the-android-notification); use
  `create ios` if you only need the widget.
- **`extra` and `extraImages` moved to `LiveUpdateContent`:** move them
  from `IosLiveUpdateOptions` to
  `LiveUpdateContent(extra: ..., extraImages: ...)`. The old fields are
  deprecated. They still work on iOS (merged with the new ones; the iOS
  value wins for the same key), but Android custom layouts read only the
  new fields. The keys in the iOS content state and in push payloads are
  unchanged.

## From 0.3.x to 0.4.0

- **Android keeps an ended update for up to 4 hours by default**, as iOS
  does: `end()` without `finalContent` no longer removes the notification at
  once but leaves the content shown last as a regular notification, and
  `dismissAfter: null` (also a remote `end` without
  `live_updates_dismiss_after`) means 4 hours instead of "until dismissed".
  To remove it at once as before, pass `dismissAfter: Duration.zero` (remote:
  `"live_updates_dismiss_after": 0`). `endAll()` removes these too.
- **Android `start`, `startOrUpdate` and `update` throw a
  `LiveUpdateException`** while notifications are turned off for the app or
  its channel, as on iOS (`schedule` and `reschedule` too, for a time that
  has passed). Before, they returned as if the update were
  shown. Check `isSupported()` first, or catch the exception.
- **Android removes a notification when its countdown ends** (a
  notification's countdown cannot stop at zero), and leaves out the timer of
  a countdown that is already over. Pass
  `AndroidLiveUpdateOptions(removeAtCountdownEnd: false)` to keep it.
- **iOS 16.2 and later:** Live Activities now work from iOS 16.2. Run
  `create ios` again, then lower the deployment target of the
  `LiveUpdatesWidget` target to 16.2 in Xcode and check that your layout file
  builds for it (`create ios` does not change an existing target, and
  says when it is higher; with `--no-xcode` check it yourself).
  `create ios` also adds `LiveUpdatesWidget` = YES to the widget's
  `Info.plist`, so the plugin checks that extension: until it supports the
  device's iOS, `isSupported()` stays `false` there, so the app does not
  start activities that no widget can show. Without the key, any widget
  extension of the app that supports the device's iOS counts: on iOS 16.2
  to 17.1, `isSupported()` can then return `true` while the Live Activity
  extension still targets 17.2 (as in 0.3.x), and activities may start
  without being shown. If you set up the extension by hand, add the key
  yourself (see [Manual setup](ios-setup.md#manual-setup)).
- **What stays after `end` has no buttons or running timers** on either
  platform (the final content, or the content shown last).
- **iOS `startOrUpdate` replaces an ended activity** with the key that is
  still on the Lock Screen, instead of doing nothing; only an activity the
  user dismissed still keeps the key from starting.
- **Android remote `alert`:** an `alert` object in `live_updates_content`
  now alerts. Send `"androidAlert": false` to keep such an update silent.

## From 0.2.x to 0.3.0

- **Android live updates are removed after 8 hours by default**
  (`AndroidLiveUpdateOptions.maxDuration`), as iOS ends Live Activities after
  at most 8 hours. To keep the old behavior, pass
  `AndroidLiveUpdateOptions(maxDuration: null)`; remote payloads send
  `"maxDurationMillis": 0`.
- Run `create ios` again (and update your layout file as described in
  [Upgrading](ios-setup.md#upgrading)) to show
  `endedContent` on iOS.

## From 0.1.x to 0.2.0

Icons are now `LiveUpdateIcon` values (see [Icons](usage.md#icons)):

| 0.1.x | 0.2.0 |
| --- | --- |
| `iconName: 'ic_stat'` | `icon: LiveUpdateIcon.native('ic_stat')` |
| `progressTrackerIcon: 'ic_car'` | `progressTrackerIcon: LiveUpdateIcon.native('ic_car')` |
| `LiveUpdateAction(iosSystemImage: 'xmark')` | `LiveUpdateAction(icon: LiveUpdateIcon.symbol('xmark'))` |
| `LiveUpdateAction(androidIcon: 'ic_close')` | `LiveUpdateAction(androidIcon: LiveUpdateIcon.native('ic_close'))` |

In remote payloads, `"iconName": "ic_stat"` becomes
`"icon": {"native": "ic_stat"}`, and so on for `progressTrackerIcon` and the
button keys (`systemImage` becomes `"icon": {"symbol": ...}`). Run
`create ios` again so the widget reads the new keys and gets its asset
catalog. On iOS, activities started before the upgrade show the default
icon until their next update.
