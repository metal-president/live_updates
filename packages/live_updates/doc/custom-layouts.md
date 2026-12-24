# Custom layouts

The built-in layouts cover common cases. For a design of your own, draw the
iOS widget in SwiftUI and the Android notification with XML layouts. Both
are filled from the same `LiveUpdateContent`, including two fields meant
for custom layouts: `extra` (text by key, which the Dynamic Island can also
show) and `extraImages` (pictures by key). Android custom layouts are
experimental: they may change in a minor version (see
[Stability](stability.md#experimental-apis)).

```dart
LiveUpdateContent(
  title: 'Order #1234',
  body: 'On the way',
  progress: 0.6,
  timer: LiveUpdateTimer.countdown(eta),
  image: const LiveUpdateImage.asset('assets/parcel.png'),
  extra: const {'distance': '1.2 km', 'stops': '2'},
  extraImages: const {
    'courier': LiveUpdateImage.asset('assets/courier.png', maxDimension: 96),
  },
  ios: const IosLiveUpdateOptions(layout: IosLiveUpdateLayout.custom('delivery')),
  android: const AndroidLiveUpdateOptions(
    // Experimental: may change in a minor version (see Stability).
    // ignore: experimental_member_use
    customLayout: AndroidCustomLayout(
      'live_update_delivery',
      expanded: 'live_update_delivery_expanded',
    ),
  ),
);
```

The example app's "Custom layout" shows such content (iOS 27 Lock Screen,
Android 17 notification shade):

| iOS | Android collapsed | Android expanded |
| --- | --- | --- |
| <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/custom_layout/ios_lock_screen.png" alt="iOS Lock Screen with a custom delivery layout" width="260"> | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/custom_layout/android_collapsed.png" alt="Collapsed Android notification with a custom delivery layout" width="260"> | <img src="https://raw.githubusercontent.com/metal-president/live_updates/main/docs/screenshots/custom_layout/android_expanded.png" alt="Expanded Android notification with a custom delivery layout" width="260"> |

The iOS layout is the `delivery` case in the example's
[`LiveUpdatesWidgetLiveActivity.swift`](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/example/ios/LiveUpdatesWidget/LiveUpdatesWidgetLiveActivity.swift),
and the Android layouts are `live_update_delivery*.xml` in its
[`res/layout`](https://github.com/metal-president/live_updates/tree/main/packages/live_updates/example/android/app/src/main/res/layout).

- **Keys:** Android finds the views by key, so it shows only keys made of
  lowercase letters, digits and underscores (up to 64 characters), and
  leaves out `extra` keys that start with `image_`. Use such keys for
  content that goes to both platforms.
- **Size:** keep `extraImages` few and small. The iOS widget extension has
  little memory and ActivityKit may refuse images larger than they are
  shown; Android limits the size of a notification. On iOS they are stored
  like `image`, through the App Group (see [Images](usage.md#images)).
- **Remote updates:** a push replaces the whole content, so pictures from
  `extraImages` disappear and a push cannot add them back. Extra images
  suit updates that the app makes itself.

## Customizing the iOS widget

### The generated files

[Getting started](ios-setup.md) has already generated the widget with
`dart run live_updates:create ios`. It writes two kinds of files to
`ios/LiveUpdatesWidget/`:

- **Yours to edit:** `LiveUpdatesWidgetLiveActivity.swift` (the layout of
  the Lock Screen and every Dynamic Island presentation), the widget bundle
  and `Info.plist`. Running `create ios` again keeps them; `--force`
  replaces them. `create ios` records the layout file's layout version in
  `Info.plist` (see [Upgrading the layout file](ios-setup.md#upgrading-the-layout-file)).
- **Owned by the plugin:** `LiveUpdatesAttributes.swift`,
  `LiveUpdatesViews.swift` (the building blocks the layout uses, such as
  `LiveUpdatesLockScreen` and `LiveUpdatesCompactTrailing`) and
  `LiveUpdatesActionIntent.swift`. Running `create ios` again replaces
  them. Do not edit them: copy a view into your layout file to change it.

### Choose the iOS layout

Name the layout in the content:

```dart
ios: const IosLiveUpdateOptions(layout: IosLiveUpdateLayout.custom('delivery')),
```

and add a case for it to the switch in `LiveUpdatesWidgetLiveActivity.swift`:

```swift
switch state.layout {
case "delivery": DeliveryLayout(state: state)
default: LiveUpdatesLockScreen(state: state, activityID: context.activityID)
}
```

The case draws the Lock Screen view. Each Dynamic Island region of the
generated file has the same switch, with its building block as the
default, so a region that should look different for this layout gets a
case of its own:

```swift
} compactTrailing: {
  switch state.layout {
  case "delivery": LiveUpdatesNarrowText(text: state.extra["eta"] ?? state.title)
  default:
    // IosLiveUpdateOptions.compactTrailing chooses what appears here.
    LiveUpdatesCompactTrailing(state: state)
  }
}
```

Keep the compact and minimal views small: iOS 27 can limit the island in
width (for example in landscape), and `LiveUpdatesNarrowText` leaves its
text out then, as the building blocks do. A layout file generated before
0.8.0 calls the building blocks directly in each region; wrap a region in
the switch when you need it (the layout version stays the same).

The views and helpers your layout file can use, and which of them stay
stable, are listed in
[iOS building blocks](ios-building-blocks.md).

### Fill the iOS layout

`state` is `context.state` as the generated file prepares it
(`liveUpdatesShown(isStale:)`), with the fields of `LiveUpdateContent`:

| Swift | Content |
| --- | --- |
| `state.title`, `state.body` | `title`, `body` |
| `state.progress` | `progress` (0 to 1) |
| `LiveUpdatesProgressBar(state: state)` | `progress`, else the time of a countdown with a start |
| `LiveUpdatesTimerText(state: state)` | `timer`, counting down or up, or paused |
| `LiveUpdatesImages.url(state.image)` | `image` |
| `LiveUpdatesPhoto(name: state.image, circle: state.liveUpdatesCircleImage)` | `image` in its `imageShape` (`nil` without an image) |
| `state.extra["<key>"]` | `extra['<key>']` |
| `LiveUpdatesImages.url(state.extraImages["<key>"])` | `extraImages['<key>']` |

`metrics`, `steps` and `journey` are there too, and the building blocks in
`LiveUpdatesViews.swift` can be part of your layout. `extra` holds text
only: pass numbers and times that your layout should show or count as
`metrics` (`state.metrics`), where a timer or stopwatch is counted by the
system (`LiveUpdatesMetricsRow` shows them, or read `metric.type` and
`metric.number` in a view of your own).

### iOS notes

- **Lock Screen:** the building blocks show `publicContent` while the
  system hides private data (see
  [Hiding content on the Lock Screen](usage.md#hiding-content-on-the-lock-screen)).
  A layout of your own should do the same:

  ```swift
  struct DeliveryLayout: View {
    let state: LiveUpdatesAttributes.ContentState
    @Environment(\.redactionReasons) private var redactionReasons

    var body: some View {
      if state.liveUpdatesShowsPublic(redactionReasons) {
        LiveUpdatesPublicLockScreen(state: state)
      } else {
        // Your layout.
      }
    }
  }
  ```

- **Ended and stale:** after `end`, the layout shows the final content (or
  the content shown last) without the timer and buttons. Final content uses
  its own `ios` options: pass `layout` there too (`copyWith` keeps it).
  Unlike on Android, from `endAt` (or `staleDate`) on, an `endedContent`
  is shown with the built-in view, since it has no layout; without one,
  your layout stays.
- **Remote updates:** `layout` in `content-state` selects the case (such as
  `"layout": "delivery"`), and `extra` fills it.
- **Missing layouts:** a layout without a case shows the built-in view
  (the `default` case).

## Customizing the Android notification

### Generate the layouts

Android shows live updates with the system's notification templates, which
follow the content (see [Layouts](layouts.md#layouts)). To draw the notification with
layouts of your own instead, generate a pair of XML layouts:

```bash
dart run live_updates:create android
```

It writes these files to `android/app/src/main/res/`:

- **Yours to edit:** `layout/live_update_custom.xml` (collapsed) and
  `layout/live_update_custom_expanded.xml` (expanded). `--layout <name>`
  picks another name. Running `create android` again keeps them; `--force`
  replaces them, keeping a copy of a changed file in
  `android/app/live_updates_backup/` (outside `res/`, where the build
  accepts only resource files). When a file or folder it would write is a
  symbolic link, it writes nothing, prints the path and exits with code 73.
- **Keep file:** `raw/live_updates_keep.xml`, which keeps the layouts in
  release builds (see [Release builds](#release-builds)).

### Choose the Android layouts

Name the generated layouts in the content:

```dart
android: const AndroidLiveUpdateOptions(
  // ignore: experimental_member_use
  customLayout: AndroidCustomLayout(
    'live_update_custom',
    expanded: 'live_update_custom_expanded',
  ),
),
```

Without `expanded`, the collapsed layout is used for both.

### Fill the Android layouts

The plugin fills the views by id; a layout can leave out any of them:

| View id | View | Content |
| --- | --- | --- |
| `live_update_title` | `TextView` | `title` |
| `live_update_body` | `TextView` | `body` (hidden without one) |
| `live_update_caption` | `TextView` | `caption` (hidden without one) |
| `live_update_progress` | `ProgressBar` | `progress`, else how far the time of a countdown with a start is (hidden without either) |
| `live_update_timer` | `Chronometer` | `timer`, counting down or up, or stopped at the time of a paused timer (hidden without one or once a countdown is over) |
| `live_update_image` | `ImageView` | `image` (hidden without one) |
| `live_update_metric_0_label` to `live_update_metric_2_label` | `TextView` | the label of the first, second or third of `metrics` (hidden without that metric or its value) |
| `live_update_metric_0_value` to `live_update_metric_2_value` | `TextView` | its value with the unit, such as "4.2 km", or the time of a paused timer or stopwatch (hidden for a running timer or stopwatch, which text cannot count: use `live_update_timer` with `timer`) |
| `live_update_step_current` | `TextView` | the label of the current stage of `steps` (hidden without two or more stages) |
| `live_update_step_position` | `TextView` | the current stage of `steps`, such as "2/4" (hidden as above) |
| `live_update_journey_from`, `live_update_journey_to` | `TextView` | `journey.from` and `journey.to` (hidden without a journey) |
| `live_update_journey_from_detail`, `live_update_journey_to_detail` | `TextView` | `journey.fromDetail` and `journey.toDetail` (hidden without one) |
| `live_update_extra_<key>` | `TextView` | `extra['<key>']`, made visible |
| `live_update_extra_image_<key>` | `ImageView` | `extraImages['<key>']`, made visible |

A `live_update_extra_*` view keeps its layout text while the content has no
value for it, so give it `android:visibility="gone"`, as the generated
layouts do.

### Android notes

- **Never promoted:** Android does not promote a notification with custom
  views to a Live Update ([Platform limits](platform-limits.md)). It is shown
  as an ongoing notification in every mode, the default `liveUpdate`
  included, so `mode` can stay as it is. There is no status bar chip, and the progress styles,
  `metrics` (`MetricStyle`), `shortCriticalText` and the large icon are not
  used. The timer appears only in `live_update_timer`, not in the header.
  Buttons, the tap route, the small icon, `color`, the timeouts and
  everything else work as usual.
- **Views:** use only views that notifications support (such as
  `LinearLayout`, `FrameLayout`, `TextView`, `ImageView`, `ProgressBar` and
  `Chronometer`), and the view types in the table for the ids. Otherwise
  the system rejects the notification and the app can crash.
- **Frame and size:** Android draws the layout inside its notification
  frame with the app icon, the app name and the buttons, and limits its
  height (see [Platform limits](platform-limits.md)). Use the notification
  text appearances (such as
  `@android:style/TextAppearance.Material.Notification.Title`, as the
  generated layouts do) and no background color.
- **Text size:** text sizes in `sp` grow with the user's font size. Give
  each `TextView` a line limit (`singleLine` or `maxLines`) and
  `ellipsize="end"`, as the generated layouts do, so that a long text ends
  with an ellipsis instead of being cut, and check the layout at the
  largest font size.
- **Pictures:** each picture counts toward the size of the notification
  in every layout that shows it (collapsed and expanded), so keep
  `extraImages` few and small. The layouts show a picture at most 512
  pixels on its longest side: a larger `maxDimension` only makes the stored
  file larger.
- **Lock screen:** the public version made from `publicContent` keeps the
  system template.
- **Ended and stale:** after `end`, and from `endAt` on, the layout shows
  the final or ended content without progress or running timer (a paused
  timer stays). `endedContent`
  fills only the title, body and image: the views of metrics, steps and
  the journey are hidden, and the `live_update_extra_*` views fall back to
  the layout (hidden in the generated layouts). Final content
  uses its own `android` options: pass `customLayout` there too
  (`copyWith` keeps it).
- **Remote updates:** `androidLayout` and `androidExpandedLayout` in
  `live_updates_content` select the layouts, and `extra` fills them. Remote
  messages can only use layouts whose name starts with `live_update_`
  (other layouts of the app or its libraries may hold views a notification
  cannot show).
- **Missing layouts:** a layout that cannot be found (a typo, or removed by
  the resource shrinker) shows the system template, with a warning in the
  log, since scheduled and remote updates have no caller to report an error
  to.

### Release builds

The resource shrinker removes resources that the code does not reference,
and the plugin loads the layouts by name (`getIdentifier`), which the
shrinker cannot follow. The generated `res/raw/live_updates_keep.xml` keeps
every layout whose name starts with `live_update_`. For layouts with other
names, add them to its `tools:keep` attribute (comma separated), for
example `tools:keep="@layout/live_update_*,@layout/courier"`
([source][android-keep-resources]).

[android-keep-resources]: https://developer.android.com/topic/performance/app-optimization/customize-which-resources-to-keep
