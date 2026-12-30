## 0.8.1

- Requires live_updates 0.8.2, which fixes security problems of earlier
  versions. On iOS, run `dart run live_updates:create ios` again, with the
  options you used before. See the
  [changelog of live_updates](https://pub.dev/packages/live_updates/changelog).
  No changes to this package's API.

## 0.8.0

- Requires live_updates 0.8.0.
- **Breaking:** `LiveUpdatesFcm.tokens()` gives `LiveUpdateToken`s of
  live_updates (`LiveUpdateToken`, `LiveUpdateTokenType`) instead of this
  package's `LiveUpdatesToken` and `LiveUpdatesTokenType`, which are
  removed. The fields and token types are the same: rename the types. The
  iOS tokens come from `LiveUpdates.tokens`, so tokens of updates started
  by a push or a schedule are no longer missed.
- **Behavior change:** without `onError`, `LiveUpdatesFcm.listen` prints a
  message that cannot be applied only in debug builds (before, in release
  builds too). The README example no longer prints it.
- Android messages can carry `live_updates_timestamp` (seconds), so the
  app drops messages that arrive late or out of order (handled by
  live_updates).
- With FCM registration tokens, a token that the first `getToken()` call
  returns after a newer one came from `onTokenRefresh` is no longer
  reported, so the server does not keep the older token.
- Docs: `tokens()` says how to store tokens (per device, type and key, or
  `updateId` for a live update started without a key) and that an
  installation ID a subscription already got is not repeated by
  `register()`.
- **Behavior change:** on Android, `handleMessage()` and `handleData()`
  throw a `LiveUpdateException` for a live_updates message that cannot be
  applied (such as an unknown `live_updates_event`, no `live_updates_id`,
  or `live_updates_content` that is missing or not a JSON object), which
  changes nothing; `listen` passes the error to its `onError`. Before, most
  of these returned `false` (handled by live_updates).
- Docs: the example uses only `package:flutter/widgets.dart`, sends
  `live_updates_timestamp`, and is checked by CI. Links point to the new
  guides of live_updates, such as `doc/push-format.md`.

## 0.7.0

- Requires live_updates 0.7.0. No changes to this package's API. Through
  live_updates, a remote `end` on Android now also reports `ended` for an
  update that is no longer shown (if it was started or updated during the
  app's current run), and `live_updates_content` accepts
  `"imageShape": "circle"`.

## 0.6.0

- Requires live_updates 0.6.0. No changes to this package's API or
  behavior.

## 0.5.2

- Docs: when to call `FirebaseMessaging.instance.register()` (README and
  API docs say the same), and Getting started names `firebase_core`. Adds
  the funding link. No code changes; works with live_updates 0.5.0 and
  later 0.5.x.

## 0.5.1

- Docs: "Add the package" is the first step of Getting started. No code
  changes; works with live_updates 0.5.0 and later 0.5.x.

## 0.5.0

- Requires live_updates 0.5.0. No changes in this package; remote payloads
  can now select Android custom layouts (`androidLayout`,
  `androidExpandedLayout`) and fill them with `extra`.

## 0.4.0

- Requires live_updates 0.4.0 (Live Activities from iOS 16.2, so activity
  tokens come from iOS 16.2 too; push-to-start tokens still need iOS 17.2).
- `tokens()` reports a token again when it changes back to an earlier value
  (A, B, A): before, the second A was dropped and the server kept B.

## 0.3.0

- Requires live_updates 0.3.0 (scheduled live updates, `endAt` and
  `endedContent`). Android live updates are now removed after 8 hours by
  default; remote payloads take `maxDurationMillis` (`0` for no limit, see
  docs/server-fcm.md and Upgrading in the live_updates README).
- Docs: turning on installation IDs applies to the whole app: Firebase stops
  issuing registration tokens, so check other SDKs that use them first.

## 0.2.1

- Requires live_updates 0.2.1, so remote payloads can carry `publicContent`
  (content for a locked device that hides sensitive content) and
  `"androidLockScreenVisibility": "secret"` (see docs/server-fcm.md).

## 0.2.0

- Requires live_updates 0.2.0, whose icons are `LiveUpdateIcon` values. In
  remote payloads, icons are objects such as `{"native": "ic_stat"}` (see
  docs/server-fcm.md).

## 0.1.3

- Requires live_updates 0.1.3, so apps can target iOS 15.0. Below iOS 17.2,
  `tokens()` reports only the Firebase tokens (no Live Activity tokens).
- Docs: the token table marks the `activity` token as iOS 17.2+.

## 0.1.2

- Docs: Firebase does not issue registration tokens while installation IDs
  are turned on, so `tokens(includeRegistrationToken: true)` reports an error
  for that token in this setup. The README, dartdoc and a code comment now
  say so (no behavior change).
- Docs: the token table lists Android and iOS instead of "all", and says that
  Live Activity messages also need a target (`message.fid`, or
  `message.token` with the legacy registration token).
- Docs: README notes that Firebase Cloud Messaging can lower the priority of
  high priority messages that show nothing to the user, and that iOS Live
  Activity pushes count toward a per-hour budget.

## 0.1.1

- Docs: README adds getting started steps, including turning on Firebase
  Installation IDs (Android manifest and iOS Info.plist keys) that
  `LiveUpdatesFcm.tokens()` needs, the notification permission, the imports
  of the example and which tokens each platform needs.

## 0.1.0

- `LiveUpdatesFcm.listen(onError:)`: a live_updates message that cannot be
  applied is reported instead of becoming an uncaught error.
- Requires live_updates 0.1.0.

## 0.0.6

- Docs: clearer iOS description and content keys.
- Requires live_updates 0.0.6.

## 0.0.5

- `LiveUpdatesToken.key`: activity tokens carry the update's key, so a server
  can find the iOS token for the id it uses on Android.
- Example for pub.dev, package topics.
- Requires live_updates 0.0.5.

## 0.0.4

- Requires live_updates 0.0.4 (timers, Android progress stages, timeout
  and alerts).

## 0.0.3

- Requires live_updates 0.0.3 (iOS 18 broadcast, background button
  handler, Android 17 metrics).

## 0.0.2

- `LiveUpdatesFcm.tokens()`: one stream with every token your server needs —
  the Firebase Installation ID (or, opt-in, the legacy registration token)
  and, on iOS, push-to-start and per-activity Live Activity push tokens.
- Requires live_updates 0.0.2.

## 0.0.1

- Initial release: forwards FCM data messages to `LiveUpdates.handleRemotePayload`.
