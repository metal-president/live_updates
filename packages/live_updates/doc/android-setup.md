# Android setup

The full Android setup of live_updates. The
[README](../README.md#getting-started) has the short version.

No native setup is required. Call `LiveUpdates.requestPermission()` before
starting (see [Permissions and settings](usage.md#permissions-and-settings)). Also add
a single-color status bar icon and make it the default icon (see
[Icons](usage.md#icons)); without one, Android shows the app icon as a solid shape.

The plugin declares these permissions:

- `POST_NOTIFICATIONS`: the notification permission (see
  [Permissions and settings](usage.md#permissions-and-settings)).
- `POST_PROMOTED_NOTIFICATIONS`: lets Android 16 QPR1 and later promote the
  notification to a Live Update when it meets the system's criteria (see
  [Platform limits](platform-limits.md)). It is granted at install time without
  a prompt ([source][android-promoted-permission]).
- `RECEIVE_BOOT_COMPLETED`: lets the plugin set the alarms of
  [scheduled](usage.md#scheduling) live updates again after a reboot, which cancels
  all alarms ([source][android-alarms]).

You can remove the last two in `android/app/src/main/AndroidManifest.xml`:
`POST_PROMOTED_NOTIFICATIONS` if your app only uses
`AndroidLiveUpdateMode.ongoing` or `AndroidLiveUpdateMode.classic`, which never
ask for promotion, and `RECEIVE_BOOT_COMPLETED` if it never calls `schedule`
(see [Scheduling](usage.md#scheduling) for what changes without it).

```xml
<manifest xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:tools="http://schemas.android.com/tools">
  <uses-permission
      android:name="android.permission.POST_PROMOTED_NOTIFICATIONS"
      tools:node="remove" />
  <uses-permission
      android:name="android.permission.RECEIVE_BOOT_COMPLETED"
      tools:node="remove" />
  ...
</manifest>
```

To draw the notification with layouts of your own (optional), see
[Customizing the Android notification](custom-layouts.md#customizing-the-android-notification).

[android-alarms]: https://developer.android.com/develop/background-work/services/alarms
[android-promoted-permission]: https://developer.android.com/reference/android/Manifest.permission#POST_PROMOTED_NOTIFICATIONS
