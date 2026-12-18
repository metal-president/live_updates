# Testing code that uses live_updates

`package:live_updates/testing.dart` has `FakeLiveUpdates`, an in-memory
backend for `LiveUpdates`. With it, unit and widget tests run without a
device: they check what your code shows and simulate what the user, the
system and your server do.

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/testing.dart';

Future<void> trackOrder(String orderId) => LiveUpdates.startOrUpdate(
  orderId,
  LiveUpdateContent(title: 'Preparing', route: '/orders/$orderId'),
);

void main() {
  late FakeLiveUpdates fake;

  setUp(() {
    fake = FakeLiveUpdates()..install();
    addTearDown(fake.uninstall);
  });

  test('shows the order on the Lock Screen', () async {
    await trackOrder('order-1');

    expect(fake.byKey('order-1')?.content.title, 'Preparing');
    expect(fake.calls.single.method, 'startOrUpdate');
  });

  test('opens the order when the user taps it', () async {
    await trackOrder('order-1');

    // A tap made before the app listens reaches the first listener.
    fake.simulateTap(fake.byKey('order-1')!.id);

    final tap = await LiveUpdates.onTap.first;
    expect(tap.key, 'order-1');
    expect(tap.route, '/orders/order-1');
  });

  test('opens the order the user launched the app with', () async {
    await trackOrder('order-1');
    fake.simulateLaunchTap(fake.byKey('order-1')!.id);

    expect((await LiveUpdates.launchTap())?.key, 'order-1');
  });
}
```

In widget tests, events from `simulate*` reach your widgets
asynchronously: call `await tester.pumpAndSettle()` (or `pump()` twice)
after each one before you check the screen.

```dart
testWidgets('the order screen opens on a tap', (tester) async {
  await trackOrder('order-1');
  await tester.pumpWidget(const MyApp()); // listens to LiveUpdates.onTap
  fake.simulateTap(fake.byKey('order-1')!.id);
  await tester.pumpAndSettle();
  expect(find.text('Order order-1'), findsOneWidget);
});
```

## What the fake keeps

The fake keeps the live updates and schedules that your code creates, by
the rules both platforms share (where they differ, by Android's, which are
stricter), so `LiveUpdates.active()`, `find()`,
`stateOf()`, `scheduled()` and `LiveUpdate.state()` answer as on a device:

- `startOrUpdate` with a running key updates it; one that ended is
  replaced; one the user dismissed stays hidden (`startOrUpdate` returns
  `null`) until the app ends it or calls `endAll(forgetDismissed: true)`.
- `end` keeps the update as `LiveUpdateState.ended`;
  `dismissAfter: Duration.zero` and `endAll` remove it (its state becomes
  `null`). Ending an update the user dismissed removes it and leaves its
  content as it was; `endAll(forgetDismissed: true)` removes it too, so
  `startOrUpdate` shows its key again, while `endAll()` leaves it.
- `update` throws a `LiveUpdateException` with `LiveUpdateFailure.ended`
  once the update has ended or the user dismissed it.
- Content whose `endAt` has passed when it is shown is
  `LiveUpdateState.stale`; new content with a later (or no) `endAt` makes
  it active again.
- `schedule` with a time that is not in the future shows the update now.
  With `LiveUpdatePush.channel` it throws a `LiveUpdateException`
  (`unsupported`), as on iOS. Pass `clock` (a `DateTime Function()`) to
  the constructor to set what "now" is. The fake reads it only when
  content is shown or a schedule is made or moved, so moving its time
  forward changes nothing by itself. To test what happens later, call
  `simulateState(id, LiveUpdateState.stale)` (the update reaches `endAt`)
  or `simulateScheduleDue(key)` (a schedule's time comes).

Ids are opaque (`fake-1`, ...) and differ from keys, as on iOS (on
Android a keyed update's id is its key), so find keyed updates by key.

Inspect them with `liveUpdates`, `byId`, `byKey` and `schedules`. Each
`FakeLiveUpdate` has its current `content`, every content shown
(`contents`), its `state` and how it was ended (`finalContent`,
`dismissAfter`).

`calls` lists the calls your code made, oldest first, each as a
`FakeLiveUpdatesCall` with a `method` and its `arguments` by name. Queries
such as `isSupported`, `active` or `find` are not recorded.
`callsTo('update')` filters them and `clearCalls()` forgets them. The
names below do not change in minor releases:

| Call in your code | `method` | `arguments` |
| --- | --- | --- |
| `LiveUpdates.start` | `start` | `content`, `push` |
| `LiveUpdates.startOrUpdate` | `startOrUpdate` | `key`, `content`, `push` |
| `LiveUpdate.update` | `update` | `id`, `content` |
| `LiveUpdate.end` | `end` | `id`, `finalContent`, `dismissAfter` |
| `LiveUpdates.remove` | `cancelScheduled` (unless `includeScheduled: false`), then `end` with `dismissAfter: Duration.zero` for each update shown with the key | as for those |
| `LiveUpdates.endAll` | `cancelAllScheduled` (unless `includeScheduled: false`), then `endAll` | `forgetDismissed` (for `endAll`) |
| `LiveUpdates.schedule` | `schedule` | `key`, `content`, `at`, `push`, `android` |
| `ScheduledLiveUpdate.reschedule` | `reschedule` | `key`, `at`, `content` |
| `LiveUpdates.cancelScheduled`, `ScheduledLiveUpdate.cancel` | `cancelScheduled` | `key` |
| `LiveUpdates.cancelAllScheduled` | `cancelAllScheduled` | none |
| `LiveUpdates.requestPermission` | `requestPermission` | none |
| `LiveUpdates.openSettings` | `openSettings` | none |
| `LiveUpdates.openExactAlarmSettings` | `openExactAlarmSettings` | none |
| `LiveUpdates.diagnose` | `diagnose` | `androidChannelId` |
| `LiveUpdates.preloadIcons` | `preloadIcons` | `assets` |
| `LiveUpdates.handleRemotePayload` | `handleRemotePayload` | `data` |
| `LiveUpdates.setBackgroundActionHandler` | `setBackgroundActionHandler` | `dispatcher`, `handler` |

```dart
expect(
  fake.callsTo('startOrUpdate').single.arguments['push'],
  LiveUpdatePush.token,
);
```

## Simulating events

| Method | Stands in for | Reported on |
| --- | --- | --- |
| `simulateTap(id)` | The user taps an update while the app runs | `LiveUpdates.onTap` |
| `simulateLaunchTap(id)` | The user launches the app by tapping an update | `LiveUpdates.launchTap()` |
| `simulateAction(updateId, actionId)` | The user presses a button | `LiveUpdates.onAction`, `LiveUpdate.actions` |
| `simulateState(id, state)` | The user dismisses it, or it becomes stale | `LiveUpdate.states` |
| `simulateRemoteStart(content, key:)` | Push-to-start or a remote payload | `LiveUpdates.onStarted`* |
| `simulateScheduleDue(key)` | The time of a schedule comes | `LiveUpdates.onStarted`* |
| `simulatePushToken(id, LiveUpdatePushToken(value))` | iOS issues a push token (needs `LiveUpdatePush.token`, the default for remote starts) | `LiveUpdate.pushTokens`, `LiveUpdates.tokens` |
| `simulatePushToStartToken(LiveUpdatePushToken(value))` | iOS issues a push-to-start token | `LiveUpdates.pushToStartTokens`, `LiveUpdates.tokens` |

\* Only when a new update is shown: a running update with the same key is
updated instead. A remote start also shows a key the user dismissed; a
schedule does not.

`simulateAction` only accepts a button of a running update (one of its
`content.actions`), not of a stale one with `endedContent` (shown without
buttons), and returns `false` when no listener takes the press.
As on a device, the press then goes to the background action handler when
the app registered one (`backgroundActions`); otherwise, while the only
listeners that want it are paused (such as an `await for` loop busy with
the previous press), and always for a button that opens the app
(`opensApp`), it is queued (`queuedActions`) and goes to the first
listener that takes it, before later presses. Only the
latest 5 presses of an update's buttons that open the app wait, and they
are dropped when the update is no longer shown. At most the latest 100
presses wait in all, none longer than a day. The fake does not run the
background handler: test it by calling it with a `LiveUpdateActionEvent`.

`simulateState` reports only changes. An update that ended or was
dismissed cannot become active or stale again, and a dismissed one stays
dismissed. Dismissing an update that ended removes it (its state becomes
`null`), as on Android.

## Device settings and failures

Set these fields to test how your code reacts:

- `supported`, `permissionGranted`: `isSupported()` returns `supported`,
  and `requestPermission()` returns `supported && permissionGranted`.
  They do not stop `start` from showing an update; use `failure` for
  that.
- `promotedNotificationsAllowed`: `canPostPromotedNotifications()`, and
  `isPromoted()` of every running update (not of a stale one with
  `endedContent`, which has the ended look).
- `schedulingSupported`, `exactAlarmsAllowed`: `canSchedule()` (when
  `false`, `schedule` throws with `LiveUpdateFailure.unsupported`) and
  `canScheduleExactly()`.
- `canOpenSettings`: what `openSettings()` and `openExactAlarmSettings()`
  return.
- `diagnostics`: what `diagnose()` returns.

`failure` makes one of the recorded calls (see `calls`) throw; queries
such as `active()` answer from the fake's state and the fields above:

```dart
fake.failure = (call) => call.method == 'start'
    ? const LiveUpdateException('off', reason: LiveUpdateFailure.disabled)
    : null;
```

## Stability

These members of `FakeLiveUpdates`, and the classes they give, do not
change in minor releases, nor do the `method` and `arguments` names of
`calls` listed above:

- Setup: `FakeLiveUpdates(clock:)`, `install()` and `uninstall()`.
- Settings: `supported`, `permissionGranted`,
  `promotedNotificationsAllowed`, `schedulingSupported`,
  `exactAlarmsAllowed`, `canOpenSettings`, `diagnostics` and `failure`.
- Calls: `calls`, `callsTo`, `clearCalls` and `FakeLiveUpdatesCall`.
- State: `liveUpdates`, `byId`, `byKey`, `schedules`, `queuedActions`,
  `backgroundActions`, `hasBackgroundActionHandler`, `FakeLiveUpdate` and
  `FakeScheduledLiveUpdate`.
- Events: the `simulate...` methods above.

`FakeLiveUpdates` also implements the plugin's platform interface (the
methods `LiveUpdates` calls, such as `start` or `takeQueuedAction`). Those
are not covered: they change with that interface, also in minor releases.
Call the package's API (`LiveUpdates`, `LiveUpdate`) in tests instead.

## Limits

The fake does not model platform limits (such as how many Live Activities
may run, or whether Android promotes an update), Android's `maxDuration`,
`timeoutAfter` and `removeAtEnd`, layouts or how content looks. Check
those on a device; approximate previews (`package:live_updates/preview.dart`),
`LiveUpdateContent.check()` and `LiveUpdates.diagnose()` help find many
problems before that.

`handleRemotePayload` only reports whether the data is a live_updates
message (one with `live_updates_event`), as Android does (iOS always
returns `false`), without applying it. As on Android, it throws a
`LiveUpdateException` for such a message that cannot be applied: an event
other than `start`, `update` or `end`, no `live_updates_id`, `start` or
`update` without `live_updates_content`, or content that is not a JSON
object.
