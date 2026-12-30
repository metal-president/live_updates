# Platform guidelines and limits

What each platform allows live updates to be used for, and the limits it
puts on them. Each limit links to its official source.

## Platform guidelines

Both platforms limit what these surfaces are for. Follow Apple's Human
Interface Guidelines for Live Activities and Android's
[Live Update guidance](https://developer.android.com/develop/ui/views/notifications/live-update):

- Use them for ongoing, user-initiated, time-sensitive activities, such as a
  ride, a food order, navigation, a call or a sports score.
- Do not use them for ads, promotions, chat messages, alerts, upcoming
  calendar events or quick access to app features.
- Do not start them for something the user did not ask for. On Android set
  `AndroidLiveUpdateOptions(mode: AndroidLiveUpdateMode.ongoing)` (or
  `classic`) for anything that is not a Live Update; it then stays a regular
  notification.
- Do not bring back an update the user dismissed, and use a new key for a
  new activity. `update` fails for a dismissed update (with `ended`), and
  `startOrUpdate` shows nothing for its key and returns `null`. This lasts
  until the app calls `end` on that update (a `LiveUpdate` it still holds:
  `find` does not return a dismissed update) or
  `endAll(forgetDismissed: true)`, or a remote `start` (on iOS a
  push-to-start) shows the key again: send one only for a new activity. On
  Android remote `update` payloads for it are ignored.
- On iOS the plugin keeps the key when the app is told of the dismissal,
  which iOS does while the app runs. A dismissal made while the app was
  terminated is not reported, and one made while it was suspended in the
  background may not be if it is terminated before it runs again (this is
  not documented): then `startOrUpdate` shows the key again. A
  push-to-start shows the key again once the app sees the new activity:
  while it runs, or when it starts or comes to the foreground while the
  activity is still shown. Removing an activity that ended (by the app, a
  push `end` or the system) is not a dismissal, as on Android, when the app
  saw it end: while it ran, or when it starts or comes to the foreground. If
  it ended while the app was suspended and the app is told only of its
  removal, the plugin cannot tell that from a dismissal and keeps the key.
  Turning off Live Activities for the app in Settings is not a dismissal.
- Keep `shortCriticalText` under 7 characters (see the status bar chip in
  [Android limits](#android-limits)).

Each limit links to the platform documentation it comes from. The systems
change between OS versions, so check the source when something behaves
differently.

## iOS limits

- **Duration:** a Live Activity can run for up to 8 hours. Then the system
  ends it and removes it from the Dynamic Island; the Lock Screen keeps it
  for up to 4 more hours (12 hours in total). For longer activities, end the
  activity and start a new one, or use a regular notification.
  ([source][ios-activitykit])
- **After `end`:** the final content stays on the Lock Screen for up to
  4 hours. `dismissAfter` longer than that is capped at 4 hours.
  ([source][ios-activitykit]) As on Android, the plugin removes buttons, the
  timer and timer or stopwatch metrics from it, since they would keep
  running; an `end` sent by push shows what the server sends. Without
  `finalContent` it starts from the content as the app last received it,
  which can be older than an update shown a moment ago, and buttons that only
  the newer content has can stay: if you update by push, or end a live update
  right after an `update`, pass a small `finalContent` to `end`.
- **Size:** the attributes and the content together must stay under 4 KB,
  for local updates and push payloads alike. Long texts, many buttons and
  large `extra` maps count toward it. ([source][ios-activitykit]) `start`
  throws when they are larger. The system drops a larger update without an
  error (seen on iOS 27): `update`, `startOrUpdate` of a live update that is
  running, and `end` with such a `finalContent` return normally, and the Live
  Activity keeps what it showed. After such an `end`, a running one still runs,
  also with `dismissAfter: Duration.zero`, but `LiveUpdates.tokens` gives new
  listeners no push token for it, and reports no new one, until the app
  restarts. Call `end` again, without `finalContent` or with a smaller one. Your
  server should keep the token until the live update has ended (see
  [Remote updates](remote-updates.md#ios-apns)). To avoid this:
  - Let [`check()`](previews.md#check-content-in-tests) report content that is
    likely too large.
  - Keep `finalContent` small, such as a title and a body. When it can still be
    large, call `end` without it. What stays can then be older than the last
    update, or keep its buttons, right after an `update` or a push (see
    **After `end`** above).
  - For buttons, see [When a button starts to ask for the
    unlock](usage.md#when-a-button-starts-to-ask-for-the-unlock).
- **Height:** the Lock Screen view is 84 to 160 points high
  ([source][ios-hig-specs]); the system may truncate taller content
  ([source][ios-activitykit]).
- **User settings:** users can turn off Live Activities for your app in
  Settings (see [Permissions and settings](usage.md#permissions-and-settings)).
  ([source][ios-activitykit])
- **Number of activities:** the system limits how many Live Activities can
  run at once (per app and per device; the exact number varies). Handle a
  `LiveUpdateException` from `start` (its `reason` is `limitReached`), and
  prefer one activity that you update over several. Scheduled activities
  count toward the limit before they start, and `schedule` can throw the
  same way. ([source][ios-activitykit])
- **Updates from the app:** `update` and `end` only run while your app runs.
  To keep an activity current while the app is suspended or closed, update
  it with [push notifications](remote-updates.md). ([source][ios-push])
- **Push budget:** iOS limits pushes with `apns-priority: 10` per hour and
  throttles them beyond that budget. Send routine updates with
  `apns-priority: 5` (not counted) and use `10` only for updates the user
  must see at once. For many updates per hour (such as a live score), add
  `NSSupportsLiveActivitiesFrequentUpdates` = YES to the Runner `Info.plist`;
  users can still turn frequent updates off in Settings. ([source][ios-push])
- **Where it appears:** the Lock Screen of iPhone and iPad, the Dynamic
  Island on iPhone models that have one, StandBy, the Mac menu bar, the
  Apple Watch Smart Stack and CarPlay. Devices without the Dynamic Island
  show the Lock Screen view as a banner for updates with an alert. Buttons do
  nothing in CarPlay, so make sure the content works without them.
  ([source][ios-hig])
- **Buttons on a locked iPhone:** Apple says that buttons do nothing on a
  locked device until the person unlocks it ([source][ios-interactivity]). It
  also says that an app intent, which such a button runs, can by default run
  while the device is locked ([source][ios-authentication-policy]). In a test
  on an iPhone with iOS 27.3.1, the system asked for the unlock for every
  button that was pressed, also without `requiresUnlock`. Other versions were
  not tested, so set `requiresUnlock` on each button that needs the unlock.
- **Buttons that require unlocking:** a button with `requiresUnlock` asks for
  Face ID or the passcode by itself, so it does not depend on the rule above.
  An Apple Watch or another device of the user on which they are already
  authenticated counts too: a press there can run while the iPhone is locked
  ([source][ios-authentication]).

## Android limits

- **Promotion:** Android only promotes notifications on a channel whose
  importance is above "min", and only while the app may post promoted
  notifications (`POST_PROMOTED_NOTIFICATIONS`). If you pass your own
  `channelId`, do not create that channel with `IMPORTANCE_MIN`. Device
  makers can apply additional criteria. ([source][android-live-update])
- **User settings:** users can demote or dismiss a Live Update and turn off
  Live Updates for your app in Settings. Updates then appear as regular
  ongoing notifications (see
  [Permissions and settings](usage.md#permissions-and-settings)). To send
  users to the setting, open the
  `Settings.ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS` intent with
  `Settings.EXTRA_APP_PACKAGE`; some devices have no
  matching screen, so handle that case. ([source][android-live-update],
  [source][android-promotion-settings])
- **Status bar chip:** the chip is at most 96 dp wide. `shortCriticalText`
  is shown in full only if it is shorter than 7 characters; longer text is
  cut, or only the icon is shown when less than half of it fits. Without
  `shortCriticalText`, a countdown timer at least 2 minutes in the future is
  shown as the remaining time. ([source][android-live-update])
- **Scheduling while notifications are off:** while notifications are
  turned off for the app or for its channel, `schedule` and `reschedule`
  with a past time throw a `LiveUpdateException` (see
  [Permissions and settings](usage.md#permissions-and-settings)), and a schedule
  that comes due meanwhile shows nothing.
- **After `end`:** the final content (or the content shown last)
  stays as a regular notification for up to 4 hours, as on iOS, and the
  user can swipe it away. Running timers (and timer or stopwatch metrics)
  are left out of it, so a countdown does not run past zero. This applies to
  `end` and remote `end` payloads; an update removed by `maxDuration`,
  `timeoutAfter`, `removeAtEnd` or at the end of a countdown is removed at
  once. If the user swiped the live update away just before it ends, the
  ended notification is removed when the system reports the swipe (not
  after a process restart, or within two seconds of a timeout). Unlike
  iOS, Android does not report `dismissed` when the ended notification goes
  away.
  `dismissAfter` longer than 4 hours is capped at 4 hours; `Duration.zero`
  removes it at once. Below Android 8.0 the system cannot remove a
  notification later, so only `finalContent` stays there, until the user
  dismisses it ([source][android-timeout-after]).
- **Frequent updates:** Android can drop updates that come too fast, such as
  many in less than a second ([source][android-update-limit]). The notification
  then keeps what it showed until a later update is shown.
- **Channel name:** the first live update on a channel creates it, named
  `AndroidLiveUpdateOptions.channelName` ("Live updates" when it is not
  given). Pass the name in the user's language: when a later `start`,
  `startOrUpdate`, `update` or `end` passes another name, such as after the
  user changed the language, the plugin renames the channel. Only the name
  changes; the user controls the rest ([source][android-channels]). Remote
  payloads never name a channel, so a remote `start` that comes first
  creates the default channel as "Live updates", until a local call passes
  a name. To show your name from the start, post locally once at launch, or
  create the channel in the app before the first push.
- **Sound:** the first post of a live update plays the sound of its
  channel, while iOS starts a Live Activity silently. The plugin creates its
  channels with the default importance; to start silently, create your own
  channel with `IMPORTANCE_LOW` before the first post and pass its
  `channelId` (an `alert` then plays no sound either). Users can change
  a channel's sound in Settings. ([source][android-channels])
- **Timers:** a notification's chronometer always counts
  ([source][android-chronometer]), so a paused timer
  (`LiveUpdateTimer.paused`) is text instead: in the status bar chip and
  the notification text. A progress bar moves only when the app or a push
  posts a new value ([source][android-progress-style]), so the bar of a
  countdown with a `start` shows how far the time was at the latest post;
  iOS fills it as time passes.
- **Text with a progress bar:** a regular notification (classic mode, and
  every mode on Android 15 and earlier) with a progress bar shows the bar
  instead of the text line when collapsed, from Android 12; the text shows
  when the notification is expanded. Android 7 to 11 show the text next to
  the title. (`Notification.Builder.applyStandardTemplate` in
  [Android 16][android-16-notification], [15][android-15-notification] and
  [11][android-11-notification])
- **Buttons that require unlocking:** from Android 12 (API 31) on, for
  `requiresUnlock` the system asks for the unlock when the user presses the
  button on the screen of a locked device
  ([source][android-action-authentication]). On Android 11 and
  earlier the button starts an activity of the plugin instead, which shows
  nothing and only passes the press on: the system asks for the unlock
  before it starts an activity, and closes the notification shade
  (`handleRemoteViewClick` in [Android 11][android-11-action-click]). An app
  that the user gave notification access gets the notifications
  ([source][android-notification-listener]) with the intents of their buttons
  ([source][android-action-intent]) and can send them itself. Expect that such
  a press reaches your app on a locked device without the unlock on every version
  from Android 12 on: it did on Android 12 and 16, the two that were tried. On
  Android 11 it did not: the system did not start the activity for that app.
  (All on an emulator.) For an action that must never run on a locked
  device, use `opensApp` and ask in your app.
- **Duration:** on Android 8.0 and later, a live update is removed 8 hours
  after it started by default, as on iOS, even if the app is not running; later updates do not
  reset it (`AndroidLiveUpdateOptions.maxDuration`; `null` for no limit).
- **Exact alarms:** scheduled updates and `endedContent` are on time only
  while the app may set exact alarms (`SCHEDULE_EXACT_ALARM`, from Android
  14 denied by default for most newly installed apps that target Android 13
  or higher). If the user takes
  the permission away, Android cancels the exact alarms without telling the
  app; the plugin sets them again (inexact) the next time the app starts.
  Otherwise Android delivers alarms within a window of at least 10 minutes.
  While the device is in Doze, alarms that are not exact wait until it
  wakes or its next maintenance window.
  ([source][android-alarms], [source][android-14-exact-alarms],
  [source][android-doze])
- **Custom layouts:** a notification with custom views (`RemoteViews`) is
  never promoted to a Live Update: Android requires that a Live Update has
  no custom content view and advises against custom notifications, so
  [`customLayout`](custom-layouts.md#customizing-the-android-notification) shows a regular
  ongoing notification. ([source][android-live-update])
- **Custom layout size:** for apps that target Android 12 or higher, the
  system draws custom content inside its standard notification frame (like
  `DecoratedCustomViewStyle`) with the app icon and name, keeps the collapsed
  view to 48 dp in height (106 dp before) and leaves less horizontal space.
  Depending on the Android version, the expanded view can be limited to as
  little as 252 dp. ([source][android-12-custom],
  [source][android-custom-notification]) Test the layouts on several screen
  sizes and in light and dark themes: the background differs between devices
  and versions.

[ios-activitykit]: https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities
[android-update-limit]: https://developer.android.com/develop/ui/compose/notifications/create-notification#Updating
[android-alarms]: https://developer.android.com/develop/background-work/services/alarms
[android-14-exact-alarms]: https://developer.android.com/about/versions/14/changes/schedule-exact-alarms
[android-channels]: https://developer.android.com/develop/ui/compose/notifications/channels
[android-timeout-after]: https://developer.android.com/reference/android/app/Notification.Builder#setTimeoutAfter(long)
[android-chronometer]: https://developer.android.com/reference/android/app/Notification.Builder#setUsesChronometer(boolean)
[android-progress-style]: https://developer.android.com/reference/android/app/Notification.ProgressStyle
[android-action-authentication]: https://developer.android.com/reference/android/app/Notification.Action.Builder#setAuthenticationRequired(boolean)
[android-16-notification]: https://android.googlesource.com/platform/frameworks/base/+/refs/heads/android16-release/core/java/android/app/Notification.java
[android-15-notification]: https://android.googlesource.com/platform/frameworks/base/+/refs/heads/android15-release/core/java/android/app/Notification.java
[android-notification-listener]: https://developer.android.com/reference/android/service/notification/NotificationListenerService
[android-action-intent]: https://developer.android.com/reference/android/app/Notification.Action#actionIntent
[android-11-action-click]: https://android.googlesource.com/platform/frameworks/base/+/refs/heads/android11-release/packages/SystemUI/src/com/android/systemui/statusbar/phone/StatusBarRemoteInputCallback.java
[android-11-notification]: https://android.googlesource.com/platform/frameworks/base/+/refs/heads/android11-release/core/java/android/app/Notification.java
[ios-push]: https://developer.apple.com/documentation/activitykit/starting-and-updating-live-activities-with-activitykit-push-notifications
[ios-interactivity]: https://developer.apple.com/documentation/widgetkit/adding-interactivity-to-widgets-and-live-activities
[ios-authentication-policy]: https://developer.apple.com/documentation/appintents/appintent/authenticationpolicy
[ios-authentication]: https://developer.apple.com/documentation/appintents/intentauthenticationpolicy/requiresauthentication
[ios-hig]: https://developer.apple.com/design/human-interface-guidelines/live-activities
[ios-hig-specs]: https://developer.apple.com/design/human-interface-guidelines/live-activities#Specifications
[android-live-update]: https://developer.android.com/develop/ui/views/notifications/live-update
[android-promotion-settings]: https://developer.android.com/reference/android/provider/Settings#ACTION_APP_NOTIFICATION_PROMOTION_SETTINGS
[android-12-custom]: https://developer.android.com/about/versions/12/behavior-changes-12#custom-notifications
[android-custom-notification]: https://developer.android.com/develop/ui/views/notifications/custom-notification
[android-doze]: https://developer.android.com/training/monitoring-device-state/doze-standby
