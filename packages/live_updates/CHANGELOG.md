## 0.8.2

- **iOS: updating the package is not enough.** Run
  `dart run live_updates:create ios` again, with the options you used before
  (such as `--name`), and release the app with the new widget files. The widget
  reads the content of a push and draws the Lock Screen with its own copy of
  the plugin's files, so without the new ones the problems below are not fixed
  on iOS, and the app can only limit them. `LiveUpdates.diagnose()` warns while
  the widget files are older than the plugin. Your layout file stays as it is.
  See
  [Upgrading](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/upgrading.md).
- **Security fix:** a button whose `requiresUnlock` in a push or data message
  was not a boolean but, for example, `1` or `"yes"` counted as one without it,
  so it could work on a locked device without the unlock. On iOS 27.3.1, the
  only version tested on a locked iPhone, the system asked for the unlock for
  every button; other versions may not. On Android and iOS such a value now
  asks for the unlock, and so does an `opensApp` that is not a boolean, which
  does not open the app. `null` and `"true"` count as before. Until the app has
  the new iOS widget files, it ignores presses of such buttons, also with the
  text `"true"` for `requiresUnlock`.
- **Security fix:** on Android and iOS, when one of several buttons with the
  same id asks for the unlock or opens the app, the others ask for the unlock
  too. Before, a press of one that did not ask could pass for a press of the
  other. On iOS this counts a button that is not shown, such as one without a
  title; when its id is not text, all others ask. Until the app has the new iOS
  widget files, it ignores presses of such buttons. Android leaves out a
  button whose id has half of a surrogate pair alone, such as an emoji cut in
  two: the system could take it for another.
- **Security fix:** on iOS, a locked device that hides private content could
  show `endedContent` from `endAt` on, also when the live update has a
  `publicContent`. (On iOS 27.3.1, the only version tested on an iPhone, the
  system hid the text.) Now it shows the title of `publicContent` and no other
  text. Until the app has the new widget files, it sends that title in place
  of its own `endedContent`, also for an unlocked device; the `endedContent` of
  a push can still be shown, until the app ends the live update.
  `LiveUpdatePreview` shows the same title.
- **Security fix:** on Android, an unknown `androidLockScreenVisibility` in a
  remote payload, such as a misspelled `"secret"`, hides the notification on a
  secure lock screen instead of counting as `"private"`.
- **Behavior change:** the content applied last to a live update (on iOS, to
  each Live Activity) decides whether its buttons ask for the unlock. The screen
  can still show a button from before. Once content is applied in which that
  button asks for the unlock or opens the app, a press of the old one, which came
  without the unlock, does nothing. For a call of the app that is once it
  returned without an exception (one that fails, such as with the notification
  channel off, may stop the button too), and for a message on Android once its
  time is stored. On iOS this needs the new widget files, can take a moment
  longer, and does not happen for content over ActivityKit's 4 KB limit (see
  below). Older content can be
  the one applied last, for example with messages without
  `live_updates_timestamp`, and its buttons work as it says. So set
  `requiresUnlock` from the start and in all content of a key:
  [When a button starts to ask for the unlock](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/usage.md#when-a-button-starts-to-ask-for-the-unlock)
  tells more.
- Docs: on iOS the system drops content over ActivityKit's 4 KB limit without an
  error (seen on iOS 27). `start` throws, but `update`, and `startOrUpdate` or
  `end` of a running live update, return normally and the Live Activity stays as
  it was. How to avoid it, for example with `check()` and a small `finalContent`:
  [Platform limits](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/platform-limits.md#ios-limits).
- **Behavior change:** on Android, a button that an earlier version of the app
  showed does nothing while the device is locked, until the live update is
  posted again.
- **Behavior change:** on Android, the `live_updates_timestamp` of an `update`
  or `end` message is stored before its content is shown, not after, as that of
  a `start` was. When the content cannot be
  shown, an older message that arrives later is still dropped, so nothing new
  may be shown until the same message or a newer one arrives. An `update` that
  waits for its `start` also waits for the next one when that `start` cannot be
  shown.
- Android: when the final content of an `end` cannot be shown, the same `end`
  also works when it comes again within three seconds, and the live update is
  reported ended only once it has ended.
- The log tells when a button press is ignored for the unlock, and why, without
  its content. On Android, a press of a button from before the live update
  changed is not logged: the system drops it.
- Android: when native code passes text that is not a JSON object to
  `LiveUpdatesBridge`, the error does not quote it.
- Release builds no longer log these names, only their length, since an app can
  build them from its data: a Flutter asset that is not found (Android), an
  icon asset that cannot be shown, and a key of `extraImages` whose picture
  cannot be stored. Debug builds still log the names.

## 0.8.1

- **Behavior change:** an image with more than 52 million pixels (width x
  height) is no longer decoded, because a small file can declare a size
  that needs gigabytes of memory. The call fails with a
  `LiveUpdateException` that names the image and its size (an image of
  `extraImages` is left out, and an icon asset is replaced by the default
  icon). Photos of 48 and 50 megapixels still work; scale down photos of 108
  or 200 megapixels first.
- **Behavior change:** `create ios` and `create android` stop before they
  write anything when a file or folder they would write is a symbolic link,
  print its path and exit with code 73. Before, they changed what the link
  pointed to.
- **Behavior change:** on Android, stored content (schedules, content for
  `endAt`, remote updates that came before their start, and button presses
  that wait) is no longer in the app's preferences but in files that backups
  leave out. The first start after the update moves what an earlier version
  stored. An earlier version of the plugin does not read the new files, so an
  app that goes back to one does not show its schedules, and can show them
  late once it uses this version again.
- **Behavior change:** on Android 11 and earlier, buttons with
  `requiresUnlock: true` ask the user to unlock the device first, as on
  Android 12 and later and on iOS. Before, they could be pressed on the lock
  screen without unlocking. The press goes to the same place as before
  (`LiveUpdates.onAction` or the background handler) and the app is not
  opened, but the notification shade closes when such a button is pressed,
  also on an unlocked device.
- **Behavior change:** the text in the expanded Dynamic Island grows with the
  user's text size only up to extra large (`xLarge`). With larger sizes the
  buttons were cut off, because the height of the island is limited. The
  Lock Screen still follows every size. For the same reason a long body
  there takes one line when buttons and a caption or the progress bar are
  below it, unless `IosLiveUpdateOptions.bodyMaxLines` is set, and the
  progress ring of `expandedTrailing` is as large as that of
  `expandedLeading` instead of filling the space next to the title. On iOS
  26 and later the buttons keep a small gap at both sides, clear of the
  rounded corners. Run `dart run live_updates:create ios` again to get it
  (widget files version 9); your layout file does not change.
- **Behavior change:** on iOS, when every widget with the `LiveUpdatesWidget`
  mark has layout version 3 or later, a tap URL that has only a route is no
  longer reported: another app or a web page could open one. It takes effect
  once you run `dart run live_updates:create ios` again, which now also looks
  for the older tap URL in Swift files of your own next to the layout file,
  and records version 2 when it finds one (see "Upgrading the layout file" in
  `doc/ios-setup.md`). A live update drawn before the app was updated to
  layout version 3 can still have such a URL until its next update; a tap on
  it opens the app without its route. A debug build logs each tap that is not
  reported for this reason.
- **Behavior change:** reads wait for the calls made before them in the same
  isolate: `LiveUpdates.find`, `stateOf`, `findScheduled`,
  `LiveUpdate.state` and `isPromoted` for calls to the same live update, and
  `LiveUpdates.active` and `scheduled` for all calls. Before, `find` right
  after a `startOrUpdate` that was not awaited returned `null`, and `stateOf`
  right after an `end` returned the state from before. A read made while such
  a call runs returns later than before: when the call is done, or after 10
  seconds for a call that does not finish. Calls made after a read do not
  wait for it. `active` and `scheduled` leave out what is added while they
  wait, by such a call or from elsewhere (a push, a schedule that comes due,
  the background action handler); the next read has it, and
  `LiveUpdates.watchActive` and `onStarted` report an update that starts.
  These and the other streams do not wait.
- In widget tests that keep one platform for several tests (for example a
  `FakeLiveUpdates` set once in `setUpAll`), calls such as `startOrUpdate`
  and `endAll` no longer hang in every test after the first.
- iOS: the compact Dynamic Island keeps a small gap before its trailing item
  while the island is limited in width (iOS 27). On an iPhone that shows two
  Live Activities side by side, the progress ring touched the icon. It comes
  with the same widget files.
- iOS: on the trailing side of the expanded Dynamic Island, the progress ring
  has the accent color and the icon the same size as on the leading side.
  Without buttons, the ends of the progress bar are no longer cut off by the
  rounded corners. It comes with the same widget files.
- `LiveUpdateImage.network` no longer reads the body of a redirect. When a
  redirect is not allowed, the error names the URL the app passed and the
  reason, no longer the target, which the server chose.
- Android: the log no longer has icon and asset names that are not valid
  names (they can come from a remote payload), only their length, and in
  release builds an error is logged with its type only.
- Android: an image name in a remote payload that starts with `.` is
  ignored, as on iOS.
- iOS: the folder with images and icons in the App Group is marked as
  excluded from backups.

## 0.8.0

- **Breaking:** `LiveUpdates.onTap` is a `Stream<LiveUpdateTap>` instead
  of a stream of routes. A `LiveUpdateTap` has the update's `updateId`,
  its `key` and the `route` of the content it showed, and taps on updates
  without a route are reported too (on iOS with layout version 3, see
  below). For the old stream of routes:
  `LiveUpdates.onTap.where((t) => t.route != null).map((t) => t.route!)`.
- **Breaking:** the tap that launched the app comes from
  `LiveUpdates.launchTap()` (the same tap on every call, so a router and
  analytics can both read it), no longer from `onTap`, which reports taps
  made while the app runs. Taps made before anything listens still reach
  the first listener, one at a time: the ones a listener does not take
  because it stops or is paused (such as `first`, or an `await for` loop
  busy with a tap) are kept for the next one. `launchTap()` can be called
  as early as `main`: on iOS it waits until the app becomes active (at most
  5 seconds after the launch), so a launch tap that arrives after Dart
  started is not missed. On Android, when the Flutter engine runs before
  the first activity (add-to-app) and reads `launchTap()` before it, the tap
  that opens the activity comes from `onTap`.
- **Breaking:** `LiveUpdate.actions` is a `Stream<LiveUpdateActionEvent>`,
  as `LiveUpdates.onAction` (before, a stream of action ids):
  `update.actions.map((e) => e.actionId)` gives the old values.
- **Breaking:** `LiveUpdateActionEvent` has the update's `key`, an `id`
  unique per press and `pressedAt`; `id` and `pressedAt` are required by
  its constructor. A press is delivered at least once: use `id` to
  recognize one that comes again, for example as an idempotency key.
- **Breaking:** `start`, `startOrUpdate` and `schedule` take
  `push: LiveUpdatePush` instead of `pushUpdates` and `iosChannelId`:
  `pushUpdates: true` becomes `push: LiveUpdatePush.token`, and
  `iosChannelId: id` becomes `push: LiveUpdatePush.channel(id)`. A
  schedule cannot join a broadcast channel: `schedule` with
  `LiveUpdatePush.channel` throws `unsupported` (on every platform).
- **Breaking:** `LiveUpdates.startOrUpdate` returns `LiveUpdate?`: `null`
  when the user dismissed the live update with that key, which is not
  shown again (before, it returned the dismissed update). iOS drops a
  dismissed activity from its list at once, so the plugin now keeps the
  key when the app is told of the dismissal, which iOS does while the app
  runs; before, `startOrUpdate` showed a new activity then. A dismissal
  made while the app was terminated is not reported, and one made while it
  was suspended may not be if it is terminated before it runs again; then
  that key shows again.
- **Breaking:** `LiveUpdates.endAll()` keeps the keys the user dismissed,
  so `startOrUpdate` still shows nothing for them.
  `endAll(forgetDismissed: true)` forgets them too, for example at logout.
  Removing an update after it ended (by the app, a push `end` or the
  system) is not a dismissal; on iOS when the app saw it end, also when it
  starts or comes to the foreground (an end it was not told of cannot be
  told from a dismissal).
- **Breaking:** `LiveUpdate.update` of an update that ended, that the user
  dismissed or that the system no longer lists throws a
  `LiveUpdateException` with the new reason `LiveUpdateFailure.ended`
  (before, `other`). New values may be added to `LiveUpdateFailure` in
  minor releases, while `LiveUpdateState`, `LiveUpdateIssueSeverity` and
  `LiveUpdateDiagnosticStatus` keep their values.
- **Behavior change:** calls that change one live update run in the order
  they are made, also when they are not awaited: `LiveUpdate.update` and
  `end`, and `startOrUpdate`, `remove`, `schedule`, `cancelScheduled` and
  `ScheduledLiveUpdate.reschedule` and `cancel` with its key. A failed call
  does not stop the next one, one that takes longer than 10 seconds no
  longer holds the ones after it, and calls to other live updates do not
  wait.
  `endAll` and `cancelAllScheduled` wait for the calls made before them,
  and calls made after them wait for them. Calls of the app and of the
  background action handler (another Flutter engine) to one live update
  are applied one at a time, in the order they reach the platform.
- **Breaking:** one alert for both platforms: `LiveUpdateContent.alert`.
  `IosLiveUpdateOptions.alert`, `IosAlert` and `AndroidLiveUpdateOptions.alert`
  are removed; `LiveUpdateAlert(iosSound: 'name.caf')` plays a sound file
  of the app bundle on iOS. Android alerts when the content has an
  `alert`, also in remote payloads (`"alert": {}` is enough; leave it out
  to stay silent); `"androidAlert": true` without an `alert` no longer
  alerts. A remote payload with `"androidAlert": false` still stays silent,
  so a server written for an earlier version does not make updates alert,
  and debug builds log a warning. Android schedules made with an earlier
  version alert as they would have.
- **Breaking:** the deprecated `IosLiveUpdateOptions.extra` and
  `extraImages` are removed: use `LiveUpdateContent.extra` and
  `extraImages`, which Android reads too.
- **Breaking:** `AndroidLiveUpdateOptions.channelName` is a `String?`,
  `null` by default (before, `'Live updates'`). A new channel still gets
  the name ("Live updates" when it is `null`), and now `start`,
  `startOrUpdate`, `update` and `end` rename an existing channel when they
  pass another name, such as after the user changed the language; `null`
  keeps the name. Only the name changes, not the importance or the other
  settings of the channel, which are the user's. Remote payloads and
  scheduled updates do not rename a channel.
- **Breaking:** an empty key fails `startOrUpdate`, `stateOf`, `find`,
  `remove`, `schedule`, `findScheduled` and `cancelScheduled` with an
  `ArgumentError`, in the returned future. Before, Android showed the
  update, but dropped its taps and presses. A `LiveUpdateAction` with an
  empty id fails an assert, `check()` reports buttons with the same id (new
  `LiveUpdateIssueCode.duplicateActionId`), and Android leaves out a button
  of a remote payload without an id, whose presses could not be delivered.
- New `LiveUpdateContent.color`: the accent color on both platforms.
  `IosLiveUpdateOptions.color` and `AndroidLiveUpdateOptions.color` take
  precedence on their platform.
- New `LiveUpdateContent.copyWithout`: a copy without the fields given,
  such as `copyWithout(timer: true, progress: true)` once a delivery has
  arrived (`copyWith` keeps a value when given `null`).
- New `LiveUpdateTimer.paused(time)`: a stopped countdown or stopwatch
  (Android shows its time as text, as a notification's chronometer cannot
  stop). `LiveUpdateTimer.countdown(end, start: start)` also shows a
  progress bar for the time from `start` to `end` when the content has no
  `progress`: iOS fills it as time passes, Android shows how far the time
  was at each post. Remote payloads send them as `timerPaused` (seconds
  shown) and `timerStart` with `timerEnd`.
- New `AndroidLiveUpdateOptions.defaultChannelId` (`'live_updates'`), the
  default of `channelId` and of `diagnose(androidChannelId:)`.
- New typed getters of `LiveUpdateMetric.value`: `intValue`, `doubleValue`,
  `stringValue`, `dateTimeValue` and `durationValue` (`null` for other
  kinds).
- Android: remote payloads can carry `live_updates_timestamp`, when the
  server sent them in seconds (a number or its text). A payload sent before
  the one applied last for the same id is dropped, and so is one sent in
  the same second or before once the app or the user changed the update
  since (a call of the app, a swipe or a timeout). Only the server's times
  are compared, so the device's clock does not matter. Payloads without it
  apply as before. An `update` that arrives before its `start` is kept for
  60 seconds and applied after the `start` when both have a timestamp and
  it was sent in a later second. `tool/send_push.dart` sends the timestamp.
- iOS 26+: a scheduled Live Activity that starts while none with its key
  is running and the user dismissed an earlier one with the key is ended
  once the app runs, as `startOrUpdate` would show nothing then. A
  `startOrUpdate` right after a schedule with its key started updates the
  scheduled Live Activity, not the one it replaces.
- **Behavior change:** Android: a remote `end` no longer forgets that the
  user dismissed the update's key, as on iOS: `startOrUpdate` with that key
  still shows nothing (a remote `start` shows it again). A remote `start`,
  `update` or `end` whose `live_updates_content` is not a JSON object fails
  with a `LiveUpdateException` (also with `FakeLiveUpdates`) and changes
  nothing; before, an `end`
  reported `ended` and forgot the dismissal while the notification stayed.
  The message does not quote the content, which may hold private data.
- **Behavior change:** preparing the images of one call (the downloads of
  `LiveUpdateImage.network` and resizing) takes at most 8 seconds from when
  the call runs; a slower one fails the call with a `LiveUpdateException`,
  so a call made after it no longer runs first. Before, each step of a
  download could take 15 seconds. A URL used twice in one call (such as the
  same logo for `image` and the ended image) is downloaded once.
- **Behavior change:** an image that cannot be read, downloaded, decoded or
  stored (a missing file or asset, a lost connection, bytes that are not an
  image) fails the call with a `LiveUpdateException`. Before, the error of
  the file system, the asset bundle, the connection or the decoder came
  through as it was. The message names the image (a URL without its query,
  which can hold a signature) and the type of the error, not the error's
  own message, which can hold the whole URL. The final content of
  `LiveUpdate.end` is the exception: a picture of it that fails is left
  out (debug builds say which), so the update still ends.
- **Behavior change:** `toString()` of `LiveUpdate`, `LiveUpdateActionEvent`,
  `LiveUpdateTap` and `LiveUpdateToken` shows a short hash of the update id
  (such as `LiveUpdate(#1a2b3c4d)`) instead of the id: on Android the id of
  an update started with a key is the key, which may be your own id. The
  same id gives the same hash within one Flutter engine while it runs.
  For the same reason, the messages of failed calls no longer name the
  update, and on Android a `LiveUpdateException` has the Java exception's
  class and text without its Java stack trace (debug builds print the
  stack trace of an unexpected failure). In release builds, the log lines
  that the plugin's Dart code prints about a failure give only the error's
  type.
- Android: `remove(key)` also ends a live update of that key that the
  system does not list (such as while notifications are turned off), and
  reports it ended; it leaves live updates started without a key alone.
  An ended update keeps its key while its notification is kept, also when
  the system has not listed it yet, so `remove(key)` right after `end`
  finds it. `endAll` no longer lists the ended notifications it removed
  while the system still shows them for a moment.
- **Behavior change:** presses of buttons that open the app
  (`LiveUpdateAction.opensApp`) never go to the background action handler.
  They wait until the app listens to `onAction` (or `LiveUpdate.actions`),
  however long the app takes to start. Before, they went to the handler
  when no listener took them within 5 seconds. Only the latest 5 presses of
  an update wait; they are dropped when the update is no longer shown and
  by `endAll`. In debug builds a warning is logged when one waits for 10
  seconds, and `diagnose()` reports waiting presses (new check
  `LiveUpdateDiagnosticCheck.openAppPresses`).
- **Behavior change:** the background action handler gets presses one at a
  time, first the ones no run took yet. A press whose handler has not
  returned when the run stops (its time is up, or the app is stopped) comes
  again in a later run, at most three runs in all; before, presses not
  handled yet were lost. That run starts when another press goes to the
  handler, or when the app starts or stops listening to presses, possibly
  much later: check `LiveUpdateActionEvent.pressedAt` before acting on a
  press that may be out of date. A run that stops because its time is up
  starts again at once for the presses made meanwhile. A press handed to an
  `onAction` or `LiveUpdate.actions` listener is delivered. While the only
  listeners of a press are paused, such as an `await for` loop busy with
  the previous press, they do not take it: it waits in the plugin's queue
  until one of them resumes (instead of in the loop's buffer, which is lost
  when the loop stops), and goes to the background handler once none of
  them listens any more. Presses made while the app is in the background
  go to the background handler, as before; the run they start also takes
  the presses that were waiting.
- **Behavior change:** `onAction` and `LiveUpdate.actions` get no presses
  inside the background action handler, which gets each press as its
  argument; debug builds say so. Before, listening there (such as in code
  the handler shares with the app) took the presses away from the app's
  listener until the app listened again. In an app with more than one
  Flutter engine, the last engine that starts listening gets the presses.
- **Behavior change:** at most the latest 100 presses wait in the plugin's
  queue (for a listener or the background action handler), none longer
  than a day; older ones are dropped. Before, presses that nothing took,
  such as in an app without a background handler that listens to
  `onAction` on some screens only, piled up. `FakeLiveUpdates` keeps the
  same limits.
- **Behavior change:** Android: a remote payload with `live_updates_event`
  that cannot be applied fails with a `LiveUpdateException` (also with
  `FakeLiveUpdates`) instead of returning `false`: an event other than
  `start`, `update` or `end`, no `live_updates_id`, or a `start` or
  `update` without `live_updates_content`. `LiveUpdatesFcm.listen` passes
  the error to its `onError`. A payload without `live_updates_event` still
  returns `false`.
- Android: a remote `start` to a channel the app has not created, which
  posts to the default channel, is checked against the default channel:
  when the user turned that one off, nothing is shown or reported started.
  Before, it was reported started.
- Android: a notification removed by `AndroidLiveUpdateOptions.timeoutAfter`
  is told from a swipe by the time since it was posted, as the system
  counts it, not by the device clock. Before, setting the clock back could
  make a timeout count as a dismissal, which hid its key.
- Android: images are kept outside the app's cache (in the no-backup files
  directory), where the system no longer removes them while a scheduled
  update or the final content of an ended one still needs them. Images
  stored by an earlier version are still found.
- Beyond 200 stored images, the ones used least recently are removed, but
  not those used within 12 hours (the longest a live update shows by
  default) or needed by a schedule. Before, only
  images unused for a day were removed. Storing an image no longer copies
  its bytes to compute its file name.
- An `IosLiveUpdateOptions.relevanceScore` that is not finite (NaN,
  infinity) is left out, as other numbers that are not finite are. Before,
  the call failed.
- iOS: a `progress` from a push is kept between 0 and 1 (before, 60
  showed as 6,000%), once `dart run live_updates:create ios` updated the
  widget files.
- iOS: every URL of the plugin's scheme is handled by the plugin, also one
  that is malformed. Before, such a URL could reach the app as a deep link,
  so another app could open a route of the app with it.
- Android: `AndroidScheduleOptions(window: Duration.zero)` is the shortest
  window. Before, it asked for an exact alarm, which fails without the
  permission: the update then did not show until the app opened.
- Android: taps and buttons that open the app start its activity with
  `FLAG_ACTIVITY_NEW_TASK`, as Android asks of notifications (before,
  Android added it).
- `dart run live_updates:create android --force` keeps the copy of a
  changed layout in `android/app/live_updates_backup/`. Before, it was put
  next to the layout in `res/layout`, where it stopped the next build.
- Android: an activity that the system creates again from its saved state,
  such as after it stopped the app's process in the background, no longer
  reports the tap or the press of a button that opens the app that
  launched it a second time.
- **Behavior change:** `LiveUpdate.states` first gives the current state,
  then each change, and does not repeat a state. It no longer misses a
  change made between `start` (or `state()`) and the listen. On Android,
  where a key that starts again keeps its id, the update reports
  `active` again and then its next changes.
- **Behavior change:** `LiveUpdates.onStarted` no longer misses starts made
  before it is listened to, such as a scheduled or remote start while the
  app starts up: they reach the first listener, one at a time, and the ones
  it does not take because it stops or is paused stay kept for the next
  one. A kept start of an update that ended or was dismissed before then is
  dropped, and on Android a key that starts again is reported again. Updates
  already running when the app started are still not reported.
- New `LiveUpdates.watchActive()`: the running live updates, first the
  current list and then the list again whenever one starts or ends,
  without missing a change made while it reads.
- New `LiveUpdates.tokens`: every iOS push token in one stream (the
  push-to-start token and the token of each update, with its id and key),
  watched from the app's start, so tokens of updates started by a push or a
  schedule are not missed. A new listener first receives the current
  tokens, and a token is not repeated while it stays the same.
  `LiveUpdates.pushToStartTokens` and `LiveUpdate.pushTokens` remain; the
  types `LiveUpdateToken` and `LiveUpdateTokenType` are now part of this
  package (`live_updates_fcm` uses them).
- **Behavior change:** Android 16+ (Live Update and ongoing modes): the
  text of the steps, the journey, the metrics and a paused timer follows
  the body and the caption in the notification text, on the line below
  the title, as iOS shows them below the body. Before, it was the sub text,
  which Android shows above the body (in the header), where it was cut
  off. Expanded, the text now wraps (to fewer lines with a progress bar),
  also once a bar made from a countdown is gone after the end. With
  Android 17 `MetricStyle`, which shows no notification text, it stays the
  sub text. In every mode, paused timer and stopwatch metrics now show
  their time in the text as well.
- New `AndroidLiveUpdateOptions.separator` (`androidSeparator` in remote
  payloads): what Android puts between the parts of the notification text,
  `" · "` by default. `check()` reports one it cannot use (empty, or longer
  than 10 UTF-16 code units) as `LiveUpdateIssueCode.invalidSeparator`.
- Android custom layouts fill views for metrics
  (`live_update_metric_0_label` to `live_update_metric_2_value`), steps
  (`live_update_step_current`, `live_update_step_position`) and the journey
  (`live_update_journey_from`, `_to`, `_from_detail`, `_to_detail`), each
  text cut to 80 characters as in the notification text.
- A custom layout with the default `AndroidLiveUpdateMode.liveUpdate` no
  longer logs a warning, and `check()` no longer reports it: a custom
  layout is an ongoing notification in every mode.
  `LiveUpdateIssueCode.customLayoutNotPromoted` is deprecated and will be
  removed in 0.9.0.
- **Behavior change (iOS pushes):** a push whose `content-state` has no
  `tintArgb` takes the accent color from `colorArgb`, the shared color
  that Android reads, once `dart run live_updates:create ios` updated the
  widget files. A server that sends `colorArgb` for Android alone (also
  from the `toJson()` of 0.7.x) now colors iOS too; send
  `"tintArgb": null` to keep the default accent. `toJson()` now does so
  with a color for Android alone.
- iOS: the button intents build in a Runner that uses the Swift 6 language
  mode (`static let` instead of `static var`), and they observe the end of
  the background action handler's run before handing the press over, so a
  run that ends right away cannot leave the button's intent waiting the
  full 30 seconds. Run `dart run live_updates:create ios`
  again to update `LiveUpdatesActionIntent.swift`.
- iOS: a new layout file has a `switch state.layout` in every Dynamic
  Island region, so a layout of your own can replace any region; older
  files keep working. `doc/ios-building-blocks.md` lists the building
  blocks and helpers a layout file can rely on; the others say "Internal:"
  in their doc comment.
- **Upgrade note (iOS):** layout version 3. Taps on updates without a
  `route` reach `onTap` once the layout file passes the activity id to the
  tap URL (both `.widgetURL` lines; see "Upgrading the layout file" in
  `doc/ios-setup.md`). Until then, also while one line still passes the older URL,
  such taps are not reported, and `diagnose()` warns about it; taps on
  updates with a route keep working, with the id and key of the update that
  shows that route (when several show the same route, possibly another of
  them than the one tapped). Run `dart run live_updates:create ios` again
  after updating (the generated widget files changed; they also show
  paused timers and the progress bar of a countdown with a start).
- iOS: the generated widget sizes the timer in the compact Dynamic Island to
  its digits, with room for the hours a stopwatch can reach, so long times
  are no longer cut, and a stopwatch counts in digits there (new
  `LiveUpdatesTimerText(digits:)`) instead of shortened words. Where iOS 27
  makes the island narrow (such as in landscape), the timer gives way to the
  progress ring, or to nothing without a progress. The expanded island
  leaves more room for the stepper and journey layouts next to two buttons
  and keeps the stepper and journey rows clear of its corners. VoiceOver
  reads each metric with its label, the stepper as "Step 2 of 4" with the
  stage, the journey as one element and the island icon as the title, and
  skips the Lock Screen thumbnail. While the system hides the private
  content, it reads none of them, nor the progress bar. Run
  `dart run live_updates:create ios` again to update the widget files.
- **Behavior change (iOS):** the minimal Dynamic Island, which has no room
  for the digits, shows the progress ring for `IosIslandContent.timer`, or
  the icon without a progress, instead of a narrow timer. Run
  `dart run live_updates:create ios` again to update the widget files.
- Android: the notification text no longer repeats a paused
  `LiveUpdateTimer` when a paused metric shows the same time. On Android
  17, an update that ends after the app's process restarted keeps its
  metrics when none of them runs.
- **Behavior change (Android 15 and earlier, and classic mode):** the
  collapsed notification shows the body, the caption and the text made from
  the steps, journey and metrics on one line, joined by
  `AndroidLiveUpdateOptions.separator`, as Android 16+ does; before, it
  showed only the first of them. Expanded, each stays on a line of its own.
  With a progress bar, Android 12 and later show the bar instead of that
  line until the notification is expanded (see
  [Platform guidelines and limits](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/platform-limits.md#android-limits)).
- `LiveUpdatesPlatform` (for implementers of the platform interface):
  `actions` and `takeQueuedActions` use `LiveUpdateActionEvent`, `taps` is
  a `Stream<LiveUpdateTap>`, `pushTokens(id)` and `pushToStartTokens` are
  replaced by `tokens`, and there are new `startedIds`, `launchTap`,
  `remove`, `takeQueuedAction` and `queuedActionHandled` members (with
  defaults; the background handler takes presses one at a time). `start`, `startOrUpdate` and
  `schedule` take a `LiveUpdatePush`, `startOrUpdate` returns
  `Future<String?>`, and `endAll` takes `forgetDismissed`. The interface
  may change in minor releases; `FakeLiveUpdates` is the stable way to
  test. `FakeLiveUpdates.simulateTap` takes the id of a shown update, and
  `simulateLaunchTap` sets the launch tap. `FakeLiveUpdate.push` and
  `FakeScheduledLiveUpdate.push` replace `pushUpdates` and `iosChannelId`;
  recorded calls have a `push` argument, and `endAll` records
  `forgetDismissed` (the recorded calls are listed in `doc/testing.md`).
  `schedule` with `LiveUpdatePush.channel` throws `unsupported`, as the
  plugin does.
- **Docs:** the README is shorter: requirements, setup, a quick start,
  `diagnose()` and a guide to the new `doc/` files, which hold the rest:
  iOS and Android setup, using live updates, layouts, custom layouts,
  previews and checks, remote updates, platform guidelines and limits.
  New guides: `doc/stability.md` (what stays stable, from 1.0.0 semantic
  versioning), `doc/push-format.md` (every key and value of a push, with
  units, defaults and the first version that reads it), `doc/migrating.md`
  (from Live Activity code of your own) and `doc/recipes.md`. Messages of
  `create ios`, `diagnose()` and the Android log point to these files.
- Android custom layouts (`AndroidCustomLayout`,
  `AndroidLiveUpdateOptions.customLayout`), `criticalMetric` and the
  semantic styles (`LiveUpdateSemanticStyle` and the `semanticStyle`
  options) are marked `@experimental`: they may change in a minor version.
  **Upgrade note:** the analyzer reports their use with the
  `experimental_member_use` warning, which fails `flutter analyze`; add
  `// ignore: experimental_member_use` or turn the warning off
  (`doc/upgrading.md`).
- The example app's Samples screen has recipes (delivery, ride, cooking
  timer, parking, workout, match score, train trip), each built from the
  built-in layouts; their code is in `example/lib/recipes/`. The example
  shows push tokens in debug builds only. Its accent color reads at 4.5:1
  on black and on white, its custom layout keeps each text on one line,
  and its main screen scrolls with the largest text sizes.
- **Docs:** contrast guidance for accent colors (`doc/layouts.md`), and
  for Android custom layouts the text size, line limits and the memory
  that pictures take (`doc/custom-layouts.md`).

## 0.7.6

- `LiveUpdates.remove(key)` removes the live updates with a key at once,
  running or ended and still shown (as `end(dismissAfter: Duration.zero)`
  does), and cancels the schedule with that key first, so one that starts
  meanwhile is removed too (`includeScheduled: false` keeps the schedule).
  It does not forget a key the user dismissed.
- `LiveUpdates.find(key, includeEnded: true)` and
  `LiveUpdates.active(includeEnded: true)` also return live updates that
  ended and are still shown, so an app can remove them with
  `end(dismissAfter: Duration.zero)`. On iOS the system ends a Live
  Activity after eight hours and keeps it on the Lock Screen for up to four
  more; `find` and `active` did not return it, so only `endAll` could remove
  it. Without `includeEnded` they return running updates only, as before.
  `LiveUpdatesPlatform` has two new methods for this
  (`idForKeyIncludingEnded` and `activeIdsIncludingEnded`), which default
  to `idForKey` and `activeIds`; `FakeLiveUpdates` implements them.
- Android: an ended notification keeps its key, as an ended iOS activity
  does, so `LiveUpdate.key` of an ended update from
  `active(includeEnded: true)` is no longer `null`.

## 0.7.5

- `IosLiveUpdateOptions.buttonBorderColor` and `buttonBorderWidth`: a border
  along the edge of the buttons in the built-in layouts, on the Lock Screen
  and in the expanded Dynamic Island (1 point by default, 0.5 to 4). Bordered
  buttons are capsules, as iOS 26 and later draws these buttons anyway. With a
  fully transparent `buttonBackgroundColor` the buttons show only the border,
  with text in the border color (the accent without a border) unless
  `buttonForegroundColor` is set; such a fill counts as none while the
  Always-On display dims the Lock Screen, where the buttons then take the
  system style. Without a border color the buttons look as before. Pushes
  accept the same keys (`buttonBorderArgb`, an ARGB integer, and
  `buttonBorderWidth`). Android ignores them: the system draws notification
  buttons. The approximate Flutter previews draw the border.
- iOS: `dart run live_updates:create ios` sets `OTHER_LDFLAGS` and
  `OTHER_SWIFT_FLAGS` of the widget extension to an empty value. With
  CocoaPods, Runner's `.xcconfig` (the widget's base configuration)
  includes the settings of the app's pods, so the widget inherited them.
  With static frameworks (`use_frameworks! :linkage => :static`) the
  linker flags (`-ObjC` and a `-framework` for each plugin) put the plugins
  and Flutter into the widget, and in some setups its link failed. The
  Swift flags are emptied too: they refer to module maps of the pods, and
  without the linker flags Xcode no longer builds the pods before the
  widget, so with static libraries (no `use_frameworks!`) the widget would
  fail to compile. A value the widget target already has is kept (with a
  hint when it still inherits the pods' settings). Nothing is set when the
  `Podfile` has a target for the widget or the widget's code imports a
  module that is not in the iOS SDK. Manual setup in the README has a new
  step 8.
- iOS: the standard row on the Lock Screen (the standard layout, and the
  `publicContent` and `endedContent` views of every layout) now keeps its
  image and texts at the leading edge. Before, it showed in the middle of
  the card when its texts were short and it had no progress bar and
  nothing next to the title (`lockScreenTrailing`, by default the timer),
  as ended content often has. The timer, metrics, stepper and journey
  layouts look as before while their data is shown. A layout of your own
  that shows `LiveUpdatesStandardRow` or `LiveUpdatesPublicLockScreen`
  next to other views (as in an `HStack`) now gives it all the width
  they leave.
- iOS: on iOS 26 and later, everything on the leading side of the
  expanded Dynamic Island (every `expandedLeading` choice and the default
  icon) now keeps clear of the island's rounded corner, like the trailing
  side. Before, only a timer there did.
- iOS: when `expandedLeading` or `expandedTrailing` shows the progress
  ring, the bottom of the expanded Dynamic Island leaves out the progress
  bar, as it already left out a body or caption shown on either side.
  Without these choices, the percentage and the progress bar show as
  before.
- iOS: `bodyMaxLines`, when set, now also limits the body in the expanded
  Dynamic Island. Unset, the island shows the body as before, except that
  a caption moved to the side (`expandedLeading` or `expandedTrailing`)
  no longer keeps the body to two lines.
- iOS: in the expanded Dynamic Island, the body and the caption are now
  2 points apart, as on the Lock Screen (before, 6 points).
- iOS: the icon on the leading side of the expanded Dynamic Island is now
  40 points (before, 36), the size of the Lock Screen thumbnail and of
  the stored icon images. This and the corner inset above need a layout
  file of layout version 2 (generated from 0.5.7 on, or updated as
  "Upgrading the layout file" in the README shows); an older one keeps
  its own 36-point icon without the inset.
- Android 16 and later (Live Update and ongoing modes): the `caption` now
  follows the body on the same line ("On the way · 2 items, paid"), as it
  comes after the body on iOS. Before, it was the sub text, which Android
  shows above the body (in the header or on a line of its own). A long
  body can cut it off in the collapsed notification. The text made from
  steps, the journey and metrics stays the sub text.
- Android 17 with `MetricStyle`: a `caption` without a body (and the text
  made from steps and the journey) is now the sub text, in the header
  line. Before, it was only the notification text, which `MetricStyle`
  does not show.
- The preview shows the Android sub text in the header line, above the
  notification text as on Android 16 and 17, and a long one no longer
  hides the time there. Before, with a progress bar or metrics, it showed
  it as a line of its own below the notification text.
- **Upgrade note:** run `dart run live_updates:create ios` again after
  updating to fix a widget created earlier and to get the new generated
  widget files (`diagnose()` warns until then). Apps that build now keep
  working without running it again.

## 0.7.4

- iOS: colors in pushes (`tintArgb`, `backgroundArgb`, `foregroundArgb`,
  `buttonBackgroundArgb`, `buttonForegroundArgb`) may now be signed 32-bit
  integers, as Android and Java write colors (`-65536` for opaque red).
  Before, the widget ignored them. A color of the wrong type is now left
  out like the layout options, instead of making the content fail to
  decode.
- iOS: the other content keys in pushes are lenient too. Only `title` (a
  string) is still required; a value of the wrong type (such as a number
  for `body`, or an `extra` value that is not a string) is now left out
  instead of rejecting the whole update, and one bad action no longer
  drops the others. The action flags `opensApp` and `requiresUnlock`
  read like on Android: `"true"` as text counts, any other value that is
  not a boolean is `false`.
- iOS 26 and later: the content of the trailing region of the expanded
  Dynamic Island (the timer, the progress percentage or the
  `expandedTrailing` choice) and a timer in the leading region
  (`expandedLeading: IosIslandContent.timer`) keep clear of the island's
  rounded corners, which cut off the top of a timer's last or first digit.
  Earlier iOS versions look as before.
- **Upgrade note:** the generated iOS widget files changed. Run
  `dart run live_updates:create ios` again after updating to get this
  (`diagnose()` warns until then); apps keep working without it. Until
  then the widget still rejects content with a value of the wrong type
  while the app reads it, so the card can keep showing the previous
  content, and a tap on it may be ignored.

## 0.7.3

- iOS: the button colors (`IosLiveUpdateOptions.buttonBackgroundColor` and
  `buttonForegroundColor`) now stay while the Always-On display dims the
  Lock Screen. Before, the buttons went back to the system colors there.
  Without a `buttonBackgroundColor`, `buttonForegroundColor` still gives
  way, like the other colors (`color`, `backgroundColor`,
  `foregroundColor`), so that the text keeps its contrast on the dimmed
  card.
- **Upgrade note:** the generated iOS widget files changed. Run
  `dart run live_updates:create ios` again after updating to get this
  (`diagnose()` warns until then); apps keep working without it.

## 0.7.2

- `IosLiveUpdateOptions.buttonBackgroundColor` and `buttonForegroundColor`:
  the fill and the text color (also of SF Symbols) of the buttons in the
  built-in layouts, on the Lock Screen and in the expanded Dynamic Island.
  With a background alone the text is white; without them the buttons look
  as before (the light fill of the accent). Pushes accept the same keys
  (`buttonBackgroundArgb` / `buttonForegroundArgb`, ARGB integers). Android
  ignores them: the system picks the colors of notification buttons, and a
  Live Update cannot be colorized. The approximate Flutter previews draw
  them.
- **Upgrade note:** the generated iOS widget files changed. Apps keep
  working without changes; to use the button colors on iOS, run
  `dart run live_updates:create ios` again after updating (`diagnose()`
  warns until then). Your layout file needs no change.

## 0.7.1

- Android: when the user swipes a live update away just before the app ends
  it (`LiveUpdate.end` or a remote `end`), the ended notification (also one
  with final content) is removed as soon as the system reports the swipe,
  usually a moment later. `LiveUpdate.states` keeps `ended` and does not
  report `dismissed`. Before, if the app had posted the live update a moment
  earlier (for example with an update every second), the end could bring it
  back as an ended notification, which stayed for the `dismissAfter` time
  (four hours by default). The ended notification still stays if the app's
  process restarts before the swipe is reported, or if the swipe is reported
  less than two seconds before the system would remove the live update on
  its own, or later (for example with `timeoutAfter`, or `endAt` with
  `removeAtEnd`), as it then counts as that removal.
- Android: starting, updating and ending live updates, `endAll`,
  schedules and swipes now take effect one after another when they happen
  at the same moment (for example a remote payload handled in a background
  isolate while the app calls `LiveUpdates.endAll()`). Before, they could
  interleave: a live update started during `endAll` could stay shown with
  its swipe ignored, a remote `start` at the moment of a swipe could be
  removed and its key hidden, an update that set a later `endAt` just as
  the earlier one came could show the earlier `endedContent`, and setting
  the alarms again (for example at launch, after a reboot or a time
  change) just as a schedule moved could make it come due at its previous
  time.

## 0.7.0

- **Behavior change (Android):** after `LiveUpdates.endAll()`,
  `startOrUpdate` shows a key again even if the user had swiped its live
  update away, as on iOS. Before, such a key stayed hidden on Android until
  `LiveUpdate.end` or a remote `end` or `start`. If your app calls `endAll`
  at every launch and then starts keys again, see
  [doc/upgrading.md](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/upgrading.md)
  to keep swiped-away updates hidden.
- **Behavior change (Android):** `endAll()` and a remote `end` now also
  report `ended` on `LiveUpdate.states` for a live update that is no longer
  on screen (for example because the user turned off the app's
  notifications), as `LiveUpdate.end` already did. This covers live updates
  started or updated since the app's process last started.
- Android: a swipe that the system reports late no longer hides a key that
  the app has ended (`LiveUpdate.end`, `endAll`) or that a remote `start`
  has shown again since (for live updates shown or updated by this
  version).
- Android: when the user swipes a live update away just as the app updates
  it, the swipe wins, as on iOS: the update is removed and reported
  `dismissed`. Before, the new content stayed shown after the swipe while
  later updates failed.
- New `package:live_updates/testing.dart` with `FakeLiveUpdates`, an
  in-memory backend for unit and widget tests. It records the calls made
  through `LiveUpdates`, keeps live updates and schedules by the rules both
  platforms share (Android's where they differ), and simulates taps (also
  one made before the app listens), button presses, state changes, remote
  starts, due schedules, push tokens and failures. See
  [doc/testing.md](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/testing.md).
- New `package:live_updates/preview.dart` with `LiveUpdatePreview` and
  `LiveUpdatePreviewGallery`: approximate, Flutter-drawn previews of
  content on the iOS Lock Screen, in the Dynamic Island (compact, minimal,
  expanded), as an Android notification (collapsed, expanded) and as the
  Android status bar chip, with the plugin's rules for what each one shows.
  They are labeled as approximate unless `showDisclaimer` is `false`; the
  device remains the reference.
- `LiveUpdateContent.imageShape`: `LiveUpdateImageShape.circle` cuts the
  picture to a circle, as for a profile photo: on iOS the image and picture
  icons in the Dynamic Island and the Lock Screen thumbnail (SF Symbols, and
  asset catalog images that are symbols or render as template, keep their
  shape), on Android the large icon. It also applies to the ended content
  (its image, and on iOS its icon). Pushes accept the same key
  (`"imageShape": "circle"`).
- **Upgrade note:** the generated iOS widget files changed. Apps keep
  working without changes; to use `imageShape` on iOS, run
  `dart run live_updates:create ios` again after updating (`diagnose()`
  warns until then). Your layout file needs no change.
- Example app: a sample with a picture in a circle, and a Preview button on
  the Samples screen that opens the approximate preview of each sample.
- What to change: see
  [doc/upgrading.md](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/upgrading.md).

## 0.6.0

- **Breaking (Android):** the Java and Kotlin package of the plugin moves
  from `com.ttechapp.live_updates` to `com.t_tech_app.live_updates`, after
  the t-tech-app.com domain. Apps need no change (Flutter generates the
  plugin registration), but keep rules or code that name the old package,
  such as `LiveUpdatesBridge.EXTRA_ROUTE`, need the new name. Live updates
  shown while the app is updated keep their content, but their buttons and
  swipe-to-dismiss tracking work again only once the app updates or
  replaces them. Scheduled live updates are set again after the update.
- Android: the default icon meta-data is now
  `com.t_tech_app.live_updates.default_icon`. The former name is still read,
  and `LiveUpdates.diagnose()` warns about it.
- Android: data the plugin keeps (scheduled live updates, dismissed keys,
  queued button presses) that an app backup restored on another device is
  dropped before first use. Before, scheduled live updates of the old device
  appeared on the new one (at once when their time had passed), and keys
  dismissed there stayed hidden.
- iOS: what the plugin keeps (queued button presses, scheduled live updates,
  the activities the app ended, the background handler) moves from the app's
  settings storage to files in a folder marked to be excluded from backups,
  so that presses made on one device do not run on a device restored from
  its backup (the mark is guidance to iOS, not a guarantee). The privacy
  manifest no longer declares the use of that storage. Nothing is carried
  over from earlier versions: presses still queued when the app updates are
  not run, the background handler applies again once the app has registered
  it at its next launch, and a live update scheduled before the update (iOS
  26) still starts on time but is not listed by `scheduled()` and, when it
  starts, does not replace a live update with the same key. Likewise,
  `startOrUpdate` does not bring back a key whose live update the app ended
  before the update while the system still lists it as dismissed.
- Example app: the Android application ID is
  `com.t_tech_app.live_updates_example` and the iOS bundle ID
  `com.t-tech-app.liveUpdatesExample` (App Group
  `group.com.t-tech-app.liveUpdatesExample`).
- What to change: see
  [doc/upgrading.md](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/upgrading.md).

## 0.5.7

- `IosLiveUpdateOptions.expandedLeading`: what the leading side of the
  expanded Dynamic Island shows (default: the icon), with the same choices
  and rules as `expandedTrailing`. Pushes accept the same key. `check()`
  reports a choice whose data is missing and `IosIslandContent.title`.
- **Upgrade note:** `expandedLeading` needs layout version 2 of the layout
  file (`LiveUpdatesExpandedLeading` in the expanded leading region), which
  `create ios` writes for new apps but keeps as it is in existing ones.
  Apps keep working without changes; to use the option, replace one line
  of the layout file as "Upgrading the layout file" in the README shows.
- `create ios` records the layout file's version in the widget's Info.plist
  (`LiveUpdatesLayoutVersion`), and `LiveUpdates.diagnose()` warns when it
  is older than the plugin needs. New layout files also state it in a
  `// live_updates layout version:` comment. The widget template version is now 2:
  run `dart run live_updates:create ios` again after updating.
- The example app's secondary row sample shows the timer on the leading
  side of the expanded Dynamic Island.

## 0.5.6

- `check()` reports an `IosLiveUpdateOptions.lockScreenTrailing` choice
  that the layout shown does not use (the timer, metrics, stepper and
  journey layouts), as `LiveUpdateIssueCode.islandContentMissing` (info).
- Docs: the `publicContent` and `endedContent` views show the standard
  row, and with it the `lockScreenTrailing` choice, whatever the layout.

## 0.5.5

- `LiveUpdateContent.caption`: one more short line, such as an order
  number. iOS shows it below the body in the built-in layouts (and
  `IosIslandContent.caption` in a small area); Android uses it as the text
  when there is no body, else as the sub text on Android 16+ or another line
  of the expanded notification. Custom Android layouts show it in
  `live_update_caption`. Not shown with `publicContent` or `endedContent`.
- iOS layout options for the generated widget: `secondaryRow`
  (`IosLiveUpdateRow.metrics`, `stepper` or `journey` below the standard or
  timer layout), `expandedTrailing` (trailing side of the expanded Dynamic
  Island), `lockScreenTrailing` (next to the title in the standard layout),
  `showThumbnail` and `bodyMaxLines`. All optional; unset, the layouts are
  unchanged. Pushes accept the same keys.
- `check()` reports a `secondaryRow` that is not shown
  (`LiveUpdateIssueCode.secondaryRowNotShown`) and checks the new small-area
  choices; the iOS size estimate counts the new keys.
- `create ios` records the version of the widget files
  (`LiveUpdatesTemplateVersion` in the widget's Info.plist), and
  `LiveUpdates.diagnose()` warns when the widget files are older than the
  plugin. Run `dart run live_updates:create ios` again after updating to
  use the new options.
- The widget's state helpers (`liveUpdatesLayout`, `liveUpdatesPublicState`,
  `liveUpdatesShown(isStale:)`, ...) moved from `LiveUpdatesViews.swift` to
  `LiveUpdatesAttributes.swift`; both files are replaced by `create ios`.
- Xcode previews and the example app have a sample with a caption and a
  secondary row.

## 0.5.4

- `LiveUpdateContent.check()`: checks content without a device and returns
  `LiveUpdateIssue`s (a stable `LiveUpdateIssueCode`, the platforms, a
  `LiveUpdateIssueSeverity` and a message), such as an iOS layout whose data
  is missing, more metrics or buttons than are shown, an empty title that
  Android does not promote, `endedContent` that is never shown or content
  that likely exceeds ActivityKit's 4 KB limit. `check(remote: true)` also
  reports what a push or remote payload cannot carry; `startedAt` and `key`
  refine the Android duration and iOS size checks. For unit tests.
- `LiveUpdates.diagnose()`: checks in one call why live updates may not
  appear and returns `LiveUpdateDiagnostics`, one `LiveUpdateDiagnosticItem`
  per check with a status (`ok`, `warning`, `problem`, `notApplicable`) and a
  hint; its `toString()` is a readable report. iOS: the iOS version and
  feature minimums, the widget extension, `NSSupportsLiveActivities`,
  whether Live Activities are allowed, the App Group and the tap URL scheme.
  Android: the Android version, notifications, the channel, promoted
  notifications, exact alarms and the default icon meta-data. Other
  platforms report that live updates do nothing there.
- `create ios`: the layout file ends with Xcode previews of the Lock Screen
  and the Dynamic Island (iOS 17 canvas; the widget still supports iOS
  16.2), and `LiveUpdatesViews.swift` has sample content for each built-in
  layout (debug builds only). A layout file you already have is kept: see
  "Xcode previews" in the README to add the previews by hand. The Debug
  configurations of the widget extension are built unoptimized with `DEBUG`
  (`SWIFT_OPTIMIZATION_LEVEL`, `SWIFT_ACTIVE_COMPILATION_CONDITIONS`,
  `ENABLE_PREVIEWS`), as previews need; running `create ios` again adds
  them to an existing extension where a configuration does not set or
  inherit them (from its `.xcconfig` file or the project), and prints what it
  added and why.
- `create android`: the generated layouts have sample content in `tools:`
  attributes for Android Studio's layout preview (removed from the app by
  the build).
- Docs: "Previewing and troubleshooting". The example app has a Samples
  screen to show, update and end a sample of each layout on a simulator or
  emulator, with the `check()` and `diagnose()` results.

## 0.5.3

- Docs: "Scheduling" explains how to schedule several live updates (one
  key each). On iOS, scheduled activities count toward the limit on Live
  Activities; `schedule` documents that it can throw with `limitReached`.
- iOS: when `schedule` or `reschedule` replaces a schedule with the same key
  for a time in the future and the limit on Live Activities is reached, the
  earlier schedule is cancelled and the request tried again. If that also
  fails, the error is thrown and the earlier schedule restored if the limit
  allows.
- Android: `reschedule` without new content also keeps the `extraImages`
  files of the scheduled content, so they are not cleaned up before it is
  shown.
- Android: `cancelAllScheduled` saves the change once instead of once per
  schedule.
- `ScheduledLiveUpdate.at` is in local time with millisecond precision, so
  the handle from `schedule` or `reschedule` equals the one from
  `findScheduled` and `scheduled()`.
- `scheduled()` lists updates due at the same time by key.

## 0.5.2

- `LiveUpdates.openSettings()`: opens the screen where the user turns live
  updates back on (the app's page in Settings on iOS, the app's
  notification settings on Android 8.0+, its app details below) and
  returns whether it was opened.
- `LiveUpdateException.reason` (`LiveUpdateFailure`): why a call failed.
  `disabled`: Live Activities turned off on iOS, notifications for the app
  or its channel turned off on Android. iOS also reports `limitReached`,
  `notInForeground` and `unsupported` (the device or iOS version does not
  support the call). Anything else is `other`. Existing code is
  unaffected: the constructor keeps its positional message, the reason
  defaults to `other`, and messages are unchanged.
- `dart run live_updates:create ios` now sets `NSSupportsLiveActivities`
  to YES when the Runner `Info.plist` has it set to NO (it was left as it
  was).
- Docs: a "Permissions and settings" section lists what the user can allow
  or turn off (notifications, Live Activities, the notification channel,
  Live Update promotion, exact alarms, frequent updates), how to check and
  ask, and what happens when it is off. `requestPermission` documents when
  it returns `false` without a prompt. The README now lists Xcode 26 as a
  requirement, two more manual iOS setup steps (build phase order, widget
  version numbers) and the `RECEIVE_BOOT_COMPLETED` permission the plugin
  declares, with how to remove it.
- Example: asks for the permission before starting, logs
  `canPostPromotedNotifications()`, and has an "Open settings" button.

## 0.5.1

- Docs: README reorganized. Screenshots come first, shared usage comes
  before the platform-specific options, both custom layouts are described
  under one "Custom layouts" section, and the upgrade notes for each version
  moved to
  [doc/upgrading.md](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/upgrading.md).
  Corrected two details: Android removes a notification at a countdown's end
  on Android 8.0 and later, and a push replaces the whole content, so
  pictures from `extraImages` disappear.

## 0.5.0

- **Breaking:** `dart run live_updates:create_widget` is replaced by
  `dart run live_updates:create ios`, with the same options and behavior
  (your edited files are kept). `dart run live_updates:create android`
  generates Android notification layouts, and `dart run live_updates:create`
  without a platform generates both. See [doc/upgrading.md](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/upgrading.md).
- Android: custom notification layouts. `AndroidLiveUpdateOptions.customLayout`
  (`AndroidCustomLayout('live_update_custom', expanded: ...)`) shows the
  notification with XML layouts of the app, inside the system's notification
  frame (`DecoratedCustomViewStyle`). The plugin fills views by id:
  `live_update_title`, `live_update_body`, `live_update_progress`,
  `live_update_timer`, `live_update_image`, `live_update_extra_<key>` and
  `live_update_extra_image_<key>`. Ended and stale updates show the final or
  ended content in the same layout without progress and timer; the lock
  screen public version keeps the system template. Android never promotes a
  notification with custom views to a Live Update, so it is shown as an
  ongoing notification. A layout that cannot be found shows the system
  template with a warning in the log. Remote payloads select layouts with
  `androidLayout` and `androidExpandedLayout` (only layouts whose name
  starts with `live_update_`). `dart run live_updates:create android`
  writes a pair of layouts to start from and a keep file for release
  builds.
- `LiveUpdateContent.extra` and `LiveUpdateContent.extraImages`: values and
  pictures for layouts of your own on both platforms (a customized iOS
  widget and Android custom layouts). `IosLiveUpdateOptions.extra` and
  `extraImages` are deprecated but still honored on iOS (merged in; the iOS
  values win for the same key). Android stores `extraImages` only for
  content with a custom layout. The keys in the iOS content state and push
  payloads are unchanged; `extra` is now sent only when it has values.
- The empty-title warning is not shown for custom layouts, which are never
  promoted.
- iOS: `LiveUpdatesImages.url` also refuses names starting with `.`, as
  Android does.
- Android: the large icon is decoded at most 512 pixels in size.

## 0.4.1

- Lower minimum dependency versions so the package fits more apps:
  `crypto` 3.0.6 (was 3.0.8) and `ffi` 2.1.3 (was 2.2.0).
- Docs: Upgrading in the README notes that without `LiveUpdatesWidget` =
  YES in the widget's `Info.plist`, `isSupported()` can return `true` on
  iOS 16.2 to 17.1 while the Live Activity extension still targets 17.2 (if
  another widget extension of the app supports that iOS). Run
  `create_widget` again to add the key.

## 0.4.0

- **Breaking (Android):** an ended live update stays visible for up to four
  hours by default, like iOS keeps an ended Live Activity on the Lock
  Screen. `LiveUpdate.end()` without `finalContent` keeps the content shown
  last as a regular notification (no longer ongoing or promoted, without
  buttons) instead of removing it at once, and `dismissAfter: null` (or a
  remote `end` without `live_updates_dismiss_after`) means four hours
  instead of until the user dismisses it. `dismissAfter` is capped at four
  hours. Pass `Duration.zero` to remove it at once. Running timers and
  timer or stopwatch metrics are left out of the ended notification, also
  from `finalContent`. `endAll()` removes ended notifications too. See
  [doc/upgrading.md](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/upgrading.md).
- iOS: `startOrUpdate` with the key of an activity that ended but is still
  on the Lock Screen now starts a new activity (and removes the ended one),
  as on Android. Before, it did nothing for up to four hours after `end`.
  Only an activity the user dismissed still keeps the key from starting.
  Like `start`, it can then throw when iOS refuses a new activity (for
  example while the app is in the background). A scheduled activity that
  starts also removes an ended one with its key.
- iOS: what stays on the Lock Screen after `LiveUpdate.end` (the final
  content, or the content shown last) has no buttons, timer or timer and
  stopwatch metrics, as on Android, so buttons of an ended activity no
  longer run actions and stopwatches stop counting. An `endedContent` that
  `endAt` has not shown yet no longer appears on it (one already shown
  stays), as on Android. An activity that already ended, for example by a
  push, keeps what it shows.
- **Breaking (Android):** `start`, `startOrUpdate` and `update` throw a
  `LiveUpdateException` while notifications are turned off for the app or
  for its channel (or its channel group), as iOS does with Live Activities
  turned off. Before, they returned as if the update were shown (`start`
  even reported `started`). `schedule` and `reschedule` throw too for a time
  that has passed (they show the update now). Scheduled updates whose time
  comes while notifications are off are still dropped without an error.
- **Breaking (Android remote payloads):** an `alert` object in
  `live_updates_content` now alerts (sound and vibration), so one content
  alerts on both platforms. Send `"androidAlert": false` to keep such an
  update silent.
- `LiveUpdateContent.alert` (`LiveUpdateAlert`): one alert for both
  platforms, mapped to the iOS alert (the content's title and body, or its
  public text, unless set) and to Android's alert. The platform options
  still work and the iOS one takes precedence. `copyWith` does not carry it
  over.
- iOS: the default alert of a scheduled start uses the public text when
  the content has one.
- Docs: `stale` is reported on both platforms (since 0.3.0), and `ended`
  also after Android's `maxDuration` and `removeAtEnd`.
- **Breaking (Android):** a notification with a countdown
  (`LiveUpdateTimer.countdown`) is removed when the countdown ends, exactly
  and even if the app is not running, instead of counting below zero (iOS
  stops at zero); the update reports `ended`. The timer of a countdown that
  is already over is left out. `AndroidLiveUpdateOptions.removeAtCountdownEnd: false`
  (remote: `"removeAtCountdownEnd": false`) keeps the notification.
- `LiveUpdate.state()` and `LiveUpdates.stateOf(key)`: the current state
  (`active`, `stale`, `ended` while still shown, `dismissed`) without
  waiting for `states`, for example to set up the UI after a restart.
  `stateOf` also reports updates that have ended. Android keeps reporting
  `dismissed` until the app ends the update; iOS while it lists the
  activity.
- Live Activities on iOS 16.2 and later (was 17.2): everything works
  except buttons (iOS 17.0; none are shown before) and push-to-start (iOS
  17.2). For an existing widget extension, run `create_widget` again (it
  adds `LiveUpdatesWidget` = YES to the widget's Info.plist and says when the
  deployment target is higher; with `--no-xcode` check it yourself), then
  lower its deployment target to 16.2 in Xcode. Until the extension supports
  the device's iOS, `isSupported()` stays `false` there.
- `IosLiveUpdateOptions.extraImages`: more pictures for custom iOS layouts,
  stored like `image` and read in the widget with
  `LiveUpdatesImages.url(context.state.extraImages["key"])`. Run
  `create_widget` again.

## 0.3.0

- **Breaking (Android):** live updates are removed 8 hours after they
  started by default, like iOS ends Live Activities after at most 8 hours.
  `AndroidLiveUpdateOptions.maxDuration` sets the limit (`null` for none);
  later updates do not reset it. Remote payloads take `maxDurationMillis`
  (missing: 8 hours, `0`: no limit). See [doc/upgrading.md](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/upgrading.md).
- Scheduled live updates: `LiveUpdates.schedule(key, content, at:)` shows the
  content at that time as `startOrUpdate` would, even if the app is not
  running, and returns a `ScheduledLiveUpdate` (`reschedule`, `cancel`).
  `LiveUpdates.scheduled()`, `findScheduled(key)`, `cancelScheduled(key)`,
  `cancelAllScheduled()` and `canSchedule()`. `startOrUpdate` keeps a
  schedule with the same key. `endAll()` now also cancels schedules (there
  were none before, so existing calls behave as before);
  `endAll(includeScheduled: false)` ends only running updates.
  - iOS 26 and later: a Live Activity requested with a start date, which the
    system starts and announces with an alert (`IosLiveUpdateOptions.alert`,
    or the title and body). `schedule` throws a `LiveUpdateException` before
    iOS 26 and in the background. When it starts while an update with the
    key runs, the plugin ends the older one once the app runs.
  - Android: an alarm per key, kept across reboots, app updates, clock and
    time zone changes and force stops (set again at the next app start).
    Exact with `SCHEDULE_EXACT_ALARM`, which apps declare themselves
    (`canScheduleExactly()`, `openExactAlarmSettings()`); otherwise within
    `AndroidScheduleOptions.window` (default 10 minutes). The plugin adds
    `RECEIVE_BOOT_COMPLETED` to the manifest.
- `LiveUpdateContent.endAt` and `endedContent` (`LiveUpdateEndedContent`
  with `title`, `body`, `icon` and `image`): from `endAt` on the update
  reports `stale` and shows the ended content, even if the app is not
  running; without it nothing visible changes. It keeps running until it is
  ended or reaches its time limit; new content makes it active again.
  - iOS: `endAt` is the stale date unless `IosLiveUpdateOptions.staleDate` is
    set. The building blocks switch with
    `context.state.liveUpdatesShown(isStale:)` in the layout file: run
    `create_widget` again, and update a layout file generated before (it is
    not overwritten; see [doc/upgrading.md](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/upgrading.md)).
  - Android: an alarm swaps the notification for the ended content (a regular
    notification, no longer ongoing or promoted) and reports `stale`, as on
    iOS.
    `AndroidLiveUpdateOptions.removeAtEnd` removes it at `endAt` instead.
- `onStarted` reports scheduled updates when they start, not when they are
  scheduled, and reports each activity once.
- Images of scheduled content are kept until it is shown.
- Docs: the README lists scheduling and `endAt` in the feature list and the
  platform table, and says the exact alarm default applies to apps that
  target Android 13 or higher.
- Docs: on iOS, a schedule made before the user turns off Live Activities
  for the app still starts at its time.

## 0.2.2

- `LiveUpdate.isPromoted()`: whether Android promoted the shown update to a
  Live Update (`Notification.FLAG_PROMOTED_ONGOING`), the system's actual
  decision. `false` below Android 16 and on other platforms.
- Android: a warning when content that asks for promotion
  (`AndroidLiveUpdateMode.liveUpdate`) has an empty title, which Android
  requires to promote a notification. The Dart API prints it in debug builds
  only; remote payloads log it with `Log.w` in every build. Nothing else
  changes: the notification is still posted.

## 0.2.1

- `LiveUpdateContent.publicContent` (`LiveUpdatePublicContent`): content shown
  on the Lock Screen while the system hides sensitive content, which depends
  on the person's settings. It keeps the icon, colors and tap route and, unless
  `keepProgress` / `keepTimer` is false, the progress and timer; images,
  buttons, metrics, steps, the journey and `extra` are left out.
  - Android: the notification's public version (`setPublicVersion`).
  - iOS: the generated widget's building blocks show it when the widget sees
    the `privacy` or `placeholder` redaction reason. New building blocks
    `LiveUpdatesPublicLockScreen` (for layouts of your own, with
    `state.liveUpdatesShowsPublic(redactionReasons)`) and
    `LiveUpdatesExpandedCenter` (the expanded Dynamic Island title). Run
    `dart run live_updates:create_widget` again; a layout file generated
    before should use `LiveUpdatesExpandedCenter` in its expanded center
    region (see [doc/upgrading.md](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/upgrading.md)).
- `AndroidLiveUpdateOptions.lockScreenVisibility`:
  `AndroidLockScreenVisibility.private` (default, now set explicitly) or
  `secret`, which hides the notification on a secure lock screen.
- Remote payloads: `publicContent` (`title`, `body`, `keepProgress`,
  `keepTimer`) and `"androidLockScreenVisibility": "secret"`.

## 0.2.0

Breaking: icons are `LiveUpdateIcon` values. See "From 0.1.x to 0.2.0" in
[doc/upgrading.md](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/doc/upgrading.md), and run `dart run live_updates:create_widget` again.

- `LiveUpdateIcon`: a native resource (`.native`, an Android drawable or an
  image in the widget extension's asset catalog), a Flutter asset (`.asset`)
  or an SF Symbols name (`.symbol`, iOS only).
- `LiveUpdateContent.icon` replaces `iconName`. New per-platform icons:
  `AndroidLiveUpdateOptions.smallIcon`, `IosLiveUpdateOptions.icon` and
  `IosLiveUpdateOptions.islandIcon` (the Dynamic Island, so a photo `image`
  can stay on the Lock Screen). `AndroidLiveUpdateOptions.progressTrackerIcon`
  is a `LiveUpdateIcon`.
- `LiveUpdateAction.icon`, `iosIcon` and `androidIcon` (all `LiveUpdateIcon`)
  replace `iosSystemImage` and the drawable name `androidIcon`.
- Each place uses the first icon that is set, and an icon that cannot be
  shown falls back to the platform default (not to the next icon) with a
  warning in the log. Debug builds also print obvious mistakes in Dart.
- Android: a default icon for updates without one (including remote ones)
  through the `com.ttechapp.live_updates.default_icon` manifest meta-data.
  Flutter assets are read from the app package, also for remote updates.
- iOS: `LiveUpdates.preloadIcons` stores asset icons (single assets or whole
  folders) for content sent by a push. `create_widget` adds an asset catalog
  to the widget extension.
- iOS: `IosLiveUpdateOptions.compactLeading` chooses the leading side of the
  compact Dynamic Island, like `compactTrailing` and `minimal`.
- Remote payloads: icons are objects (`{"native": ...}`, `{"asset": ...}` or
  `{"symbol": ...}`) under `icon`, `iosIcon`, `islandIcon`,
  `androidSmallIcon` and `progressTrackerIcon`; `iconName` and the action key
  `systemImage` are no longer read.
- Docs: README Icons section with the official size and color guidance of
  both platforms, keeping drawables in release builds, and the remote icon
  keys in docs/server-fcm.md.

## 0.1.3

- iOS: apps can target iOS 15.0 (was 17.2). Below iOS 17.2 every call does
  nothing, as on other platforms, and `LiveUpdates.isSupported()` returns
  `false`. The widget extension still targets iOS 17.2. If your app targets
  iOS 16 or earlier, run `dart run live_updates:create_widget` again to update
  `LiveUpdatesActionIntent.swift`.
- Android: unit tests on Android 7.0, 8.0, 13 and 15 for the regular
  notification fallback, and an Android Lint check (`NewApi`) in CI.

## 0.1.2

- Docs: README adds a Platform limits section (Live Activity duration, 4 KB
  size limit, Lock Screen height, user settings, number of activities, push
  budget and frequent updates, where Live Activities appear; Android
  promotion criteria, user settings, status bar chip, notification
  permission), each with a link to the official documentation.
- Docs: in the buttons table, an `opensApp` press opens the app only when it
  is in the background.
- Docs: removed the unsourced guideline to keep metric labels to 10
  characters.
- Package topics: `dynamic-island` replaces `widget`.

## 0.1.1

- Android: in a regular notification (`AndroidLiveUpdateMode.classic`, and
  Android 15 and earlier) with a body, the steps, journey and metrics text is
  a second line of the expanded notification instead of being cut off in the
  header.
- Docs: screenshots of each layout on iOS and Android. In tests on iOS 27
  (device and simulator) the default Lock Screen card was black in Light and
  Dark Mode; 0.1.0 said white in Light Mode, as Apple's guidelines describe
  for Light Mode (which other versions or setups may still show).
- Docs: README reorganized (shorter getting started, a table of where button
  presses go, one Upgrading section) and the first usage example fixed;
  accuracy fixes (Android 17 metrics in `classic`, imports in examples).

## 0.1.0

Breaking changes (from now on they come only with a new minor version):

- `AndroidMetric` is renamed to `LiveUpdateMetric` (`AndroidMetricKind` to
  `LiveUpdateMetricKind`), and `metrics` / `criticalMetric` move from
  `AndroidLiveUpdateOptions` to `LiveUpdateContent`. The content-state keys
  are unchanged.
- `AndroidLiveUpdateOptions.requestPromotion` is replaced by `mode`
  (`AndroidLiveUpdateMode.liveUpdate`, `ongoing`, `classic`).
  `requestPromotion: false` becomes `mode: AndroidLiveUpdateMode.ongoing`;
  `classic` shows the same notification as Android 15 and earlier on every
  version. Remote payloads with `requestPromotion: false` still work.
- Button presses reach the app's Dart listeners only while the app is in the
  foreground; otherwise the background handler runs them, so the system
  keeps the app alive for them. `LiveUpdates.onAction` takes every press,
  `LiveUpdate.actions` only that update's; other presses stay queued and run
  the background handler, also while the app is open. An open-app press that
  no listener takes within 5 seconds runs the background handler.
- Platform interface: `LiveUpdatesPlatform.actions` is now
  `actions({String? updateId})`.

New:

- Layouts: `IosLiveUpdateOptions.layout` (`IosLiveUpdateLayout.standard`,
  `timer`, `metrics`, `stepper`, `journey`, or `custom('name')` for a layout
  of your own) chooses the Lock Screen and expanded Dynamic Island pattern of
  the generated widget. New shared data `LiveUpdateContent.steps`
  (`LiveUpdateSteps`) and `journey` (`LiveUpdateJourney`). Android uses the
  same data: steps become progress segments and points on Android 16+, and
  steps, journey and number and text metrics are added to the notification
  text where the system does not show them otherwise.
- `IosLiveUpdateOptions.color`, `backgroundColor` and `foregroundColor`:
  accent, Lock Screen background and text of the generated widget
  (content-state keys `tintArgb` / `backgroundArgb` / `foregroundArgb`); the
  Always-On display uses system colors.
- Run `dart run live_updates:create_widget` after updating to refresh
  `LiveUpdatesViews.swift`, `LiveUpdatesAttributes.swift` and
  `LiveUpdatesActionIntent.swift`; the generated layout file now switches on
  `context.state.layout` for custom layouts (add the switch to an older
  layout file, or regenerate it with `--force`).

Fixes:

- Background handler: a press that arrives as a run finishes is run; a
  handler that can no longer be found drops the queued presses instead of
  starting engines repeatedly.
- Taps and lifecycle events reach every engine that listens (a background
  engine no longer takes them from the app), and listeners of a destroyed
  engine are dropped.
- Android: a tap no longer passes the plugin's internal URI to Flutter as a
  deep link; an update removed by `timeoutAfter` is not treated as dismissed
  by the user (it reports `ended`, and its key can be started again); a
  remote or local `end` never brings back a dismissed update, and a remote
  `end` keeps final content when `live_updates_dismiss_after` is missing;
  concurrent `requestPermission` calls all complete; `update` no longer
  throws when the user turned the channel off; reopening from Recents does
  not deliver a tap again.
- iOS: a tap that launches an app without scenes is delivered once; taps
  keep working when the background handler started first; `active()` leaves
  out ended activities, `update` on an ended one throws, `startOrUpdate`
  prefers the running activity with the key, and `states` reports
  `dismissed` after `ended`.
- A non-finite `progress` is left out instead of breaking the content.
- Network images: redirects must stay on https; image files are written
  atomically; `maxDimension` must be positive.
- `create_widget` reports a missing option value.

## 0.0.6

- Docs: clearer platform table (Live Activity push tokens, buttons, images,
  remote updates, broadcasts), requirements, `end(dismissAfter:)` on Android,
  and complete push-to-start keys.

## 0.0.5

- `LiveUpdate.key`: the key from `startOrUpdate`, a push-to-start
  `attributes.key` (iOS) or a remote `live_updates_id` (Android), also on
  updates from `active()` and `onStarted`.
- Docs: sending to both platforms through FCM (`docs/server-fcm.md`).
- `IosLiveUpdateOptions.compactTrailing` and `minimal` (`IosIslandContent`):
  choose what the compact and minimal Dynamic Island show.
- `create_widget`: the reusable views move to `LiveUpdatesViews.swift`, which
  `create_widget` always updates together with `LiveUpdatesAttributes.swift`
  and `LiveUpdatesActionIntent.swift`. Your layout file is kept unless you pass
  `--force`. Existing layouts keep working; run `create_widget --force` once
  to switch to the shorter layout that uses the shared views (needed for
  `compactTrailing` / `minimal`). `LiveUpdatesActionIntent.swift` is now
  always replaced; a file without the generated header is kept as `.bak`.
- Screenshots on pub.dev and in the README; the example app has its own icon.

## 0.0.4

- `LiveUpdateContent.timer`: a countdown or stopwatch counted by the system
  (iOS widget template, Android chronometer). Re-run
  `create_widget --force` to update the widget.
- Android: `progressSegments`, `progressPoints` and `progressTrackerIcon`
  (Android 16+ `ProgressStyle`), `timeoutAfter` and `alert`.
- Docs: Android 17 does not show the body text of a Live Update with
  `metrics`.

## 0.0.3

- iOS 18 broadcast: `start(..., iosChannelId:)` and `startOrUpdate(...,
  iosChannelId:)` subscribe a Live Activity to an APNs broadcast channel.
- `tool/send_push.dart`: `apns-channel` (create, list, delete) and
  `apns-broadcast` commands; `--input-push-channel` and `--activity-key` for
  push-to-start.
- `create_widget`: per-configuration widget bundle ids and App Groups for
  flavors (`LIVE_UPDATES_APP_GROUP` build setting); offers to install the
  xcodeproj gem when it is missing; manual setup steps in the README.
- `LiveUpdates.setBackgroundActionHandler`: handle button presses while the
  app is not running in a headless Flutter engine (Android and iOS).
  Re-run `create_widget --force` to update `LiveUpdatesActionIntent.swift`.
- `LiveUpdateAction.requiresUnlock`: ask for an unlock before a Lock Screen
  press is handled (iOS, Android 12+).
- Android 17: `AndroidLiveUpdateOptions.metrics` (`MetricStyle`, with
  `criticalMetric`) and semantic colors for the body, the progress bar and
  metrics (`LiveUpdateSemanticStyle`).
- iOS 27: the generated widget leaves the title out of the compact Dynamic
  Island view when it is limited in width (landscape). Re-run
  `create_widget --force` to update the widget.
- Fix: an Android `channelId` option no longer affects iOS push settings.

## 0.0.2

- Push tokens (`LiveUpdate.pushTokens`, `LiveUpdates.pushToStartTokens`)
  replay the current token to new listeners.
- `LiveUpdatePushToken.toString()` no longer includes the token.

## 0.0.1

- Initial release.
- Start, update and end iOS Live Activities and Android Live Updates with one API.
- iOS: FFIgen bindings to an ActivityKit bridge, push-to-start and push token
  streams, `create_widget` command generating a SwiftUI widget extension.
- Android: JNIgen bindings; ongoing notifications with `ProgressStyle` on
  Android 16+ and promotion to Live Updates where supported, progress bar
  fallback below; remote payloads; `canPostPromotedNotifications()`.
- Tap routes, notification permission request, no-op on other platforms.
- Images (`LiveUpdateImage`) shared with the iOS widget through an App Group
  and shown as the Android large icon.
- `endAll()`, `onStarted` and `LiveUpdate.states`.
- `startOrUpdate(key, content)` and `find(key)` for app-chosen keys.
- Buttons (`LiveUpdateAction`) with background or open-app handling and
  `onAction` / `LiveUpdate.actions`.
