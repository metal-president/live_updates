/// Version of the iOS widget files that `dart run live_updates:create ios`
/// writes, stored as `LiveUpdatesTemplateVersion` in the widget extension's
/// Info.plist. Raised whenever the generated files must be written again to
/// show what this package sends (such as new layout options), so that
/// `LiveUpdates.diagnose()` can report widget files that are older.
///
/// Plain Dart: the command line tool imports it too.
const iosWidgetTemplateVersion = 2;

/// Version of the layout file (`<name>LiveActivity.swift`) that
/// `dart run live_updates:create ios` writes once and then leaves to you.
/// The file states it in a comment ([iosWidgetLayoutMarker]); every run of
/// the command copies it to the widget extension's Info.plist as
/// `LiveUpdatesLayoutVersion`, so that `LiveUpdates.diagnose()` can report a
/// layout file that does not use the newer building blocks. A file without
/// the comment (written before 0.5.7) is version 1.
///
/// Raised only when the layout file itself must change for a feature (2:
/// `LiveUpdatesExpandedLeading` for `IosLiveUpdateOptions.expandedLeading`).
const iosWidgetLayoutVersion = 2;

/// The comment in the layout file that states its version, followed by the
/// number.
const iosWidgetLayoutMarker = '// live_updates layout version:';
