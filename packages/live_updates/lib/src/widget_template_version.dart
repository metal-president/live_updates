/// Version of the iOS widget files that `dart run live_updates:create ios`
/// writes, stored as `LiveUpdatesTemplateVersion` in the widget extension's
/// Info.plist. Raised whenever the generated files must be written again to
/// show what this package sends (such as new layout options), so that
/// `LiveUpdates.diagnose()` can report widget files that are older.
///
/// Plain Dart: the command line tool imports it too.
const iosWidgetTemplateVersion = 3;

/// Version of the layout file (`<name>LiveActivity.swift`) that
/// `dart run live_updates:create ios` writes once and then leaves to you.
/// Every run of the command works it out and records it in the widget
/// extension's Info.plist as `LiveUpdatesLayoutVersion`, so that
/// `LiveUpdates.diagnose()` can report a layout file that does not use the
/// newer building blocks. Version 2 is decided by the code (a call of
/// `LiveUpdatesExpandedLeading`); new files also state their version in a
/// comment ([iosWidgetLayoutMarker]) for later versions. A file written
/// before 0.5.7 is version 1.
///
/// Raised only when the layout file itself must change for a feature (2:
/// `LiveUpdatesExpandedLeading` for `IosLiveUpdateOptions.expandedLeading`).
const iosWidgetLayoutVersion = 2;

/// The comment in the layout file that states its version, followed by the
/// number.
const iosWidgetLayoutMarker = '// live_updates layout version:';
