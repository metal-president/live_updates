import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The iOS and Android builds of the plugin carry the package version too.
void main() {
  final version = RegExp(
    r'^version:\s*(\S+)',
    multiLine: true,
  ).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1);

  test('the podspec has the version of the pubspec', () {
    final podspec = File('ios/live_updates.podspec').readAsStringSync();
    final match = RegExp(
      r"^\s*s\.version\s*=\s*'([^']*)'",
      multiLine: true,
    ).firstMatch(podspec);
    expect(match?.group(1), version);
  });

  test('the Android library has the version of the pubspec', () {
    final gradle = File('android/build.gradle.kts').readAsStringSync();
    final match = RegExp(
      r'^version = "([^"]*)"',
      multiLine: true,
    ).firstMatch(gradle);
    expect(match?.group(1), version);
  });
}
