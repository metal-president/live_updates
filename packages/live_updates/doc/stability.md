# Stability

What stays the same between versions of live_updates, and what may
change. The [Upgrading](upgrading.md) guide lists what changed in each
version.

## Versions

- **From 1.0.0** the package follows
  [semantic versioning](https://semver.org): a breaking change comes only
  with a new major version. A minor version adds features, a patch version
  fixes bugs.
- **Before 1.0.0** a breaking change comes with a new minor version (for
  example 0.8.0), never with a patch version.
- **Deprecations:** an API that is replaced is marked `@Deprecated` with
  what to use instead, and stays until at least the next major version.
  Before 1.0.0, a deprecated API may be removed in the next minor version,
  with a note in the CHANGELOG.
- **Lowest versions:** raising the lowest supported Flutter, Dart, iOS or
  Android version is done in a minor version and noted in the CHANGELOG.
- **Behavior:** fixing a bug can change what users see, for example a
  text that no longer overlaps. Such a change is noted in the CHANGELOG
  under the version that makes it. A change in how the platforms draw
  live updates (a new iOS or Android version) is not a change of the
  package.

## Experimental APIs

These APIs are marked `@experimental` (from `package:meta`). They follow
platform features that are new or that the platforms limit, and they may
change in a minor version, with a note in the CHANGELOG:

- Android custom layouts: the classes and options below, the view ids
  that the plugin fills (see
  [Fill the Android layouts](custom-layouts.md#fill-the-android-layouts)),
  and the layouts that `dart run live_updates:create android` writes.
- Android 17 metrics and semantic colors: how Android shows `metrics`
  with `MetricStyle`, the chip's `criticalMetric` and the semantic styles,
  also their keys in pushes (`criticalMetric` and every `semanticStyle`,
  see [Push payload format](push-format.md)).

<!-- experimental-api -->
- `AndroidCustomLayout`
- `AndroidLiveUpdateOptions.customLayout`
- `LiveUpdateContent.criticalMetric`
- `LiveUpdateSemanticStyle`
- `AndroidLiveUpdateOptions.bodySemanticStyle`
- `AndroidLiveUpdateOptions.progressSemanticStyle`
- `AndroidProgressSegment.semanticStyle`
- `AndroidProgressPoint.semanticStyle`
- `LiveUpdateMetric.semanticStyle`
<!-- /experimental-api -->

`LiveUpdateMetric` itself and `LiveUpdateContent.metrics` are stable, as
is their push format (`metrics` with the keys `label`, `type`, `value`,
`unit` and `fractionDigits`, their types and units): the iOS metrics
layout uses them too.

The analyzer reports each use of these APIs with the
`experimental_member_use` warning. Add `// ignore: experimental_member_use`
on the line before the use, or turn the warning off for your app in
`analysis_options.yaml`:

```yaml
analyzer:
  errors:
    experimental_member_use: ignore
```

## Enums

Some enums get new values in minor versions, as the platforms add
features. Give a `switch` over them a default branch (`_`). Their
documentation says "New values may be added in minor releases":

- `LiveUpdateFailure`, `LiveUpdateTokenType`, `LiveUpdateMetricKind`,
  `LiveUpdateImageShape`, `AndroidLiveUpdateMode`,
  `AndroidLockScreenVisibility`, `LiveUpdateSemanticStyle`;
- `LiveUpdateIssueCode` and `LiveUpdateDiagnosticCheck`, as `check()` and
  `diagnose()` learn new checks;
- `LiveUpdatePreviewSurface`.

These enums keep their values until a major version, so a `switch` over
them can list every value: `LiveUpdateState`, `LiveUpdateIssueSeverity`
and `LiveUpdateDiagnosticStatus`.

## Push payload format

The keys and values that your server sends are listed in
[Push payload format](push-format.md). From 1.0.0, a minor version may add
keys (older versions of the package ignore them), and only a major version
changes or removes one. The keys marked "(experimental)" there
(`criticalMetric`, every `semanticStyle`, and the custom layout names)
follow the experimental rules above.

## The generated iOS widget

`dart run live_updates:create ios` writes two kinds of files:

- **The plugin's files** (`LiveUpdatesViews.swift`,
  `LiveUpdatesAttributes.swift` and `LiveUpdatesActionIntent.swift`) are
  replaced on every run. Run the command again after each update of the
  package; `LiveUpdates.diagnose()` reports files older than the package.
- **Your layout file** (`<name>LiveActivity.swift`) is yours and is kept.
  It calls the building blocks of the plugin's files. The building blocks
  listed as stable in [iOS building blocks](ios-building-blocks.md) keep
  their names and arguments; the ones marked "Internal" may change in any
  version.

The layout file has a layout version, which says which building blocks it
uses (now 3). When a new feature needs a change in the layout file, the
layout version goes up: apps keep working with the older file, and
`LiveUpdates.diagnose()` reports what the newer version adds.
[Upgrading the layout file](ios-setup.md#upgrading-the-layout-file) lists
the change for each version.

## Testing and previews

- The members of `FakeLiveUpdates` listed in
  [Testing with a fake](testing.md#stability) are stable.
- `LiveUpdatePreview` and the other widgets of
  `package:live_updates/preview.dart` keep their API, but what they draw is
  an approximation of the platforms: it may change in any version to
  follow the platforms more closely.
- `check()` may report new issues in a minor version, as new limits
  become known.

## Not covered

- `LiveUpdatesPlatform`, the interface between the package and its native
  code, serves the plugin's own implementations and tests. Its methods may
  change in a minor version. A custom implementation should extend
  `NoopLiveUpdatesPlatform`, which gets a default for each new method, so
  that it keeps compiling.
- Anything in `package:live_updates/src/...`, which is not exported.
- The texts of exceptions, log lines, `check()` messages and `diagnose()`
  hints. Match on `LiveUpdateException.reason`, `LiveUpdateIssue.code` and
  the diagnostic check and status instead.
