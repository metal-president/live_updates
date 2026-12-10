import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Runs the `create ios` Ruby script (lib/src/cli/ios_widget/add_target.rb.tmpl)
/// on a copy of the example's Xcode project.
void main() {
  bool hasGem;
  try {
    hasGem =
        Process.runSync('ruby', ['-e', "require 'xcodeproj'"]).exitCode == 0;
  } on ProcessException {
    hasGem = false; // No Ruby.
  }
  // CI installs the gem: there a missing gem fails the tests instead.
  final skip = hasGem || Platform.environment['CI'] == 'true'
      ? false
      : 'needs Ruby with the xcodeproj gem';

  late Directory root;
  late String project;
  setUp(() {
    root = Directory.systemTemp.createTempSync('lu_at_');
    project = '${root.path}/ios/Runner.xcodeproj';
    Directory(project).createSync(recursive: true);
    for (final f in ['project.pbxproj']) {
      File('example/ios/Runner.xcodeproj/$f').copySync('$project/$f');
    }
  });
  tearDown(() => root.deleteSync(recursive: true));

  ProcessResult ruby(String script, List<String> args) {
    final file = File('${root.path}/script.rb')..writeAsStringSync(script);
    return Process.runSync('ruby', [file.path, ...args]);
  }

  ProcessResult addTarget(String name, String extDir) => ruby(
    File('lib/src/cli/ios_widget/add_target.rb.tmpl')
        .readAsStringSync()
        .replaceAll('{{name}}', name),
    [project, name, extDir, ''],
  );

  /// Build settings by configuration name of [target].
  Map<String, Map<String, Object?>> settings(String target) {
    final result = ruby(
      '''
require 'xcodeproj'
require 'json'
t = Xcodeproj::Project.open(ARGV[0]).targets.find { |t| t.name == ARGV[1] }
puts JSON.generate(t.build_configurations.to_h { |c| [c.name, c.build_settings] })
''',
      [project, target],
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return (jsonDecode(result.stdout as String) as Map).map(
      (k, v) => MapEntry(k as String, (v as Map).cast<String, Object?>()),
    );
  }

  void expectPreviewSettings(Map<String, Map<String, Object?>> s) {
    expect(s['Debug'], containsPair('SWIFT_OPTIMIZATION_LEVEL', '-Onone'));
    expect(
      s['Debug']!['SWIFT_ACTIVE_COMPILATION_CONDITIONS'],
      contains('DEBUG'),
    );
    expect(s['Debug'], containsPair('ENABLE_PREVIEWS', 'YES'));
    for (final c in ['Release', 'Profile']) {
      expect(s[c], isNot(contains('SWIFT_ACTIVE_COMPILATION_CONDITIONS')));
      expect(s[c], isNot(contains('ENABLE_PREVIEWS')));
    }
  }

  const podSettings = ['OTHER_LDFLAGS', 'OTHER_SWIFT_FLAGS'];

  /// The widget does not inherit the settings of Runner's pods.
  void expectNoPodSettings(Map<String, Map<String, Object?>> s) {
    for (final c in ['Debug', 'Release', 'Profile']) {
      for (final key in podSettings) {
        expect(s[c], containsPair(key, ''));
      }
    }
  }

  /// The widget's settings for pods are left out (inherited).
  void expectPodSettingsLeftOut(Map<String, Map<String, Object?>> s) {
    for (final c in ['Debug', 'Release', 'Profile']) {
      for (final key in podSettings) {
        expect(s[c], isNot(contains(key)));
      }
    }
  }

  /// Removes the settings for pods from the example widget, as in a widget
  /// created before live_updates 0.7.5, then sets OTHER_LDFLAGS and
  /// OTHER_SWIFT_FLAGS of Debug to [ldflags] and [swiftFlags] when given.
  void stripPodSettings({String? ldflags, String? swiftFlags}) {
    final strip = ruby(
      '''
require 'xcodeproj'
p = Xcodeproj::Project.open(ARGV[0])
t = p.targets.find { |t| t.name == 'LiveUpdatesWidget' }
t.build_configurations.each do |c|
  %w[OTHER_LDFLAGS OTHER_SWIFT_FLAGS].each { |k| c.build_settings.delete(k) }
end
debug = t.build_configurations.find { |c| c.name == 'Debug' }.build_settings
debug['OTHER_LDFLAGS'] = ARGV[1] unless ARGV[1].empty?
debug['OTHER_SWIFT_FLAGS'] = ARGV[2] unless ARGV[2].empty?
p.save
''',
      [project, ldflags ?? '', swiftFlags ?? ''],
    );
    expect(strip.exitCode, 0, reason: '${strip.stderr}');
  }

  test(
    'a new widget target builds Debug unoptimized with DEBUG for previews',
    () {
      final ext = Directory('${root.path}/ios/OtherWidget')..createSync();
      File('${ext.path}/OtherWidgetBundle.swift').writeAsStringSync('');
      final result = addTarget('OtherWidget', ext.path);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      final s = settings('OtherWidget');
      expectPreviewSettings(s);
      expectNoPodSettings(s);
    },
    skip: skip,
  );

  test('running again adds missing preview settings and keeps set ones', () {
    final strip = ruby(
      '''
require 'xcodeproj'
p = Xcodeproj::Project.open(ARGV[0])
t = p.targets.find { |t| t.name == 'LiveUpdatesWidget' }
t.build_configurations.each do |c|
  %w[SWIFT_OPTIMIZATION_LEVEL SWIFT_ACTIVE_COMPILATION_CONDITIONS ENABLE_PREVIEWS]
    .each { |k| c.build_settings.delete(k) }
end
t.build_configurations.find { |c| c.name == 'Debug' }
  .build_settings['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = 'DEBUG MINE'
p.save
''',
      [project],
    );
    expect(strip.exitCode, 0, reason: '${strip.stderr}');
    final result = addTarget(
      'LiveUpdatesWidget',
      'example/ios/LiveUpdatesWidget',
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('Xcode previews'));
    final s = settings('LiveUpdatesWidget');
    expectPreviewSettings(s);
    expect(
      s['Debug'],
      containsPair('SWIFT_ACTIVE_COMPILATION_CONDITIONS', 'DEBUG MINE'),
    );
    // Nothing left to set: no message the second time.
    expect(
      addTarget('LiveUpdatesWidget', 'example/ios/LiveUpdatesWidget').stdout,
      isNot(contains('Xcode previews')),
    );
  }, skip: skip);

  void stripPreviewSettings() {
    final strip = ruby(
      '''
require 'xcodeproj'
p = Xcodeproj::Project.open(ARGV[0])
t = p.targets.find { |t| t.name == 'LiveUpdatesWidget' }
t.build_configurations.each do |c|
  %w[SWIFT_OPTIMIZATION_LEVEL SWIFT_ACTIVE_COMPILATION_CONDITIONS ENABLE_PREVIEWS]
    .each { |k| c.build_settings.delete(k) }
end
p.save
''',
      [project],
    );
    expect(strip.exitCode, 0, reason: '${strip.stderr}');
  }

  test('settings an .xcconfig already provides are not added', () {
    stripPreviewSettings();
    // The widget's Debug configuration is based on Flutter/Debug.xcconfig.
    Directory('${root.path}/ios/Flutter').createSync();
    File('${root.path}/ios/Flutter/Debug.xcconfig').writeAsStringSync(
      '#include? "Pods/missing.xcconfig"\n#include "Previews.xcconfig"\n',
    );
    File('${root.path}/ios/Flutter/Previews.xcconfig').writeAsStringSync(
      '// Previews\nSWIFT_OPTIMIZATION_LEVEL = -Onone\n'
      'SWIFT_ACTIVE_COMPILATION_CONDITIONS = \$(inherited) DEBUG\n',
    );
    final result = addTarget(
      'LiveUpdatesWidget',
      'example/ios/LiveUpdatesWidget',
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final debug = settings('LiveUpdatesWidget')['Debug']!;
    expect(debug, isNot(contains('SWIFT_OPTIMIZATION_LEVEL')));
    expect(debug, isNot(contains('SWIFT_ACTIVE_COMPILATION_CONDITIONS')));
    expect(debug, containsPair('ENABLE_PREVIEWS', 'YES'));
    expect(result.stdout, isNot(contains('kept your settings')));
  }, skip: skip);

  test('an optimized .xcconfig value gets a target-level -Onone and why', () {
    stripPreviewSettings();
    Directory('${root.path}/ios/Flutter').createSync();
    File('${root.path}/ios/Flutter/Debug.xcconfig')
        .writeAsStringSync('SWIFT_OPTIMIZATION_LEVEL = -O\n');
    final result = addTarget(
      'LiveUpdatesWidget',
      'example/ios/LiveUpdatesWidget',
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(
      result.stdout,
      contains(
        'LiveUpdatesWidget (Debug): SWIFT_OPTIMIZATION_LEVEL = -Onone '
        '(inherited: -O)',
      ),
    );
    expect(
      settings('LiveUpdatesWidget')['Debug'],
      containsPair('SWIFT_OPTIMIZATION_LEVEL', '-Onone'),
    );
  }, skip: skip);

  test('xcconfig comments, project-relative includes and inherited values', () {
    stripPreviewSettings();
    // Flutter's Debug.xcconfig includes the Pods file relative to ios/.
    final pods = Directory('${root.path}/ios/Pods/Target Support Files')
      ..createSync(recursive: true);
    File('${pods.path}/Pods-Runner.debug.xcconfig')
        .writeAsStringSync('SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG\n');
    Directory('${root.path}/ios/Flutter').createSync();
    File('${root.path}/ios/Flutter/Debug.xcconfig').writeAsStringSync(
      '#include? "Pods/Target Support Files/Pods-Runner.debug.xcconfig"\n'
      'SWIFT_ACTIVE_COMPILATION_CONDITIONS = \$(inherited) FOO\n'
      'SWIFT_OPTIMIZATION_LEVEL = -Onone;// fast\n',
    );
    final result = addTarget(
      'LiveUpdatesWidget',
      'example/ios/LiveUpdatesWidget',
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    final debug = settings('LiveUpdatesWidget')['Debug']!;
    expect(debug, isNot(contains('SWIFT_OPTIMIZATION_LEVEL')));
    expect(debug, isNot(contains('SWIFT_ACTIVE_COMPILATION_CONDITIONS')));
    expect(result.stdout, isNot(contains('kept your settings')));
  }, skip: skip);

  test(
    'the example widget has the preview settings',
    () => expectPreviewSettings(settings('LiveUpdatesWidget')),
    skip: skip,
  );

  test('settings that keep previews from working are kept with a hint', () {
    final set = ruby(
      '''
require 'xcodeproj'
p = Xcodeproj::Project.open(ARGV[0])
t = p.targets.find { |t| t.name == 'LiveUpdatesWidget' }
t.build_configurations.find { |c| c.name == 'Debug' }
  .build_settings['SWIFT_ACTIVE_COMPILATION_CONDITIONS'] = 'MINE'
p.save
''',
      [project],
    );
    expect(set.exitCode, 0, reason: '${set.stderr}');
    final result = addTarget(
      'LiveUpdatesWidget',
      'example/ios/LiveUpdatesWidget',
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(
      result.stdout,
      contains('LiveUpdatesWidget (Debug): Xcode previews need'),
    );
    expect(
      settings('LiveUpdatesWidget')['Debug'],
      containsPair('SWIFT_ACTIVE_COMPILATION_CONDITIONS', 'MINE'),
    );
  }, skip: skip);

  test(
    'the example widget does not inherit the settings for pods',
    () => expectNoPodSettings(settings('LiveUpdatesWidget')),
    skip: skip,
  );

  test('running again empties the pod settings of an older widget once', () {
    stripPodSettings();
    final result = addTarget(
      'LiveUpdatesWidget',
      'example/ios/LiveUpdatesWidget',
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(
      result.stdout,
      contains(
        'LiveUpdatesWidget: set OTHER_LDFLAGS (Release, Debug, Profile) and '
        'OTHER_SWIFT_FLAGS (Release, Debug, Profile) to an empty value',
      ),
    );
    expectNoPodSettings(settings('LiveUpdatesWidget'));
    expect(
      addTarget('LiveUpdatesWidget', 'example/ios/LiveUpdatesWidget').stdout,
      isNot(contains('OTHER_')),
    );
  }, skip: skip);

  test('own settings that inherit the pods are kept with a hint', () {
    stripPodSettings(
      ldflags: r'$(inherited) -lmine',
      swiftFlags: r'$(inherited) -D MINE',
    );
    final pods = Directory(
      '${root.path}/ios/Pods/Target Support Files/Pods-Runner',
    )..createSync(recursive: true);
    File('${pods.path}/Pods-Runner.debug.xcconfig').writeAsStringSync(
      'OTHER_LDFLAGS = \$(inherited) -ObjC -framework "some_plugin"\n'
      'OTHER_SWIFT_FLAGS = \$(inherited) -D COCOAPODS -Xcc '
      '-fmodule-map-file="some_pod.modulemap"\n',
    );
    Directory('${root.path}/ios/Flutter').createSync();
    File('${root.path}/ios/Flutter/Debug.xcconfig').writeAsStringSync(
      '#include? "Pods/Target Support Files/Pods-Runner/'
      'Pods-Runner.debug.xcconfig"\n',
    );
    final result = addTarget(
      'LiveUpdatesWidget',
      'example/ios/LiveUpdatesWidget',
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(
      result.stdout,
      allOf(
        contains('LiveUpdatesWidget (Debug): OTHER_LDFLAGS includes'),
        contains('LiveUpdatesWidget (Debug): OTHER_SWIFT_FLAGS includes'),
      ),
    );
    final s = settings('LiveUpdatesWidget');
    // The gem may save a value with spaces as a list.
    expect('${s['Debug']!['OTHER_LDFLAGS']}', contains('-lmine'));
    expect('${s['Debug']!['OTHER_SWIFT_FLAGS']}', contains('MINE'));
    for (final key in podSettings) {
      expect(s['Release'], containsPair(key, ''));
    }
  }, skip: skip);

  test('a widget target in the Podfile keeps its pod settings', () {
    stripPodSettings();
    // Not a target for the widget: no effect.
    File('${root.path}/ios/Podfile').writeAsStringSync(
      "# target 'LiveUpdatesWidget'\n"
      "target 'LiveUpdatesWidget-Tests' do\nend\n",
    );
    expect(
      addTarget('LiveUpdatesWidget', 'example/ios/LiveUpdatesWidget').stdout,
      contains('to an empty value'),
    );
    stripPodSettings();
    // A non-ASCII comment must not stop the script, whatever the locale.
    File('${root.path}/ios/Podfile').writeAsStringSync(
      "# ウィジェット\ntarget 'Runner' do\n  target :LiveUpdatesWidget do\n"
      '  end\nend\n',
    );
    final result = addTarget(
      'LiveUpdatesWidget',
      'example/ios/LiveUpdatesWidget',
    );
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(
      result.stdout,
      contains('The Podfile has a target LiveUpdatesWidget'),
    );
    expectPodSettingsLeftOut(settings('LiveUpdatesWidget'));
  }, skip: skip);

  test('a widget that imports a module outside the SDK is left as it is', () {
    stripPodSettings();
    final ext = Directory('${root.path}/ios/LiveUpdatesWidget')..createSync();
    for (final f in Directory('example/ios/LiveUpdatesWidget').listSync()) {
      if (f is File && f.path.endsWith('.swift')) {
        f.copySync('${ext.path}/${f.uri.pathSegments.last}');
      }
    }
    File('${ext.path}/Mine.swift').writeAsStringSync(
      'import SwiftUI\n@preconcurrency internal import SomePodModule\n',
    );
    final result = addTarget('LiveUpdatesWidget', ext.path);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('LiveUpdatesWidget imports SomePodModule'));
    expectPodSettingsLeftOut(settings('LiveUpdatesWidget'));
  }, skip: skip);
}
