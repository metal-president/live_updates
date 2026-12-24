# iOS building blocks

`dart run live_updates:create ios` writes two kinds of Swift files to the
widget extension (see
[Customizing the iOS widget](custom-layouts.md#customizing-the-ios-widget)):

- the layout file, `<name>LiveActivity.swift`, which is yours to edit, and
- the plugin's files (LiveUpdatesViews.swift, LiveUpdatesAttributes.swift
  and LiveUpdatesActionIntent.swift), which the command replaces with each
  version of the plugin.

Your layout file calls the views and helpers of the plugin's files. This
page lists the ones that are **stable**: from 1.0.0 on, they keep their
names and the arguments listed here within a major version. Any other type
or member of the plugin's files is internal and may change in any release;
the types among them say so in their doc comment ("Internal:").

When a stable building block has to change its arguments, the plugin raises
the layout version: `LiveUpdates.diagnose()` reports a layout file older
than the plugin expects, and
[Upgrading the layout file](ios-setup.md#upgrading-the-layout-file) says
what to change. A layout file that keeps using the old arguments fails to
build only if the old ones were removed, which happens only in a major
version.

Every building block takes the `state` of the activity:
`context.state.liveUpdatesShown(isStale: context.isStale)`, as the
generated layout file passes it.

## Lock Screen

| Building block | What it shows |
| --- | --- |
| `LiveUpdatesLockScreen(state:activityID:)` | The whole Lock Screen and banner view: the layout chosen with `IosLiveUpdateOptions.layout`, the secondary row, the buttons, and `LiveUpdatesPublicLockScreen` while the system hides private data. |
| `LiveUpdatesPublicLockScreen(state:)` | The `publicContent` view (icon, public title and body, progress and timer as kept). |
| `LiveUpdatesStandardRow(state:palette:)` | Thumbnail, title, timer (or the `lockScreenTrailing` choice), body, caption and progress bar. |
| `LiveUpdatesSecondaryRow(state:palette:inline:)` | The row chosen with `IosLiveUpdateOptions.secondaryRow`; `inline` (default `true`) puts each metric's label and value on one line. |
| `LiveUpdatesHeader(state:palette:)` | Thumbnail, title, body and caption in one row (the header of the metrics, stepper and journey layouts). |
| `LiveUpdatesTitleBlock(state:palette:)` | The title with the body and the caption below it. |
| `LiveUpdatesMetricsRow(state:palette:large:inline:)` | Up to three metrics side by side; `large` (default `false`) uses the large font of the metrics layout, `inline` (default `false`) one line per metric. |
| `LiveUpdatesStepperRow(state:palette:)` | The steps as dots on a line, with the current stage named. |
| `LiveUpdatesJourneyRow(state:palette:)` | From and to, with the progress between them. |
| `LiveUpdatesThumbnail(state:)` | The image, else the icon, else the default symbol. |

## Dynamic Island

| Building block | What it shows |
| --- | --- |
| `LiveUpdatesExpandedLeading(state:)` | The leading region: the `expandedLeading` choice, else the icon. |
| `LiveUpdatesExpandedTrailing(state:)` | The trailing region: the `expandedTrailing` choice, else the timer or the progress. |
| `LiveUpdatesExpandedCenter(state:)` | The center region: the title. |
| `LiveUpdatesExpandedBottom(state:activityID:)` | The bottom region: the layout's row or the body, caption and progress bar, and the buttons. |
| `LiveUpdatesCompactLeading(state:)` | The leading side of the compact island: the `compactLeading` choice, else the icon. |
| `LiveUpdatesCompactTrailing(state:)` | The trailing side of the compact island: the `compactTrailing` choice, else the progress, the timer or the title. |
| `LiveUpdatesMinimal(state:)` | The minimal island: the `minimal` choice, else the progress or the icon. |
| `LiveUpdatesIslandIcon(state:)` | The icon of the island (`islandIcon`, else the thumbnail's picture or icon). |
| `LiveUpdatesNarrowText(text:)` | One line of short text that is left out while the island is limited in width (iOS 27, for example in landscape). Use it for text in a compact or minimal view of your own. |

The views of the expanded regions follow the user's text size only up to
extra large: the expanded island is at most 160 points high
([source](https://developer.apple.com/design/human-interface-guidelines/live-activities#Specifications)),
and larger text pushes the buttons out of it. Give a view of your own in an
expanded region the same limit with
`.dynamicTypeSize(...DynamicTypeSize.xLarge)`. The Lock Screen views have no
limit.

## Parts

| Building block | What it shows |
| --- | --- |
| `LiveUpdatesTimerText(state:alignment:digits:)` | The timer, counted by the system; `alignment` defaults to `.trailing`. `digits: true` counts a stopwatch in digits ("1:05") where the system might spell it out in a narrow space, such as the Dynamic Island. |
| `LiveUpdatesProgressBar(state:circular:)` | The progress (or the time of a countdown with a start) as a bar, or as a ring with `circular: true`. |
| `LiveUpdatesActionButtons(actions:activityID:background:foreground:border:borderWidth:)` | The buttons; pass `state.actions` and the colors of a `LiveUpdatesPalette`. |
| `LiveUpdatesPhoto(name:circle:)` | A picture stored by the app (`state.image`, `state.extraImages["key"]`), or `nil` when there is none. |
| `LiveUpdatesIconView(icon:tint:circle:)` | An icon (`LiveUpdatesIcon`), else the default symbol. |
| `LiveUpdatesPalette(_:luminanceReduced:)` | The colors of the content: `tint`, `background`, `foreground`, `buttonBackground`, `buttonForeground`, `buttonBorder` and `buttonBorderWidth`. Pass `luminanceReduced` from `@Environment(\.isLuminanceReduced)`. `LiveUpdatesPalette.color(_:)` turns an ARGB value of the state into a `Color`. |

## The state and its helpers

- `LiveUpdatesAttributes` (with `key`) and `LiveUpdatesAttributes.ContentState`:
  every stored property of the content state, which mirrors
  `LiveUpdateContent` (for example `title`, `body`, `progress`, `caption`,
  `metrics`, `steps`, `journey`, `extra`, `extraImages`, `actions`, `layout`
  and the colors as ARGB), with the types `LiveUpdatesMetric`,
  `LiveUpdatesSteps`, `LiveUpdatesJourney`, `LiveUpdatesPublicContent`,
  `LiveUpdatesEndedContent`, `LiveUpdatesIcon` and `LiveUpdatesAction`.
- `state.liveUpdatesShown(isStale:)`: the state to show, which is the
  `endedContent` once the activity is stale.
- `state.liveUpdatesShowsPublic(_:)`: whether to show
  `LiveUpdatesPublicLockScreen` instead, given the view's
  `@Environment(\.redactionReasons)`.
- `liveUpdatesUnredacted(_:)` on a view: `unredacted()` when its argument
  is `true`, so a public view of your own stays visible while the system
  hides private data (pass `state.liveUpdatesShowsPublic(redactionReasons)`).
- `state.liveUpdatesTapURL(activityID:)`: the URL to pass to `.widgetURL`,
  which reaches `LiveUpdates.onTap`.
- `state.liveUpdatesKeylineTint`: the color for `.keylineTint`.
- `LiveUpdatesImages.url(_:)`, `LiveUpdatesImages.iconURL(asset:)` and
  `LiveUpdatesImages.directory`: where the app stores pictures and asset
  icons for the widget.

Values are strings, numbers and dates as `LiveUpdateContent` sends them:
`extra` stays a map of strings. Pass numbers and times that a layout of
your own should show or count as `LiveUpdateContent.metrics`
(`state.metrics`): a timer metric is counted by the system, like
`LiveUpdatesTimerText`.
