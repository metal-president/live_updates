import 'dart:io';

import 'create_android.dart';
import 'create_ios.dart';
import 'safe_write.dart';

const _usage =
    '''
Generates the platform files live_updates needs.

Usage: dart run live_updates:create [ios|android] [options]

  ios       The SwiftUI Live Activity widget extension (ios/<name>).
  android   A custom notification layout pair (android/app/src/main/res/layout).
  (none)    Both, for each platform folder the app has.

Options:
  --force           Also overwrite the files meant for you to edit (iOS:
                    <Name>LiveActivity.swift, <Name>Bundle.swift, Info.plist;
                    Android: the layouts). iOS LiveUpdatesAttributes.swift,
                    LiveUpdatesViews.swift and LiveUpdatesActionIntent.swift
                    are always updated.
  -h, --help        Show this help

iOS options:
  --name <Name>     Extension target name (default: LiveUpdatesWidget)
  --ios-dir <dir>   Flutter iOS directory (default: ios)
  --app-group <id>  App Group shared with the widget for images
                    (default: group.<app bundle id>)
  --no-app-group    Do not set up an App Group
  --no-xcode        Only write the widget sources; do not change
                    Runner.xcodeproj, Info.plist or entitlements

Android options:
  --layout <name>   Layout resource name (default: $defaultAndroidLayout);
                    also writes <name>_expanded
  --android-dir <dir>
                    Flutter Android directory (default: android)
''';

/// Options that take a value, by the platform they belong to (`null`: both).
const _valueOptions = {
  '--name': 'ios',
  '--ios-dir': 'ios',
  '--app-group': 'ios',
  '--layout': 'android',
  '--android-dir': 'android',
};

/// Entry point of `dart run live_updates:create`.
///
/// [iosTemplates] and [androidTemplates] override where the templates are
/// read from (tests run without package URI resolution).
Future<int> create(
  List<String> args, {
  Directory? iosTemplates,
  Directory? androidTemplates,
}) async {
  String? platform;
  final values = <String, String>{};
  var force = false;
  var noAppGroup = false;
  var noXcode = false;
  for (var i = 0; i < args.length; i++) {
    final arg = args[i];
    if (_valueOptions.containsKey(arg)) {
      if (i + 1 >= args.length || args[i + 1].startsWith('--')) {
        stderr.write('$arg needs a value\n\n$_usage');
        return 64;
      }
      values[arg] = args[++i];
      continue;
    }
    // The platform, anywhere among the options.
    if (!arg.startsWith('-')) {
      if (platform != null || (arg != 'ios' && arg != 'android')) {
        stderr.write('Unknown platform "$arg"\n\n$_usage');
        return 64;
      }
      platform = arg;
      continue;
    }
    switch (arg) {
      case '--force':
        force = true;
      case '--no-app-group':
        noAppGroup = true;
      case '--no-xcode':
        noXcode = true;
      case '-h' || '--help':
        stdout.write(_usage);
        return 0;
      default:
        stderr.write('Unknown option $arg\n\n$_usage');
        return 64;
    }
  }
  // An option of the other platform is a mistake in the command.
  final other = platform == null
      ? null
      : [
          ...values.keys.where((k) => _valueOptions[k] != platform),
          if (platform == 'android' && noAppGroup) '--no-app-group',
          if (platform == 'android' && noXcode) '--no-xcode',
        ];
  if (other != null && other.isNotEmpty) {
    stderr.write(
      '${other.join(', ')} is not an option for $platform\n\n$_usage',
    );
    return 64;
  }

  final iosDir = values['--ios-dir'] ?? 'ios';
  final androidDir = values['--android-dir'] ?? 'android';
  var ios = platform == null || platform == 'ios';
  var android = platform == null || platform == 'android';
  if (platform == null) {
    // Both: only the platforms the app has.
    ios = Directory('$iosDir/Runner.xcodeproj').existsSync();
    android = Directory('$androidDir/app/src/main').existsSync();
    if (!ios && !android) {
      stderr.writeln(
        'Neither $iosDir nor $androidDir has an app project. Run from your '
        'app root.',
      );
      return 66;
    }
    // A name given for a platform the app lacks is a mistake in the command.
    for (final (has, option) in [
      (ios, '--name'),
      (ios, '--app-group'),
      (android, '--layout'),
    ]) {
      if (!has && values.containsKey(option)) {
        stderr.writeln(
          '$option was given, but ${_valueOptions[option] == 'ios' ? iosDir : androidDir} '
          'has no app project.',
        );
        return 66;
      }
    }
    if (!ios) stdout.writeln('skip   iOS (no $iosDir/Runner.xcodeproj)');
    if (!android) {
      stdout.writeln('skip   Android (no $androidDir/app/src/main)');
    }
  }
  final name = values['--name'] ?? 'LiveUpdatesWidget';
  final appGroup = noAppGroup ? null : values['--app-group'] ?? 'auto';
  final layout = values['--layout'] ?? defaultAndroidLayout;
  // For both platforms before the first write: the arguments, then links.
  final mistake =
      (ios
          ? checkIosArguments(name: name, iosDir: iosDir, appGroup: appGroup)
          : null) ??
      (android
          ? checkAndroidArguments(layout: layout, androidDir: androidDir)
          : null);
  if (mistake != null) return mistake;
  if (hasLink([
    if (ios)
      ...iosWritePaths(
        name: name,
        iosDir: iosDir,
        force: force,
        editXcode: !noXcode,
        appGroup: appGroup,
      ),
    if (android)
      ...androidWritePaths(
        layout: layout,
        androidDir: androidDir,
        force: force,
      ),
  ])) {
    return linkExitCode;
  }
  if (ios) {
    final result = await createIos(
      name: name,
      iosDir: iosDir,
      appGroup: appGroup,
      editXcode: !noXcode,
      force: force,
      templates: iosTemplates,
    );
    if (result != 0) return result;
  }
  if (android) {
    if (ios) stdout.writeln();
    return createAndroid(
      layout: layout,
      androidDir: androidDir,
      force: force,
      templates: androidTemplates,
    );
  }
  return 0;
}
