/// Version of the iOS widget files that `dart run live_updates:create ios`
/// writes, stored as `LiveUpdatesTemplateVersion` in the widget extension's
/// Info.plist. Raised whenever the generated files must be written again to
/// show what this package sends (such as new layout options), so that
/// `LiveUpdates.diagnose()` can report widget files that are older.
///
/// Plain Dart: the command line tool imports it too.
const iosWidgetTemplateVersion = 1;
