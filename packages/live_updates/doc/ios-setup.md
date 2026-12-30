# iOS setup

The full iOS setup of live_updates, and what to change when you upgrade.
The [README](../README.md#getting-started) has the short version.

1. From your app's root directory, generate the widget extension:

   ```bash
   dart run live_updates:create ios
   ```

   This writes `ios/LiveUpdatesWidget/`, adds a *LiveUpdatesWidget* extension
   target (iOS 16.2) to `Runner.xcodeproj`, sets `NSSupportsLiveActivities`,
   and sets up the URL scheme for taps (`liveupdates-<bundle id>`) and the App
   Group for [images](usage.md#images). It needs Ruby with the `xcodeproj` gem
   (included with CocoaPods) and offers to run
   `gem install --user-install xcodeproj` if it is missing.

   - **Deployment target:** only the widget extension needs iOS 16.2; the
     app can target iOS 15.0 or later.
   - **Flavors:** every build configuration (for example `Debug-dev`,
     `Release-prod`) gets a widget bundle id and an App Group derived from
     its app bundle id (`LIVE_UPDATES_APP_GROUP` build setting). If the bundle
     id is set in an `.xcconfig` instead of the project, pass
     `--app-group group.<bundle id>`.
   - **Manual setup:** pass `--no-xcode` to only write the files, then follow
     [Manual setup](#manual-setup).

2. Open the project in Xcode once and select a signing team for the new target.

3. For push updates, add the **Push Notifications** capability to the Runner
   target.

The generated widget works as is. To change how it looks (optional), see
[Customizing the iOS widget](custom-layouts.md#customizing-the-ios-widget).

## Manual setup

With `--no-xcode` only the widget sources are written. Then, in Xcode:

1. File > New > Target > Widget Extension named `LiveUpdatesWidget`
   (no Live Activity or configuration intent templates), deployment target
   16.2, and replace its generated Swift files with the files from
   `ios/LiveUpdatesWidget/`.
2. Add `LiveUpdatesActionIntent.swift` to both the Runner and the widget
   target (Target Membership).
3. Runner `Info.plist`: add `NSSupportsLiveActivities` = YES and a URL type
   with the scheme `liveupdates-$(PRODUCT_BUNDLE_IDENTIFIER)`.
4. For images: add the App Groups capability with the same group to both
   targets and set `LiveUpdatesAppGroup` to that group in both Info.plist
   files.
5. In the widget's `Info.plist`, add `LiveUpdatesWidget` as a Boolean set to
   YES, so the plugin checks that this extension supports the running iOS,
   `LiveUpdatesTemplateVersion` as a Number (the value in the generated
   `ios/LiveUpdatesWidget/Info.plist`), so the plugin and
   `LiveUpdates.diagnose()` can tell whether the widget files match the plugin
   (without these two, the plugin takes the files for older ones, and may
   ignore a button press or send less content), and `LiveUpdatesLayoutVersion`
   as a Number: the version in the `// live_updates layout version:` line of
   your layout file. A file written by `create ios` 0.8.0 or later is
   version 3 (every `.widgetURL` passes
   `state.liveUpdatesTapURL(activityID: context.activityID)`); an older file
   is 2 when it calls `LiveUpdatesExpandedLeading`, else 1.
6. In the Runner target, move the *Embed Foundation Extensions* build phase
   above *Thin Binary*; otherwise Flutter builds fail with a build cycle.
7. In the project's Info tab, under Configurations, give each build
   configuration of the widget target the same base configuration file
   (`.xcconfig`) as Runner. Then, in the widget target's Build Settings, set
   `MARKETING_VERSION` to `$(FLUTTER_BUILD_NAME)` and
   `CURRENT_PROJECT_VERSION` to `$(FLUTTER_BUILD_NUMBER)`. App extensions
   must have the same version and build number as their app
   ([source][ios-version-numbers]).
8. In the widget target's Build Settings, set `OTHER_LDFLAGS` and
   `OTHER_SWIFT_FLAGS` to an empty value (without `$(inherited)`). With
   CocoaPods, Runner's `.xcconfig` includes the settings of the app's pods,
   which the widget does not need. With static frameworks
   (`use_frameworks! :linkage => :static`) the linker flags put the
   plugins and Flutter into the widget, and its link can fail. Empty both:
   the Swift flags refer to module maps of the pods, and without the
   linker flags Xcode no longer builds the pods before the widget, so with
   static libraries (no `use_frameworks!`) the widget fails to compile.
   If the widget uses pods of its own, set only what those need, and if
   your layout depends on Swift flags that Runner's settings define (such
   as `-D STAGING`), add them to the widget. Without `--no-xcode`,
   `create ios` sets the empty values unless the `Podfile` has a target for
   the widget or the widget's code imports a module that is not in the iOS
   SDK.

## Upgrading

For breaking changes and what to change in your app for each version,
see
[Upgrading](upgrading.md).
After any update, also generate the widget again:

```bash
dart run live_updates:create ios
```

Pass the options you used the first time: `--name`, `--ios-dir`,
`--app-group`, `--no-app-group` or `--no-xcode`. Without its `--name`, the
command makes a second widget and leaves yours as it is; without
`--app-group`, it sets the default group again.

This replaces the plugin-owned Swift files (`LiveUpdatesAttributes.swift`,
`LiveUpdatesViews.swift`, `LiveUpdatesActionIntent.swift`), which brings new
built-in layouts, content options such as `imageShape`, and button handling,
and keeps your layout file. It also updates build settings of the widget
target, such as `OTHER_LDFLAGS`. When a file or folder it would write is a
symbolic link, it writes nothing, prints the path and exits with code 73.
Android layouts from `create android` are yours and stay as they are.

A layout file generated by an older version can miss newer features. Add
these yourself, or copy your changes aside, run `create ios --force` and
apply them again:

- the layout switch for [custom layouts](custom-layouts.md#choose-the-ios-layout);
- `LiveUpdatesCompactLeading`, `LiveUpdatesCompactTrailing`,
  `LiveUpdatesMinimal` and `LiveUpdatesIslandIcon` (in the expanded leading
  region), for the Dynamic Island options;
- `LiveUpdatesExpandedCenter` (in the expanded center region), so the title
  follows `publicContent`;
- `let state = context.state.liveUpdatesShown(isStale: context.isStale)` at
  the start of both the Lock Screen and the Dynamic Island closures, with
  `state` passed to the building blocks instead of `context.state`, so the
  activity shows `endedContent` from `endAt` on (0.3.0).

### Upgrading the layout file

> **Upgrade note (0.8.0):** apps keep working without changes. Update the
> layout file once, as below, so that taps on live updates without a
> `route` reach `LiveUpdates.onTap`. Until then such taps are not reported,
> and [`LiveUpdates.diagnose()`](../README.md#when-nothing-appears) warns about it.
>
> **Upgrade note (0.5.7):** to use `IosLiveUpdateOptions.expandedLeading`,
> the layout file needs version 2. Until then the expanded leading side
> keeps showing the icon.

The layout file (`ios/LiveUpdatesWidget/LiveUpdatesWidgetLiveActivity.swift`)
has a layout version: which building blocks it uses. `create ios` works it
out on every run and records it in the widget's `Info.plist`
(`LiveUpdatesLayoutVersion`), and `diagnose()` compares it with the version
the plugin needs. A file that passes the activity id to the tap URL is
version 3 (0.8.0); one that calls `LiveUpdatesExpandedLeading` but does not
is version 2 (0.5.7); one that does neither is version 1. Files generated
from 0.5.7 on also state their version in a
`// live_updates layout version:` comment, for later versions.

To move to the current layout version (3), make the changes your file
lacks, then run `dart run live_updates:create ios` again and rebuild the
app:

1. Version 2: replace the content of `DynamicIslandExpandedRegion(.leading)`
   (the `LiveUpdatesIslandIcon(state: state).frame(width: 36, height: 36)`
   line in a generated file) with `LiveUpdatesExpandedLeading(state: state)`.
2. Version 3: replace both `.widgetURL(state.liveUpdatesTapURL)` lines (one
   for the Lock Screen, one for the Dynamic Island) with
   `.widgetURL(state.liveUpdatesTapURL(activityID: context.activityID))`.
   With the older line, a tap on an update without a `route` does not reach
   `LiveUpdates.onTap`; taps on updates with a `route` still do, with the
   id and key of the update that shows that route. When several updates
   show the same route, the tap may name another of them than the one
   tapped.
3. Update the `// live_updates layout version:` comment, if your file has
   one, to `3`.

From layout version 3 on, with the widget files of `create ios` 0.8.1 or
later, a tap URL that has only a route is no longer reported to
`LiveUpdates.onTap`: another app or a web page could open such a URL. A Live
Activity that was drawn before the app was updated to version 3 can keep the
old URL until its next update. A tap on it opens the app, but its route is
not reported. Keep the older line only together with an older layout
version: when a widget records version 3 and still uses
`.widgetURL(state.liveUpdatesTapURL)`, taps are not reported. `create ios`
looks for that line in all Swift files of the widget's folder and records
version 2 when it finds one, but it does not see code outside that folder.
A debug build of the app logs each tap URL with only a route that it does not
report. With the older line, an update without a route has no tap URL, so its
taps are not logged.

If you have not edited the layout file, `create ios --force` writes the
current one instead (it also replaces the widget bundle and `Info.plist`).

[ios-version-numbers]: https://developer.apple.com/library/archive/technotes/tn2420/_index.html
