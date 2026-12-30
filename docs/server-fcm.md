# Sending live updates from a server with FCM

With FCM HTTP v1 a server reaches both platforms through one API and one
service account (upload the APNs key to Firebase for iOS). The content is the
same JSON on both platforms; only the envelope around it differs.

## What the app sends to the server

Register the tokens from `LiveUpdatesFcm.tokens()` (see the
[`live_updates_fcm` README](../packages/live_updates_fcm/README.md)):

| Token type | Store as | Used for |
| --- | --- | --- |
| `fcmInstallationId` | device | Every message (`message.fid`) |
| `pushToStart` | device (iOS) | Starting a Live Activity remotely |
| `activity` | device + `key`, or `updateId` without a key (iOS) | Updating or ending that Live Activity |

Use your own id as the key, such as an order number: pass it to
`LiveUpdates.startOrUpdate(key, ...)` in the app, or set it when starting
remotely. Activity tokens arrive with that `key`, so the server can address
the update by the same id on both platforms. A token of an update started
without a key has no `key`: store it by its `updateId`. Keys appear in
notification data and push payloads, so do not use secrets as keys.

The app reports tokens and keys itself, so a modified app can report any key.
On the server:

- Accept tokens only over an authenticated connection, and store them per
  user, device and key (`updateId` for an update started without a key). A
  new token for the same key replaces the old one. Drop the token of an
  update once it has ended.
- Look keys up only within the records of the user they belong to, after
  checking that the user owns that order (or other object). Never map a key
  to another user's token.
- Use a key for one running update per device: two activities started with
  the same key report two tokens.

## One content JSON

Build the content once. Keys are those of `LiveUpdateContent` (every key,
its type and default are in
[Push payload format](../packages/live_updates/doc/push-format.md)): `title`, `body`, `caption`, `progress`, `route`,
`imageShape` (`"circle"` cuts the image to a circle, and on iOS picture
icons too; see [Images](../packages/live_updates/doc/usage.md#images)), `timerEnd` /
`timerStart` (seconds since 1970; both for a countdown whose progress bar
covers that time), `timerPaused` (the seconds a paused timer shows),
`metrics`, `steps`, `journey`, `actions`,
`extra`, `publicContent` (what a locked device shows while it hides
sensitive content: `{"title": ..., "body": ..., "keepProgress": true,
"keepTimer": true}`), `endAt` (seconds since 1970) with `endedContent`
(`{"title": ..., "body": ..., "icon": {...}}`, shown from `endAt` on; its
`image` is a file name like `image`), Android options such as `channelId`,
`shortCriticalText`, `colorArgb` (the accent color; also on iOS without `tintArgb`, so send `"tintArgb": null` for a color for Android alone), `progressSegments`, `androidSeparator` (between the
parts of the notification text, `" · "` by default),
`"androidLockScreenVisibility": "secret"` or `androidLayout` / `androidExpandedLayout` (a custom layout of
the app, which shows `extra` values, metrics, steps and the journey; see
[Customizing the Android notification](../packages/live_updates/doc/custom-layouts.md#customizing-the-android-notification)), and the iOS options `layout` /
`compactLeading` / `compactTrailing` / `minimal` / `expandedLeading` /
`expandedTrailing` /
`lockScreenTrailing` / `secondaryRow` / `showThumbnail` / `bodyMaxLines` /
`tintArgb` / `backgroundArgb` / `foregroundArgb` / `buttonBackgroundArgb` /
`buttonForegroundArgb` / `buttonBorderArgb` / `buttonBorderWidth`. Each
platform ignores the keys it does not use. iOS
requires `title` (a string), or the activity rejects the content; it leaves
out any other value of the wrong type, such as a number for `body` (which
Android shows as text) or an `extra` value that is not a string (skipped on
both platforms). Only the keys that protect something on a locked device,
such as `requiresUnlock` and `publicContent`, are not left out then, but
count as the value that protects more, on both platforms (see
[Push payload format](../packages/live_updates/doc/push-format.md)).

Ending at a time: on Android, the update becomes stale at `endAt` and
shows `endedContent` if it is set; `"removeAtEnd": true` removes it then
instead. `maxDurationMillis` limits how long an Android live
update is shown, counted from its start: without the key the default of
8 hours applies, and `0` means no limit. An Android update with a
countdown (`timerEnd`) is removed when the countdown ends, as a
notification's countdown would run below zero; `"removeAtCountdownEnd":
false` keeps it. On iOS the widget shows
`endedContent` once the activity is stale: send `stale-date` (the `endAt`
time) next to `content-state`, as `endAt` inside `content-state` does not
set it.

Icons are objects with exactly one of `native` (a drawable on Android, an
asset catalog image of the widget on iOS), `asset` (a Flutter asset; on iOS
only one the app stored with `LiveUpdates.preloadIcons`) or `symbol` (an SF
Symbols name, iOS only). An object with several of these keys uses the
first of `native`, `asset`, `symbol`. An icon that cannot be shown falls back
to the platform default (see [Icons](../packages/live_updates/doc/usage.md#icons)).

| Key | Dart | Platform |
| --- | --- | --- |
| `icon` | `LiveUpdateContent.icon` | both |
| `iosIcon` | `IosLiveUpdateOptions.icon` | iOS |
| `islandIcon` | `IosLiveUpdateOptions.islandIcon` | iOS |
| `androidSmallIcon` | `AndroidLiveUpdateOptions.smallIcon` | Android |
| `progressTrackerIcon` | `AndroidLiveUpdateOptions.progressTrackerIcon` | Android |
| `actions[].icon`, `actions[].iosIcon`, `actions[].androidIcon` | `LiveUpdateAction.icon`, `iosIcon`, `androidIcon` | as named |

Each action also has `id`, `title` and optionally `opensApp` and
`requiresUnlock`. Send booleans, or leave the key out (`null` is the same). Any
other value, also `"false"` as text, asks for the unlock, and as `opensApp`
does not open the app. Only `"true"` as text counts as `true`.

```json
{
  "title": "Order #1234",
  "icon": {"asset": "assets/icons/parcel.png"},
  "islandIcon": {"symbol": "shippingbox.fill"},
  "androidSmallIcon": {"native": "ic_stat_parcel"},
  "actions": [
    {"id": "cancel", "title": "Cancel", "requiresUnlock": true, "icon": {"symbol": "xmark"}}
  ]
}
```

```json
{"title": "Order #1234", "body": "On the way", "progress": 0.6, "timerEnd": 1893456000}
```

With a layout and its data (`steps.current` is an index into `labels`):

```json
{
  "title": "Order #1234",
  "progress": 0.6,
  "layout": "stepper",
  "steps": {"labels": ["Ordered", "Preparing", "On the way", "Delivered"], "current": 2}
}
```

## Android envelope

A data message to the device. FCM data values are strings, so the content is
JSON encoded once more.

```json
{
  "message": {
    "fid": "<fcmInstallationId>",
    "android": {"priority": "high"},
    "data": {
      "live_updates_event": "update",
      "live_updates_id": "order-1234",
      "live_updates_timestamp": "1893455400",
      "live_updates_content": "{\"title\":\"Order #1234\",\"body\":\"On the way\",\"progress\":0.6,\"timerEnd\":1893456000}"
    }
  }
}
```

- `live_updates_event`: `start`, `update` or `end`. `live_updates_id` is the key.
- `end` may carry final content and `live_updates_dismiss_after` (seconds,
  as a string like every FCM data value). The final content, or without it
  the content shown last, stays as a regular notification for that long: at
  most and by default 4 hours, like on iOS; `"0"` removes it at once. Final
  content is shown only for an update that is still shown; an `end` for one
  the user dismissed just ends it, and a repeated `end` leaves the ended
  notification as it is.
- An `update` for an update that is not shown (ended, or dismissed by the
  user) is ignored; send `start` to show it again. One that arrives before its
  `start` can wait for it (see
  [Remote updates](../packages/live_updates/doc/remote-updates.md#android)).
- `live_updates_timestamp` is the current time in seconds (not
  milliseconds), as `timestamp` on iOS. Messages can arrive late or out of
  order: the plugin drops one sent before the message it applied last for
  that id, and, once the app or the user changed the update since, one
  sent in the same second too. Without it, messages apply as they arrive, so
  an older one can bring back its content and buttons: always send it.
  Messages of the same second apply in the order they arrive too.
  A late `start` still shows an update that the app ended or the user
  dismissed if no message with a timestamp was applied to it before, so
  also send an `end` from your server when the update is over.

## iOS envelope

The same content as a JSON object in `content-state`, addressed with the
activity token for that key (or the push-to-start token to start one).

```json
{
  "message": {
    "fid": "<fcmInstallationId>",
    "apns": {
      "live_activity_token": "<activity token for order-1234>",
      "headers": {"apns-priority": "10"},
      "payload": {
        "aps": {
          "timestamp": 1893455400,
          "event": "update",
          "content-state": {"title": "Order #1234", "body": "On the way", "progress": 0.6, "timerEnd": 1893456000}
        }
      }
    }
  }
}
```

- `timestamp` is the current time in seconds; ActivityKit ignores pushes
  older than the last one it applied.
- `start` (with the push-to-start token) also needs
  `"attributes-type": "LiveUpdatesAttributes"`, `"attributes": {"key": "order-1234"}`
  and an `alert` with `title` and `body`. Use a key that no running
  activity on the device has: iOS adds a second activity (Android replaces
  the notification); update a running one with its activity token instead.
- `end` takes `dismissal-date` (a UNIX time in seconds); `stale-date`
  (also a UNIX time), `relevance-score` and
  `alert` go next to `content-state`, not inside it. The content of an
  `end` stays on the Lock Screen: leave out `actions`, `timerStart` and
  `timerEnd` (and timer or stopwatch metrics), as `LiveUpdate.end` does. Without
  a `content-state`, the last content stays, with its buttons: send one, or a
  `dismissal-date` in the past, which removes the activity at once.
- A push replaces the whole content state: send every field that should stay,
  including `extra`, `caption`, `layout`, `secondaryRow`, `metrics`,
  `steps`, `journey`, `publicContent`, `endedContent`, `imageShape`,
  `compactTrailing`, `minimal` and the other iOS options.
- Delete the activity token once the update has ended; it cannot be used
  again.

## Summary of the differences

| | Android | iOS |
| --- | --- | --- |
| Address | `fid` + `live_updates_id` (key) | activity token for the key (push-to-start token for `start`) |
| Content | `data.live_updates_content` (string) | `apns.payload.aps.content-state` (object) |
| Event | `data.live_updates_event` + `data.live_updates_timestamp` | `aps.event` + `aps.timestamp` |
| Final display time | `live_updates_dismiss_after` (seconds from now) | `aps.dismissal-date` (time) |
| Alert with an update | `"alert": {"title", "body"}` in the content (`{}` is enough) | `aps.alert` |
| Many devices at once | FCM topics | broadcast channels (iOS 18, APNs only) |

`tool/send_push.dart` builds both envelopes (`fcm` and `fcm-ios` commands);
see [testing-remote.md](testing-remote.md) for running it.
