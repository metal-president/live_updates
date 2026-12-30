# Push payload format

The keys and values your server sends to start, update and end live
updates. How to send them is in [Remote updates](remote-updates.md); the
promise about this format is in [Stability](stability.md#push-payload-format).

## Rules

- **One content object.** The content is the same JSON on both platforms:
  the `content-state` of an iOS push, and the `live_updates_content` string
  of an Android data message. Each platform ignores the keys it does not
  use.
- **A push replaces the content.** Send every key that should stay, not
  only the ones that change.
- **Required:** `title`, a string. Every other key is optional.
- **Wrong or unknown values are left out:** a value of the wrong type, or
  an unknown name (such as `"imageShape": "round"`), is ignored as if the
  key were absent. The exceptions are the keys that decide what a locked
  device shows and allows. Of these, a value that is present but wrong does
  not count as absent, but as the one that protects more, as their tables say:
  `requiresUnlock`, `opensApp`, `publicContent` with `keepProgress` and
  `keepTimer`, and `androidLockScreenVisibility`. A `null` protects nothing:
  it counts as an absent key, also for these. An object in a list (a button, a
  metric) that does not decode is left out alone; `steps`, `journey` and
  `endedContent` are left out as a whole. Keys the installed version does not
  know are ignored.
- **Times** are seconds since 1970 (numbers; fractions allowed), except
  where the key or the table says milliseconds: `whenEpochMillis`,
  `timeoutAfterMillis`, `maxDurationMillis` and the `value` of a timer or
  stopwatch metric.
- **Colors** are 32-bit ARGB integers, unsigned (`4294901760` for opaque
  red) or signed as on Android (`-65536`).
- **Pictures:** a push cannot add pictures. The `image` and `extraImages`
  values the plugin stores are file names of pictures the app passed; a
  push that leaves them out shows none.
- **Since** is the first version of live_updates that reads the key. On
  iOS the widget files must be as new as the package (run
  `dart run live_updates:create ios` after each update). Versions before
  0.1.0 are retracted, so 0.1.0 stands for them.

## Envelopes

### iOS (APNs)

Send with the `apns-push-type: liveactivity` header and the topic
`<bundle id>.push-type.liveactivity` ([source][ios-push]). The `aps` object:

| Key | Value |
| --- | --- |
| `timestamp` | When your server sent the push, in seconds since 1970. iOS shows the latest one. |
| `event` | `start`, `update` or `end`. |
| `content-state` | The content object below. |
| `stale-date` | Optional: when the activity becomes stale and shows `endedContent` (seconds since 1970). `endAt` inside `content-state` does not set it. |
| `dismissal-date` | Optional, with `end`: when to remove the ended activity (seconds since 1970; a past time removes it at once). |
| `relevance-score` | Optional: which of the app's activities iOS shows first. `relevanceScore` inside `content-state` is not read from a push. |
| `alert` | `title`, `body` and `sound`: lights up the device. Required with `start`. An [`alert`](#alert) inside `content-state` is not read from a push. |
| `attributes-type` | With `start`: `"LiveUpdatesAttributes"`. |
| `attributes` | With `start`: `{"key": "<your id>"}`, or `{}` for an update without a key. |
| `input-push-token` | Optional, with `start` (iOS 18+): `1` for a push token of the new activity. |
| `input-push-channel` | Optional, with `start` (iOS 18+): a broadcast channel id the new activity joins. |

### Android (data message)

Pass the message's data to `LiveUpdates.handleRemotePayload` (with
Firebase, `live_updates_fcm` does it). All values are strings, as in any
data message:

| Key | Value | Since |
| --- | --- | --- |
| `live_updates_event` | `start`, `update` or `end`. | 0.1.0 |
| `live_updates_id` | Your id for the update; later messages with the same id change the same notification. | 0.1.0 |
| `live_updates_content` | The content object below, as a JSON string. | 0.1.0 |
| `live_updates_dismiss_after` | Optional, with `end`: seconds to keep the final content (at most and by default 4 hours). | 0.1.0 |
| `live_updates_timestamp` | Optional, recommended: when your server sent the message, in seconds since 1970; with it, a late message does not replace a newer one (see [Remote updates](remote-updates.md#android)). | 0.8.0 |

## Content

### Both platforms

| Key | Type | When absent | Since |
| --- | --- | --- | --- |
| `title` | string | required | 0.1.0 |
| `body` | string | no body | 0.1.0 |
| `caption` | string | no caption | 0.5.5 |
| `progress` | number, 0 to 1 | no progress bar | 0.1.0 |
| `timerEnd` | seconds since 1970 | no countdown | 0.1.0 |
| `timerStart` | seconds since 1970 | with `timerEnd`: a countdown without a progress bar; alone: a stopwatch | 0.1.0 |
| `timerPaused` | seconds | a running timer; with it, a paused timer that shows this time | 0.8.0 |
| `icon` | [icon](#icon) | the platform's default icon | 0.1.0 |
| `route` | string | no route in taps | 0.1.0 |
| `imageShape` | `"standard"` or `"circle"` | `"standard"` | 0.7.0 |
| `colorArgb` | color | the default accent; on iOS `tintArgb` wins (iOS reads it since 0.8.0) | 0.1.0 |
| `metrics` | list of up to 3 [metrics](#metric) | none | 0.1.0 |
| `steps` | [steps](#steps) | none | 0.1.0 |
| `journey` | [journey](#journey) | none | 0.1.0 |
| `actions` | list of [buttons](#button) | no buttons | 0.1.0 |
| `extra` | object of strings by key, for custom layouts (a value that is not a string is skipped) | none | 0.1.0 |
| `publicContent` | [public content](#public-content) | the full content on a locked device | 0.2.1 |
| `endAt` | seconds since 1970 | not ended by time | 0.3.0 |
| `endedContent` | [ended content](#ended-content) | the content stays as it is | 0.3.0 |
| `alert` | [alert](#alert) (Android; iOS reads it from the app's calls only) | no alert | 0.1.0 |

### iOS

| Key | Type | When absent | Since |
| --- | --- | --- | --- |
| `tintArgb` | color, or `null` | `colorArgb`; `null` keeps the default accent | 0.1.0 |
| `layout` | `"standard"`, `"timer"`, `"metrics"`, `"stepper"`, `"journey"` or the name of a layout of your own | `"standard"` | 0.1.0 |
| `secondaryRow` | `"metrics"`, `"stepper"` or `"journey"` | no row | 0.5.5 |
| `compactLeading` | [island content](#island-content) | the icon | 0.2.0 |
| `compactTrailing` | [island content](#island-content) | the progress, else the timer, else the title | 0.1.0 |
| `minimal` | [island content](#island-content) | the progress, else the icon | 0.1.0 |
| `expandedLeading` | [island content](#island-content) | the icon | 0.5.7 |
| `expandedTrailing` | [island content](#island-content) | the timer, else the progress | 0.5.5 |
| `lockScreenTrailing` | [island content](#island-content) | the timer (standard layout) | 0.5.5 |
| `iosIcon` | [icon](#icon) | `icon` | 0.2.0 |
| `islandIcon` | [icon](#icon) | the icon | 0.2.0 |
| `backgroundArgb` | color | the system background | 0.1.0 |
| `foregroundArgb` | color | the system text color | 0.1.0 |
| `buttonBackgroundArgb` | color | the system button style | 0.7.2 |
| `buttonForegroundArgb` | color | the system button style | 0.7.2 |
| `buttonBorderArgb` | color | no border | 0.7.5 |
| `buttonBorderWidth` | points, 0.5 to 4 (only with `buttonBorderArgb`) | 1 | 0.7.5 |
| `showThumbnail` | boolean | `true` | 0.5.5 |
| `bodyMaxLines` | 1 to 3 | 2, or 1 with a caption or a secondary row | 0.5.5 |

The defaults in this table are short: the Dart documentation of
`IosLiveUpdateOptions` says what each layout shows without the key.

### Android

| Key | Type | When absent | Since |
| --- | --- | --- | --- |
| `channelId` | string | `"live_updates"` | 0.1.0 |
| `channelName` | string, used when the channel is created | "Live updates" | 0.1.0 |
| `androidSmallIcon` | [icon](#icon), single-color | `icon`, else the default small icon | 0.2.0 |
| `shortCriticalText` | string, shown in full when shorter than 7 characters | none | 0.1.0 |
| `whenEpochMillis` | milliseconds since 1970 | the system's time of the notification | 0.1.0 |
| `showChronometer` | boolean | `false` | 0.1.0 |
| `androidMode` | `"liveUpdate"`, `"ongoing"` or `"classic"` | `"liveUpdate"` | 0.1.0 |
| `androidSeparator` | string, 1 to 10 UTF-16 code units | `" · "` | 0.8.0 |
| `androidLockScreenVisibility` | `"private"` or `"secret"`; `"public"` counts as `"private"`, any other value except `null` as `"secret"` | `"private"` | 0.2.1 |
| `criticalMetric` | index in `metrics` (experimental) | `0` | 0.1.0 |
| `bodySemanticStyle` | [semantic style](#semantic-style) (experimental) | none | 0.1.0 |
| `progressSemanticStyle` | [semantic style](#semantic-style) (experimental) | none | 0.1.0 |
| `progressSegments` | list of [segments](#progress-segment) | one segment | 0.1.0 |
| `progressPoints` | list of [points](#progress-point) | none | 0.1.0 |
| `progressTrackerIcon` | [icon](#icon) | none | 0.1.0 |
| `timeoutAfterMillis` | milliseconds | no timeout | 0.1.0 |
| `maxDurationMillis` | milliseconds from the start; `0` for no limit | 8 hours | 0.3.0 |
| `removeAtEnd` | boolean | `false` | 0.3.0 |
| `removeAtCountdownEnd` | boolean | `true` | 0.4.0 |
| `androidLayout` | name of a layout in `res/layout` (experimental) | the system template | 0.5.0 |
| `androidExpandedLayout` | name of a layout in `res/layout` (experimental) | `androidLayout` | 0.5.0 |

A remote payload never renames a channel: `channelName` names a channel
only when it is created.

## Objects

### Icon

Exactly one of these keys; with several, the first in this order is used.

| Key | Value |
| --- | --- |
| `native` | A drawable on Android, an image of the widget's asset catalog on iOS. |
| `asset` | A Flutter asset; on iOS only one the app stored with `LiveUpdates.preloadIcons`. |
| `symbol` | An SF Symbols name (iOS only). |

### Button

| Key | Value |
| --- | --- |
| `id` | string, required: delivered with the press. When one of several buttons with the same `id` asks for the unlock or opens the app, the others ask for the unlock. Android leaves out a button without one, or whose id (or `live_updates_id`) has half of a surrogate pair alone, such as an emoji cut in two |
| `title` | string, required |
| `opensApp` | boolean, `false` when absent; `"true"` as text counts as `true`. With any other value except `null`, such as `1`, the press does not open the app and asks for the unlock |
| `requiresUnlock` | boolean, `false` when absent; any other value except `null`, such as `1` or `"false"`, counts as `true` |
| `icon` | [icon](#icon) |
| `iosIcon` | [icon](#icon), used instead of `icon` on iOS |
| `androidIcon` | [icon](#icon), used instead of `icon` on Android |

### Metric

Metrics and these keys are stable. Their `semanticStyle` and how Android
17 shows them (`MetricStyle`) are experimental (see
[Stability](stability.md#experimental-apis)).

| Key | Value |
| --- | --- |
| `label` | string, required |
| `type` | one of the metric types below, required |
| `value` | required; depends on the type |
| `unit` | string, for `integer` and `decimal` |
| `fractionDigits` | whole number, for `decimal` |
| `semanticStyle` | [semantic style](#semantic-style) (experimental) |

| `type` | `value` |
| --- | --- |
| `"integer"` | whole number |
| `"decimal"` | number |
| `"text"` | string |
| `"timer"` | the end of the countdown, in **milliseconds** since 1970 |
| `"stopwatch"` | the start, in **milliseconds** since 1970 |
| `"pausedTimer"` | the time left, in **milliseconds** |
| `"pausedStopwatch"` | the time elapsed, in **milliseconds** |

### Steps

| Key | Value |
| --- | --- |
| `labels` | list of strings, the stages in order |
| `current` | whole number, the index of the current stage |

### Journey

| Key | Value |
| --- | --- |
| `from` | string, required |
| `to` | string, required |
| `fromDetail` | string, such as a departure time |
| `toDetail` | string, such as an arrival time |

### Public content

What a locked device shows while it hides sensitive content (see
[Hiding content on the Lock Screen](usage.md#hiding-content-on-the-lock-screen)).
A `publicContent` that does not decode still hides the full content. With an
`endedContent`, from `endAt` on (on iOS from `stale-date`), an iOS device shows
only the `title` of `publicContent`, and Android shows only basic information.

| Key | Value |
| --- | --- |
| `title` | string, required |
| `body` | string |
| `keepProgress` | boolean, `true` when absent; any other value except `null` counts as `false` |
| `keepTimer` | boolean, `true` when absent; any other value except `null` counts as `false` |

### Ended content

Shown from `endAt` on (on iOS from `stale-date`).

| Key | Value |
| --- | --- |
| `title` | string, required |
| `body` | string |
| `icon` | [icon](#icon) |

### Alert

On Android a content with `alert` alerts when it is posted, also from a
data message. On iOS it is read only from the app's own calls: a push
uses `alert` in `aps`.

| Key | Value |
| --- | --- |
| `title` | string |
| `body` | string |
| `sound` | string, the name of a sound file (iOS) |

### Progress segment

| Key | Value |
| --- | --- |
| `length` | whole number, required: the segment's share of the bar |
| `colorArgb` | color |
| `semanticStyle` | [semantic style](#semantic-style), wins over `colorArgb` (experimental) |

### Progress point

| Key | Value |
| --- | --- |
| `position` | number, required: where on the bar |
| `colorArgb` | color |
| `semanticStyle` | [semantic style](#semantic-style), wins over `colorArgb` (experimental) |

### Island content

`"progress"`, `"timer"`, `"title"`, `"body"`, `"caption"`, `"icon"`, or
`"extra:<key>"` for a value of `extra`.

### Semantic style

`"info"`, `"safe"`, `"caution"` or `"danger"` (Android 17, promoted Live
Updates; experimental).

## iOS keys of the app's own calls

The plugin writes these keys for the app's own calls on iOS. iOS does not
read them from a push: send `stale-date` and `relevance-score` in `aps`
instead. Android ignores them (it uses `endAt`).

| Key | Value |
| --- | --- |
| `staleDate` | seconds since 1970 |
| `relevanceScore` | number |

[ios-push]: https://developer.apple.com/documentation/activitykit/starting-and-updating-live-activities-with-activitykit-push-notifications
