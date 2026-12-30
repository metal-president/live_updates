# Previewing, checking and testing

Ways to see a live update without a long build-and-wait loop, to check
content before it reaches a device, and to test the code that shows it.

The device shows what the user sees. Without a
[custom layout](custom-layouts.md#customizing-the-android-notification), Android draws the
content with system templates, so the look depends on the
[display mode](layouts.md#android-display-modes), the Android version and the device.
Check your content on an iOS simulator and an Android emulator (or
devices), and use the tools below to get there faster.

## Check on a simulator or emulator

Run the app with `flutter run` and show the content with `startOrUpdate`
and a fixed key. Edit the content in your code, use hot reload and call
`startOrUpdate` again: the live update changes in place, without a
rebuild. On iOS, lock the simulator to see the Lock Screen; on Android, pull
down the notification shade.

The example app does this on its **Samples** screen: a list of named samples
(each built-in layout, a caption, a secondary row, a picture in a circle,
the custom layout, content hidden on the Lock Screen and content that
switches to its ended version) with Show and End buttons, the `check()`
result of each sample and the `diagnose()` report. Each sample's Preview
button (or a tap on the sample) opens its
[approximate preview](#approximate-previews-in-flutter). The samples are in
[`samples_page.dart`](https://github.com/metal-president/live_updates/blob/main/packages/live_updates/example/lib/samples_page.dart).

## Xcode previews

The layout file that `create ios` writes (`LiveUpdatesWidgetLiveActivity.swift`)
ends with Xcode previews of the Lock Screen and of the expanded, compact and
minimal Dynamic Island. They draw your layout file with SwiftUI, as the
device does, so a change to the layout shows in the canvas right away.
Open the file in Xcode and show the canvas; pick a sample at the bottom of
the canvas.

The samples, one per built-in layout and one with a caption and a
secondary row, are in `LiveUpdatesViews.swift`
(`LiveUpdatesAttributes.ContentState.previewStandard`, `previewTimer`,
`previewMetrics`, `previewStepper`, `previewJourney` and
`previewCaption`), in debug builds only. They use SF Symbols instead of images, since images come from the App
Group of the running app. The previews need iOS 17 in the canvas
([source][apple-widget-preview]); they are marked `@available(iOS 17.0, *)`,
so the widget still supports iOS 16.2.
Previews show the full content: check `publicContent` (a locked device)
and `endedContent` (`endAt`) on a device.

Xcode previews need an unoptimized build, and the samples and previews are
compiled only when `DEBUG` is defined. `create ios` sets this up for the
configurations of the extension whose name contains "Debug"
(`SWIFT_OPTIMIZATION_LEVEL = -Onone`, `DEBUG` in
`SWIFT_ACTIVE_COMPILATION_CONDITIONS` and `ENABLE_PREVIEWS = YES`). When you
run it again on an existing extension, it adds what a configuration neither
sets itself nor gets from its `.xcconfig` file (following `#include`) or the
project, and prints each setting it added and why. It keeps settings the
target already has, and prints a note when they keep previews from working.
If the canvas says the extension needs an unoptimized build, set them by
hand: select the widget extension target in Xcode, then in Build Settings,
for Debug (and each `Debug-<flavor>`), set Swift Compiler - Code Generation >
Optimization Level to No Optimization [-Onone], add `DEBUG` to Swift
Compiler - Custom Flags > Active Compilation Conditions, and set Build
Options > Enable Previews to Yes.

A layout file made by an earlier version is kept when you run `create ios`
again, while `LiveUpdatesViews.swift` (with the samples) is refreshed. Add
the previews you want to the end of your layout file by hand (or run
`create ios --force`, which replaces the layout file, `<Name>Bundle.swift`
and the widget `Info.plist`, discarding your edits):

```swift
#if DEBUG
  @available(iOS 17.0, *)
  #Preview("Lock Screen", as: .content, using: LiveUpdatesAttributes.preview) {
    LiveUpdatesWidgetLiveActivity()
  } contentStates: {
    LiveUpdatesAttributes.ContentState.previewStandard
    LiveUpdatesAttributes.ContentState.previewMetrics
  }

  @available(iOS 17.0, *)
  #Preview("Compact", as: .dynamicIsland(.compact), using: LiveUpdatesAttributes.preview) {
    LiveUpdatesWidgetLiveActivity()
  } contentStates: {
    LiveUpdatesAttributes.ContentState.previewStandard
  }
#endif
```

Use `.dynamicIsland(.expanded)` and `.dynamicIsland(.minimal)` for the other
presentations, and `<Name>LiveActivity()` if you passed `--name <Name>`. For a
layout of your own, add a sample with its data and list it in
`contentStates`:

```swift
#if DEBUG
  extension LiveUpdatesAttributes.ContentState {
    static var previewDelivery: Self {
      Self(title: "Order #1234", extra: ["status": "On the way"], layout: "delivery")
    }
  }
#endif
```

The example app has one for its `delivery` layout.

## Android Studio layout preview

The layouts that `create android` writes hold sample content in `tools:`
attributes (`tools:text`, `tools:progress`, `tools:src` and
`tools:visibility`), so Android Studio's layout preview shows a filled
notification instead of empty, hidden views. The build removes `tools:`
attributes from the app ([source][android-tools-attributes]), so they
change nothing at runtime. For layouts made by an earlier version, add them
by hand (`create android --force` replaces them, keeping a copy in
`android/app/live_updates_backup/`),
for example:

```xml
<LinearLayout xmlns:android="http://schemas.android.com/apk/res/android"
    xmlns:tools="http://schemas.android.com/tools" ...>

    <TextView
        android:id="@+id/live_update_body"
        tools:text="On the way"
        tools:visibility="visible"
        android:visibility="gone" ... />
```

The preview shows the layout alone: on the device Android draws it inside
its notification frame (see
[Customizing the Android notification](custom-layouts.md#customizing-the-android-notification)).
Content without a custom layout uses the system templates, which have no
layout file to preview.

## Approximate previews in Flutter

`package:live_updates/preview.dart` draws content roughly as the iOS Lock
Screen, the Dynamic Island (compact, minimal and expanded), the Android
notification (collapsed and expanded) and the Android status bar chip show
it, with the plugin's rules for what each one shows: layout fallbacks,
Dynamic Island choices, public content, ended content and Android text
and progress styles. Use it in a debug screen, a widget catalog or golden
tests:

```dart
import 'package:flutter/widgets.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/preview.dart';

Widget orderPreview(LiveUpdateContent content) => SingleChildScrollView(
  child: LiveUpdatePreviewGallery(content: content),
);
```

`LiveUpdatePreview` shows one surface (`LiveUpdatePreviewSurface`), and
`hideSensitiveContent` (a locked device that hides sensitive content),
`stale`, `now` and `androidVersion` (the Android release, such as 16 or 17)
show other states. In a golden test, pass a fixed `now`:

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/preview.dart';

void main() {
  testWidgets('order on the Lock Screen', (tester) async {
    await tester.pumpWidget(
      Center(
        child: RepaintBoundary(
          child: SizedBox(
            width: 400,
            child: LiveUpdatePreview(
              content: const LiveUpdateContent(title: 'Order #1234'),
              surface: LiveUpdatePreviewSurface.iosLockScreen,
              now: DateTime(2026, 1, 1, 12),
            ),
          ),
        ),
      ),
    );
    await expectLater(
      find.byType(LiveUpdatePreview),
      matchesGoldenFile('goldens/order_lock_screen.png'),
    );
  });
}
```

The gallery is taller than the default test screen: pass a few `surfaces`,
or make the test view larger (`tester.view.physicalSize`, with
`addTearDown(tester.view.reset)`). Tests draw text with a test font unless
you load fonts.

A preview is not what the device draws: fonts, sizes, colors, how text is
cut, system symbols, app resource icons and custom layouts differ, and
Android device makers change how notifications look. A line says so unless
you pass `showDisclaimer: false`. Asset and memory pictures are drawn,
pictures from https URLs are downloaded (tests do not download them, so
use asset or memory pictures in golden tests), and files and other URLs are drawn as a placeholder. Check
the result on a device. The example app shows the preview of each sample
on its Samples screen (see
[Check on a simulator or emulator](#check-on-a-simulator-or-emulator)).

## Check content in tests

`LiveUpdateContent.check()` checks content without a device and returns a
list of `LiveUpdateIssue`s: what the platforms would not show as written.
Each issue has a stable `code`, the `platforms` it applies to, a
`severity` (`info`, `warning` or `error`) and an English `message`. Use it
in unit tests:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';

void main() {
  test('order content shows as written', () {
    const content = LiveUpdateContent(
      title: 'Order #1234',
      ios: IosLiveUpdateOptions(layout: IosLiveUpdateLayout.metrics),
    );
    // layoutDataMissing: the metrics layout has no metrics and falls back
    // to the standard layout.
    expect(content.check().map((i) => i.code), [
      LiveUpdateIssueCode.layoutDataMissing,
    ]);
  });
}
```

It reports what this package does with the content and the documented
limits, for example:

- an iOS layout whose data is missing (it falls back to `standard`), a
  `secondaryRow` that is not shown, and a choice for a small area (Dynamic
  Island, `lockScreenTrailing`) whose data is missing or that the area or
  the layout shown does not use (such as `lockScreenTrailing` with the
  timer layout);
- more than three metrics, more than three buttons (Android), a
  `criticalMetric` that is not one of the shown metrics (Android), a
  `steps.current` outside the labels, empty stage
  names, and more than 21 stages (live_updates then draws a plain progress
  bar instead of segments on Android 16+);
- Android: an empty title (no promotion), a custom layout with
  `AndroidLiveUpdateMode.liveUpdate` (never promoted), `extra` keys a custom
  layout cannot show and a `shortCriticalText` the status bar chip may cut
  (see [Platform limits](platform-limits.md));
- icon names that are not valid Android resource names or iOS asset
  catalog names (the default icon is shown);
- `endedContent` that is never shown (no `endAt`, or on iOS no `staleDate`
  either; on Android `removeAtEnd`, an `endAt` after the end of the
  countdown, or beyond `maxDuration`);
- content that likely exceeds ActivityKit's 4 KB limit (an estimate). Starting
  with it throws, but an update, or an end with it, returns without an exception
  and the Live Activity stays as it was (see
  [iOS limits](platform-limits.md#ios-limits)).

Pass `remote: true` for content your server sends or replaces: it also
reports pictures (a push cannot add them), asset icons that need
`preloadIcons` and Android layout names that remote payloads cannot use.
For an update of a running live update, pass `startedAt` (Android's
`maxDuration` counts from the start), and pass the `key` of
`startOrUpdate` or `schedule` so the size estimate includes it.

## Test your code with a fake

`package:live_updates/testing.dart` has `FakeLiveUpdates`, an in-memory
backend for unit and widget tests. It records the calls your code makes,
keeps live updates and schedules as a device does (by Android's rules where
the platforms differ; ids differ from keys, as on iOS), and simulates taps,
button presses, dismissals, push tokens and remote starts:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/testing.dart';

void main() {
  test('opens the order when the user taps it', () async {
    final fake = FakeLiveUpdates()..install();
    addTearDown(fake.uninstall);

    await LiveUpdates.startOrUpdate(
      'order-1',
      const LiveUpdateContent(title: 'Preparing', route: '/orders/1'),
    );
    expect(fake.byKey('order-1')?.content.title, 'Preparing');

    fake.simulateTap(fake.byKey('order-1')!.id);
    expect((await LiveUpdates.onTap.first).route, '/orders/1');
  });
}
```

See [Testing with a fake](testing.md)
for what it keeps, every simulated event and its limits.

[android-tools-attributes]: https://developer.android.com/studio/views/tool-attributes-views
[apple-widget-preview]: https://developer.apple.com/documentation/widgetkit/preview(_:as:using:widget:contentstates:)
