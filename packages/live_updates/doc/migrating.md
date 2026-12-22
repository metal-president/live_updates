# Migrating from your own Live Activity code

A common way to show Live Activities from Flutter is to write the widget
yourself: the app passes values through a `ContentState` of its own and
App Group shared storage, the SwiftUI widget reads them, and Android
shows a notification with `RemoteViews`. This guide maps that approach to
live_updates.

## What changes

- **One content type.** `LiveUpdateContent` replaces your `ContentState`
  and the values you wrote to shared storage. The plugin owns the
  `ActivityAttributes` type (`LiveUpdatesAttributes`) and its
  `ContentState`, so pushes, scheduled starts and the app all use the same
  format (see [Push payload format](push-format.md)).
- **A generated widget.** `dart run live_updates:create ios` writes the
  widget extension with five built-in layouts. To keep your own design,
  move your SwiftUI views into the generated layout file and read
  `context.state` instead of shared storage (see
  [Custom layouts](custom-layouts.md)).
- **Pictures** go with the content (`image`, `extraImages`). The plugin
  scales them and stores them in the App Group for the widget, so your app
  no longer writes files there itself.
- **Android uses the system's styles.** Instead of `RemoteViews`, the
  plugin builds a `ProgressStyle` notification on Android 16 and later,
  which Android can promote to a Live Update with a status bar chip (see
  [Platform guidelines and limits](platform-limits.md#android-limits)),
  and an ongoing notification with a progress bar on older versions.
  Android never promotes a notification with custom views, so drop your
  `RemoteViews` if you can. To keep them, see
  [Customizing the Android notification](custom-layouts.md#customizing-the-android-notification)
  (experimental).

## Calls

| Your code | live_updates |
| --- | --- |
| Request an activity with your attributes and state | `LiveUpdates.start(content)`, or `LiveUpdates.startOrUpdate(key, content)` to start or update by your own id |
| Write new values to shared storage, then update the activity | `update.update(content)`, or `startOrUpdate` with the same key |
| End the activity, with a dismissal policy | `update.end(finalContent: ..., dismissAfter: ...)` |
| Find a running activity after a restart | `LiveUpdates.find(key)`, `LiveUpdates.active()` |
| Show a notification with `RemoteViews` and update it | the same calls; Android posts and updates the notification |
| Cancel the notification | `update.end(...)` |
| Observe the activity's state | `update.states`, `LiveUpdates.stateOf(key)` |
| A timer drawn with `Text(timerInterval:)` | `timer: LiveUpdateTimer.countdown(end)`, counted by the system on both platforms |

## Push tokens

| Your code | live_updates |
| --- | --- |
| `pushToStartTokenUpdates` | `LiveUpdates.pushToStartTokens`, or `LiveUpdates.tokens` for every token |
| `pushTokenUpdates` of an activity | `start(..., push: LiveUpdatePush.token)`, then `update.pushTokens` or `LiveUpdates.tokens` |
| Broadcast channel | `start(..., push: LiveUpdatePush.channel(id))` |
| A data message that your app turns into a notification | `LiveUpdates.handleRemotePayload(data)` with the keys of [Push payload format](push-format.md#android-data-message) |

Tokens come with the update's key, so your server can store them by your
own id. See [Remote updates](remote-updates.md).

## Taps and buttons

| Your code | live_updates |
| --- | --- |
| `widgetURL` with a deep link, handled by your router | `route` in the content; read it from `LiveUpdates.onTap` and `LiveUpdates.launchTap()` |
| A `PendingIntent` on the notification | the same `route`, delivered through `onTap` |
| Buttons with App Intents or broadcast receivers | `actions` with `LiveUpdateAction`; presses arrive on `LiveUpdates.onAction`, or in a background handler while the app is not running (see [Buttons](usage.md#buttons)) |

The plugin delivers a tap only for the app's own live updates, with their
own route, so other apps cannot inject routes through the URL scheme.

## Steps

1. Add live_updates and run `dart run live_updates:create ios`. It adds a
   new widget extension; remove your old Live Activity widget from the
   widget bundle, or keep it until the new one works.
2. Replace your `ContentState` fields with `LiveUpdateContent` fields.
   Values with no field of their own go in `extra` (text) and
   `extraImages` (pictures) and show in a custom layout.
3. Replace the start, update and end calls (table above). Pass a `key`
   wherever you used your own id.
4. On Android, remove the `RemoteViews` code and set a single-color small
   icon (see [Icons](usage.md#android-icons)).
5. On your server, send the [push payload format](push-format.md): the
   `content-state` of an iOS push and the data message keys on Android.
6. Check the setup with `LiveUpdates.diagnose()` and the content with
   `content.check()` (see [Previewing, checking and testing](previews.md)).

Activities started by the old widget's attributes type are not seen by
live_updates: end them with your old code, or let them end on their own,
before you remove it.
