# Recipes

Common uses of live updates, each built only from `LiveUpdateContent` and
the built-in layouts (no layout of your own). The code is in the example
app, one file per recipe in
[`example/lib/recipes/`](../example/lib/recipes/), and each one can be
tried on the example app's **Samples** screen.

Each file has a function that builds the content from the state of your app,
such as `deliveryContent(stage: ..., eta: ...)`: copy it into your app and
change the texts and icons. The `Recipe` class next to it only fakes the
state for the Samples screen, where **Next** moves the state on as an event
of your app would.

| Recipe | iOS layout | What it shows | What it changes |
| --- | --- | --- | --- |
| [Delivery](../example/lib/recipes/delivery.dart) | `stepper` | the stages of the order; a countdown to the arrival in the Dynamic Island and on Android | a new stage; "Delivered" with an alert |
| [Ride](../example/lib/recipes/ride.dart) | `journey` | pickup and destination, the vehicle in the caption, Call and Cancel buttons | the trip starts (alert) and goes on |
| [Cooking timer](../example/lib/recipes/cooking_timer.dart) | `metrics` | the time left and the current step | Pause and Resume buttons |
| [Parking](../example/lib/recipes/parking.dart) | `timer` | a large countdown to the end of the paid time | a button that adds 30 minutes |
| [Workout](../example/lib/recipes/workout.dart) | `metrics` | time, distance, heart rate | more distance; Pause, Resume and Finish buttons |
| [Match score](../example/lib/recipes/match_score.dart) | `metrics` | both scores, the period in the caption, the score in the Dynamic Island | a goal (alert), the next period |
| [Train trip](../example/lib/recipes/train_trip.dart) | `journey` | the stations with their times, the platform and seat in the caption | departure, a delay, the arrival |

## What they have in common

- **Let the system count.** Countdowns and stopwatches are a
  `LiveUpdateTimer` or a timer metric, so nothing is posted every second.
  A paused timer is `LiveUpdateTimer.paused`, or a
  `LiveUpdateMetric.pausedTimer` or `pausedStopwatch` in the metrics.
- **Show each value once.** Android shows the body next to the metrics,
  so a body that repeats a metric shows it twice. For a short value in the
  Dynamic Island only, use `extra` with `IosIslandContent.extra`, as the
  match score does.
- **Post only what changes.** A new stage, a new estimate or a goal is one
  call to `LiveUpdates.startOrUpdate` with the same key. Fewer updates
  also mean fewer pushes when a server sends them (see
  [Platform guidelines and limits](platform-limits.md)).
- **Alert only for what the user must notice**, such as "Your order is
  here" or a goal: set `alert` on that one post, not on the others.
- **Show what happens at the end without the app.** `endAt` with
  `endedContent` switches the update to "Should have arrived", "Ready" or
  "Expired" even if the app is not running (on Android on time only with
  exact alarms; see [Ending at a time](usage.md#ending-at-a-time)). It
  makes no sound; for an alarm, also schedule a notification or send a
  push.
- **Keep the session short.** iOS ends a Live Activity after 8 hours, and
  Android removes a live update after 8 hours by default
  (`AndroidLiveUpdateOptions.maxDuration`; see
  [Platform guidelines and limits](platform-limits.md)).
- **Do not rely on buttons alone.** iOS 16.x shows no buttons (they need
  iOS 17), so keep the same actions in the app.
- **Handle buttons in the background too.** The example handles the
  recipes' buttons only while it is in the foreground. A real app also
  handles them in the background action handler
  (`LiveUpdates.setBackgroundActionHandler`), with its state kept in its
  own storage, because that handler runs in a separate isolate.
- **Check the content in tests.** The example's
  [`test/recipes_test.dart`](../example/test/recipes_test.dart) runs
  `check()` on every state of every recipe.

Android shows the same content in its own way: see the table in
[Layouts](layouts.md#layouts) for how each layout's data appears there.
