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

## Backups

Android backs up an app's preferences and files by default and restores them
on a new device ([source][android-auto-backup]). The plugin keeps the content
it stores (schedules, content for `endAt`, remote updates that came before
their start, waiting button presses and images) in the folder that backups
always leave out.

Its preferences (`com.ttechapp.live_updates.xml`) are part of the backup: they
hold ids and keys of live updates, such as an order number used as a key, the
times of their changes, and tokens and settings of the plugin itself. Versions
before 0.8.1 also kept the content there, and content whose file cannot be
written, such as on a full disk, still stays there until it can. On another
device the plugin drops the preferences before it uses them. To leave them out
of the backup, exclude the file in your app's backup rules. Android 12 and
later read `android:dataExtractionRules`, Android 11 and earlier
`android:fullBackupContent`:

```xml
<!-- android/app/src/main/AndroidManifest.xml -->
<application
    android:dataExtractionRules="@xml/data_extraction_rules"
    android:fullBackupContent="@xml/backup_rules">
```

```xml
<!-- android/app/src/main/res/xml/data_extraction_rules.xml -->
<data-extraction-rules>
  <cloud-backup>
    <exclude domain="sharedpref" path="com.ttechapp.live_updates.xml" />
  </cloud-backup>
  <device-transfer>
    <exclude domain="sharedpref" path="com.ttechapp.live_updates.xml" />
  </device-transfer>
</data-extraction-rules>
```

```xml
<!-- android/app/src/main/res/xml/backup_rules.xml -->
<full-backup-content>
  <exclude domain="sharedpref" path="com.ttechapp.live_updates.xml" />
</full-backup-content>
```

If your app has such files already, add the `exclude` lines to them. Rules that
name what to back up with `include` need no line for a file they do not
include.

## Layouts of your own

To draw the notification with layouts of your own (optional), see
[Customizing the Android notification](custom-layouts.md#customizing-the-android-notification).

[android-alarms]: https://developer.android.com/develop/background-work/services/alarms
[android-auto-backup]: https://developer.android.com/identity/data/autobackup
[android-promoted-permission]: https://developer.android.com/reference/android/Manifest.permission#POST_PROMOTED_NOTIFICATIONS
