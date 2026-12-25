# Layouts and platform options

The five built-in layouts, the options that adjust them, and the options
of one platform.

## Layouts

Describe what the update is about, then choose how the iOS Lock Screen shows
it with `IosLiveUpdateOptions.layout`. The data is shared: Android uses the
same fields in its own way, so one content serves both platforms.

```dart
LiveUpdateContent(
  title: 'Order #1234',
  body: 'On the way',
  progress: 0.6,
  timer: LiveUpdateTimer.countdown(eta),
  metrics: [
    LiveUpdateMetric.timer('Arrives in', eta),
    LiveUpdateMetric.decimal('Distance', 1.2, unit: 'km'),
  ],
  steps: const LiveUpdateSteps(
    ['Ordered', 'Preparing', 'On the way', 'Delivered'],
    current: 2,
  ),
  journey: const LiveUpdateJourney(from: 'Shop', to: 'Home', toDetail: '18:30'),
  ios: const IosLiveUpdateOptions(layout: IosLiveUpdateLayout.stepper),
);
```

| Layout | iOS Lock Screen | Data | Android |
| --- | --- | --- | --- |
| `standard` (default) | image, title, body, progress bar | `progress` | progress bar |
| `timer` | a large countdown or stopwatch | `timer` | chronometer (removed when a countdown ends) |
| `metrics` | up to three labeled values | `metrics` | Android 17 `MetricStyle` (not in `classic`); otherwise number and text metrics in the text |
| `stepper` | stages as dots, the current one highlighted | `steps` | Android 16+ progress segments and points; "2/4 Preparing" in the text |
| `journey` | from and to with the progress between them | `journey`, `progress` | "Shop → Home" in the text |

Similar content on each platform (the example app; iOS 27 Lock Screen,
Android 17 notification shade):

| Layout | iOS | Android Live Update | Android ongoing notification |
| --- | --- | --- | --- |
| `standard` | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/ios_standard.png" alt="iOS standard layout" width="260"> | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/android_live_update_standard.png" alt="Android Live Update with standard data" width="260"> | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/android_classic_standard.png" alt="Android ongoing notification with standard data" width="260"> |
| `timer` | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/ios_timer.png" alt="iOS timer layout" width="260"> | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/android_live_update_timer.png" alt="Android Live Update with timer data" width="260"> | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/android_classic_timer.png" alt="Android ongoing notification with timer data" width="260"> |
| `metrics` | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/ios_metrics.png" alt="iOS metrics layout" width="260"> | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/android_live_update_metrics.png" alt="Android Live Update with metrics data" width="260"> | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/android_classic_metrics.png" alt="Android ongoing notification with metrics data" width="260"> |
| `stepper` | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/ios_stepper.png" alt="iOS stepper layout" width="260"> | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/android_live_update_stepper.png" alt="Android Live Update with stepper data" width="260"> | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/android_classic_stepper.png" alt="Android ongoing notification with stepper data" width="260"> |
| `journey` | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/ios_journey.png" alt="iOS journey layout" width="260"> | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/android_live_update_journey.png" alt="Android Live Update with journey data" width="260"> | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/layouts/android_classic_journey.png" alt="Android ongoing notification with journey data" width="260"> |

Android has no layout setting; it shows the data that the content carries.
The Live Update column is `AndroidLiveUpdateMode.liveUpdate` when the
system promotes the notification; metrics use
`MetricStyle` only on Android 17. The ongoing notification column is
`AndroidLiveUpdateMode.classic`, which is also what Android 15 and earlier
show (see [Android display modes](#android-display-modes)).

A layout whose data is missing falls back to `standard`. The expanded Dynamic
Island shows the metrics, steps or journey of the chosen layout in place of
the body (there is no room for both), and buttons stay at the bottom of every
layout. The layout can change with each update. To add a caption or a
metrics, stepper or journey row under the standard layout, or to change what
shows next to the title, see
[Adjusting the built-in layouts](#adjusting-the-built-in-layouts). For a
layout of your own, see [Custom layouts](custom-layouts.md).

## Adjusting the built-in layouts

Before writing a layout of your own, check whether these options cover it.
All of them are optional and leave the built-in layouts as they are when
unset. The generated widget files draw them: after updating live_updates,
run `dart run live_updates:create ios` again (it keeps the files that are
yours to edit). Older widget files ignore the options, and
[`LiveUpdates.diagnose()`](../README.md#when-nothing-appears) reports them.
`expandedLeading` also needs a change in your layout file: see
[Upgrading the layout file](ios-setup.md#upgrading-the-layout-file).

```dart
LiveUpdateContent(
  title: 'Order #1234',
  body: 'On the way',
  caption: '2 items, paid',
  progress: 0.6,
  timer: LiveUpdateTimer.countdown(eta),
  metrics: const [
    LiveUpdateMetric.decimal('Distance', 2.4, unit: 'km'),
    LiveUpdateMetric.integer('Stops', 2),
  ],
  ios: const IosLiveUpdateOptions(
    secondaryRow: IosLiveUpdateRow.metrics,
    expandedTrailing: IosIslandContent.progress,
  ),
);
```

| Option | iOS | Android |
| --- | --- | --- |
| `LiveUpdateContent.caption` | One more line below the body, in a smaller font. Shown in the standard layout and the headers of the other layouts; with the standard or timer layout and no secondary row, also in the expanded Dynamic Island. `IosIslandContent.caption` puts it in a Dynamic Island area or next to the title. | On Android 16+ (Live Update and ongoing modes), it follows the body on the line below the title, as on iOS, and the steps, journey and metrics as text follow it ("On the way · 2 items, paid · 2/4 Preparing"), joined by `AndroidLiveUpdateOptions.separator` (default " · "; 1 to 10 UTF-16 code units, so an emoji counts as two or more). Android shows the sub text above the body, in the header or on a line of its own ([source][android-notification-header], [source][android-metric-style]), so it is not used there. The collapsed notification shows one line, so a long body can cut off what follows; expanded, the text wraps (to fewer lines with a progress bar). Without a body the caption comes first. Android 17 `MetricStyle` shows no notification text, so with it the caption is the sub text, in the header line of a Live Update ([source][android-metric-style]). In classic mode and on Android 15 and earlier, the collapsed notification shows the same one line, and the expanded notification shows each part on a line of its own. A custom layout shows it in `live_update_caption`. |
| `IosLiveUpdateOptions.secondaryRow` | The metrics, stepper or journey as a row below the standard layout (or the header of the timer layout), above the buttons. | Not available: Android already shows the metrics, steps and journey (as text after the body and the caption, progress segments or Android 17 `MetricStyle`). |
| `IosLiveUpdateOptions.expandedLeading` | What the leading side of the expanded Dynamic Island shows (default: the icon). Needs layout version 2 ([Upgrading the layout file](ios-setup.md#upgrading-the-layout-file)). | Not available (no Dynamic Island). |
| `IosLiveUpdateOptions.expandedTrailing` | What the trailing side of the expanded Dynamic Island shows (default: the timer, else the progress in percent). | Not available (no Dynamic Island). |
| `IosLiveUpdateOptions.lockScreenTrailing` | What the standard layout shows next to the title (default: the timer). | Not available: live_updates uses the system notification templates (the timer is the notification's chronometer). |
| `IosLiveUpdateOptions.showThumbnail` | `false` hides the image or icon on the Lock Screen. | Not available: the large icon is `image`, so leave out `image` instead. |
| `LiveUpdateContent.imageShape` | `circle` cuts the Lock Screen thumbnail and the Dynamic Island icon to a circle when they show a picture ([Images](usage.md#images)). | `circle` cuts the large icon to a circle. |
| `IosLiveUpdateOptions.bodyMaxLines` | Lines of the body in the standard layout, 1 to 3 (default 2, or 1 with a caption or a secondary row). When set, also the most lines of the body in the expanded Dynamic Island (where the default is no limit, 2 with a caption below it, or 1 with buttons and a caption or the progress bar). | Not available: live_updates uses the system notification templates. |
| `IosLiveUpdateOptions.buttonBackgroundColor`, `buttonForegroundColor`, `buttonBorderColor`, `buttonBorderWidth` | The fill, the text color and the border of the buttons, on the Lock Screen and in the expanded Dynamic Island ([Colors and the Dynamic Island](#colors-and-the-dynamic-island)). | Not available: the system draws the buttons. |

- **Height:** the standard layout with a caption, a metrics row and two
  buttons just fits the Lock Screen height limit (see
  [Platform limits](platform-limits.md)) at the default text size. With a
  secondary row, keep the other parts short and prefer `bodyMaxLines: 1`.
  Check the [Xcode previews](previews.md#xcode-previews) and a device with larger
  text.
- **Fallbacks:**
  - `secondaryRow` adds a row only to the standard and timer layouts, and
    only when its data is set. With `IosLiveUpdateRow.journey`, the
    standard layout leaves out its own progress bar.
  - A `compactLeading`, `compactTrailing`, `minimal`, `expandedLeading`,
    `expandedTrailing` or `lockScreenTrailing` choice whose data is missing
    shows the default.
  - `expandedLeading` and `expandedTrailing` ignore `IosIslandContent.title`,
    which the center shows. A body or caption chosen there is left out
    below, and so is the progress bar while the progress ring is chosen
    there. When `expandedTrailing` is not set (or its data is missing), the
    trailing side does not repeat a timer or progress that `expandedLeading`
    shows: it shows the other one, or nothing.
  - `lockScreenTrailing` applies to the row of the standard layout; the
    timer, metrics, stepper and journey layouts ignore it. It ignores
    `IosIslandContent.title` and `IosIslandContent.progress`, which the row
    already shows; any other choice replaces the timer. A body or caption
    chosen there moves next to the title.
  - The `publicContent` and `endedContent` views always show the standard
    row, and with it the `lockScreenTrailing` choice, whatever the layout,
    with their own data: the public view shows an icon choice, a body
    choice when `publicContent` has a body and a timer choice with
    `keepTimer` (never a caption or extra value), and the ended view only a
    body choice.
  - [`check()`](previews.md#check-content-in-tests) reports a row or choice that is
    not shown.
- **Hidden and ended content:** like the body, the caption shows on the
  Lock Screen unless the system hides sensitive content there; then a
  `publicContent` is shown without the caption and the secondary row. From
  `endAt` on, `endedContent` has neither. `showThumbnail` and `bodyMaxLines`
  still apply there.
- **Android:** Live Updates allow only system templates and no custom
  views ([source][android-live-update]), so the caption goes into their
  text.

## Platform-specific options

Options for one platform only, beyond the shared fields used in
Usage. Everything above works without them.

### Colors and the Dynamic Island

`LiveUpdateContent.color` sets the accent on both platforms: on iOS the
progress, buttons, timer and Dynamic Island keyline, on Android the accent
color of the notification. `IosLiveUpdateOptions.color` and
`AndroidLiveUpdateOptions.color` take precedence on their platform, as the
platform icons do. `IosLiveUpdateOptions(backgroundColor: ...,
foregroundColor: ...)` sets the Lock Screen background and its text color.
`buttonBackgroundColor`, `buttonForegroundColor` and `buttonBorderColor`
style the buttons (see below).

- **Choose an accent that reads well on dark and on light backgrounds:**
  the same activity can appear on both. The Dynamic Island is always black,
  while the Lock Screen card follows the system: in our tests on iOS 27
  (device and simulator) it was black in Light and Dark Mode alike, but
  Apple's guidelines describe a light background in Light Mode, which other
  versions or setups (such as iOS 16) may show. The template's text uses the
  system colors, so only colors you set need checking. Aim for a contrast
  ratio of at least 4.5:1 against black and against white; 3:1 is the
  minimum for bold text and for text of 18 points or more
  ([source][ios-hig-accessibility]). Only colors of middle lightness reach
  4.5:1 against both, and none goes much past it (`0xFF4466FE` is about
  4.6:1); where no such color fits, use the color for bold or large text,
  which needs 3:1.
- With a custom background, set the text color too, for example
  `backgroundColor: Color(0xFFFFFFFF), foregroundColor: Color(0xFF000000)`.
- While the Always-On display dims the Lock Screen, the system colors are
  used (except for the button colors below).

Give the buttons colors of their own, on the Lock Screen and in the
expanded Dynamic Island:

```dart
const LiveUpdateContent(
  title: 'Order #1234',
  actions: [
    LiveUpdateAction(id: 'cancel', title: 'Cancel', requiresUnlock: true),
  ],
  ios: IosLiveUpdateOptions(
    buttonBackgroundColor: Color(0xFFD32F2F), // fills the buttons
    buttonForegroundColor: Color(0xFFFFFFFF), // their text and SF Symbols
    buttonBorderColor: Color(0xFFFFFFFF), // a border along their edge
    buttonBorderWidth: 1.5, // in points, 0.5 to 4 (default 1)
  ),
);
```

- Without `buttonBackgroundColor` the buttons keep the light fill of the
  accent. Without `buttonForegroundColor` their text is white on a
  `buttonBackgroundColor` (so set it with a light background), else the
  accent color. With `buttonBorderColor` they get a border and the shape
  of a capsule (as iOS 26 and later draws them anyway); without it they
  have no border, as before. These apply to every button of the content.
- For buttons that show only a border, make the fill fully transparent:
  `buttonBackgroundColor: Color(0x00000000)` with `buttonBorderColor`.
  Their text then takes the border color unless `buttonForegroundColor` is
  set (the accent without a border).
- They stay while the Always-On display dims the Lock Screen, where the
  system may adapt colors ([source][ios-hig-lock-screen]); check the
  buttons on a device with an Always-On display. Without
  `buttonBackgroundColor` (or with a fully transparent one),
  `buttonForegroundColor` and the border give way to the system style
  there, like the card around it.
- These need the widget files of this version: run
  `dart run live_updates:create ios` again after updating (older files
  ignore them, and [`diagnose()`](../README.md#when-nothing-appears) reports that).
- Android ignores them: notification buttons have no color or border
  setting ([source][android-action-builder]) and a Live Update must not be
  colorized ([source][android-live-update]), so the system picks the
  button colors.

Choose what the small Dynamic Island areas show:

```dart
const LiveUpdateContent(
  title: 'Flight 123',
  extra: {'gate': 'B12'},
  ios: IosLiveUpdateOptions(
    compactLeading: IosIslandContent.timer,           // default: icon
    compactTrailing: IosIslandContent.extra('gate'), // or progress, title, body, caption
    minimal: IosIslandContent.progress,               // or icon, ...
  ),
);
```

If the chosen content is missing (such as `progress` without a progress), the
default is shown. Text is left out when the island is narrow, for example in
landscape on iOS 27, and the timer gives way to the progress ring (nothing
without a progress). The minimal island has no room for the timer's digits:
there `timer` shows the progress ring, else the icon. These options need the Dynamic Island building blocks
in your layout file; if yours lacks them, see [Upgrading](ios-setup.md#upgrading).

### Android display modes

`AndroidLiveUpdateOptions.mode` chooses how Android 16 and later show the
update (older versions always show a regular ongoing notification with a
progress bar):

| Mode | Android 16+ look | Promoted to a Live Update |
| --- | --- | --- |
| `liveUpdate` (default) | `ProgressStyle` / Android 17 `MetricStyle` | requested |
| `ongoing` | `ProgressStyle` / Android 17 `MetricStyle` | no |
| `classic` | the same as Android 15 and earlier | no |

Use `liveUpdate` only for activities that fit Android's Live Update guidance,
`ongoing` for other activities that benefit from the richer progress, and
`classic` for the same look on every version (the body is always shown,
metrics are added to the text, and segments, points and semantic colors are
not used).

### Android progress stages and timeout

```dart
LiveUpdateContent(
  title: 'Order #1234',
  progress: 0.6,
  android: const AndroidLiveUpdateOptions(
    // Android 16+: preparing, on the way, delivered (relative lengths).
    progressSegments: [
      AndroidProgressSegment(1),
      AndroidProgressSegment(2),
      AndroidProgressSegment(1),
    ],
    progressPoints: [AndroidProgressPoint(.25), AndroidProgressPoint(.75)],
    progressTrackerIcon: LiveUpdateIcon.native('ic_courier'), // see Icons
    // Removed after 2 hours even if the app never ends it.
    timeoutAfter: Duration(hours: 2),
  ),
);
```

- `progress` still runs from 0 to 1 over the whole bar. Segments, points and
  the tracker icon need it (or `steps`); explicit segments and points take
  precedence over those made from `steps`.
- Below Android 16 segments, points and the tracker icon are ignored. On
  Android 17 `metrics` replace the progress bar.
- `timeoutAfter` counts from the latest post.

### Android 17 metrics and semantic colors

How Android 17 shows metrics, `criticalMetric` and the semantic styles are
experimental: they may change in a minor version (see
[Stability](stability.md#experimental-apis)).

On Android 17 a Live Update with `metrics` (see [Layouts](#layouts)) shows
them with `MetricStyle` instead of the progress bar. Timers and stopwatches
are counted by the system, so they keep running between updates.
`criticalMetric` picks the one that may appear in the status bar chip.
Android's guide asks for metric labels of 10 characters or fewer
([source][android-metric-style]).

While metrics are set, Android 17 does not show the body text
([source][android-metric-style]), so put anything users must read in the
title, the `caption` (shown in the header line there) or a
`LiveUpdateMetric.text`.

Semantic styles let Android color the body text, the progress bar or a metric
by meaning (info, safe, caution, danger); the system picks the colors and
applies them to promoted Live Updates on Android 17. Set them with
`AndroidLiveUpdateOptions.bodySemanticStyle` and `progressSemanticStyle`, and
`semanticStyle` on `LiveUpdateMetric`, `AndroidProgressSegment` and
`AndroidProgressPoint`. They are ignored on older versions. The same keys
work in remote payloads (see
[docs/testing-remote.md](https://github.com/metal-president/live_updates/blob/main/docs/testing-remote.md)).

[android-notification-header]: https://developer.android.com/design/ui/mobile/guides/home-screen/notifications#notification-header
[ios-hig-lock-screen]: https://developer.apple.com/design/human-interface-guidelines/live-activities#Lock-Screen-presentation
[ios-hig-accessibility]: https://developer.apple.com/design/human-interface-guidelines/accessibility#Vision
[android-live-update]: https://developer.android.com/develop/ui/views/notifications/live-update
[android-metric-style]: https://developer.android.com/develop/ui/views/notifications/metric-style
[android-action-builder]: https://developer.android.com/reference/android/app/Notification.Action.Builder
