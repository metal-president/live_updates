import 'dart:io';

import 'package:live_updates/src/widget_template_version.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('example widget uses the same LiveUpdatesAttributes as the plugin', () {
    const name = 'LiveUpdatesAttributes.swift';
    final plugin = File('ios/live_updates/Sources/live_updates/$name');
    final example = File('example/ios/LiveUpdatesWidget/$name');
    expect(example.readAsStringSync(), plugin.readAsStringSync());
  });

  test('views that VoiceOver reads hide while content is hidden', () {
    // Under redaction VoiceOver must not read the values of a view the
    // system draws as placeholders (the public content is drawn unredacted,
    // where the redaction reasons are empty).
    final source = File('lib/src/cli/ios_widget/Views.swift.tmpl')
        .readAsStringSync();
    final structs = RegExp(
      r'^(?:private )?struct (\w+)[^\n]*\{\n(.*?)^\}\n',
      multiLine: true,
      dotAll: true,
    ).allMatches(source);
    final unhidden = [
      for (final m in structs)
        if (RegExp(r'\.accessibility(Element|Label|Value)\(').hasMatch(m[2]!) &&
            !RegExp(r'\.accessibilityHidden\([^)]*!redactionReasons\.isEmpty\)')
                .hasMatch(m[2]!))
          m[1],
    ];
    expect(unhidden, isEmpty);
    expect(
      [for (final m in structs) m[1]],
      containsAll([
        'LiveUpdatesMetricsRow',
        'LiveUpdatesJourneyRow',
        'LiveUpdatesProgressBar',
      ]),
    );
  });

  test('widget templates use the name placeholder', () {
    final dir = Directory('lib/src/cli/ios_widget');
    for (final f in [
      'LiveActivityWidget.swift.tmpl',
      'WidgetBundle.swift.tmpl',
    ]) {
      expect(File('${dir.path}/$f').readAsStringSync(), contains('{{name}}'));
    }
  });

  test('example widget files match the templates', () {
    const templates = 'lib/src/cli/ios_widget';
    for (final (template, name) in [
      ('Views.swift.tmpl', 'LiveUpdatesViews.swift'),
      ('LiveActivityWidget.swift.tmpl', 'LiveUpdatesWidgetLiveActivity.swift'),
    ]) {
      final expected = File('$templates/$template')
          .readAsStringSync()
          .replaceAll('{{name}}', 'LiveUpdatesWidget')
          .replaceAll('{{layoutVersion}}', '$iosWidgetLayoutVersion');
      // The example adds a layout of its own between example-only markers.
      final example = File('example/ios/LiveUpdatesWidget/$name')
          .readAsStringSync()
          .replaceAll(
            RegExp(
              r'\n+[ \t]*// example-only:begin\n.*?// example-only:end\n',
              dotAll: true,
            ),
            '\n',
          );
      expect(example, expected, reason: name);
    }
  });

  test('the building blocks show publicContent while private data is '
      'hidden', () {
    final views = File('lib/src/cli/ios_widget/Views.swift.tmpl')
        .readAsStringSync();
    expect(views, contains('struct LiveUpdatesPublicLockScreen'));
    expect(views, contains('struct LiveUpdatesExpandedCenter'));
    expect(views, contains('func liveUpdatesShowsPublic('));
    // The system uses either reason while it hides private data.
    expect(views, contains('reasons.contains(.privacy)'));
    expect(views, contains('reasons.contains(.placeholder)'));
    for (final block in [
      'LiveUpdatesLockScreen',
      'LiveUpdatesExpandedCenter',
      'LiveUpdatesExpandedTrailing',
      'LiveUpdatesExpandedBottom',
      'LiveUpdatesCompactLeading',
      'LiveUpdatesCompactTrailing',
      'LiveUpdatesMinimal',
      'LiveUpdatesIslandIcon',
    ]) {
      final start = views.indexOf('struct $block: View {');
      expect(start, isNot(-1), reason: block);
      final end = views.indexOf('\n}\n', start);
      expect(
        views.substring(start, end),
        contains('liveUpdatesShowsPublic(redactionReasons)'),
        reason: block,
      );
    }
    final layout = File('lib/src/cli/ios_widget/LiveActivityWidget.swift.tmpl')
        .readAsStringSync();
    expect(layout, contains('LiveUpdatesExpandedCenter(state: state)'));
    expect(layout, contains('LiveUpdatesPublicLockScreen'));
  });

  test('the layout shows endedContent once the activity is stale', () {
    // Next to the type, so the plugin's Swift tests reach them.
    final state = File(
      'ios/live_updates/Sources/live_updates/LiveUpdatesAttributes.swift',
    ).readAsStringSync();
    expect(state, contains('func liveUpdatesShown(isStale: Bool)'));
    expect(state, contains('var liveUpdatesEndedState'));
    final layout = File('lib/src/cli/ios_widget/LiveActivityWidget.swift.tmpl')
        .readAsStringSync();
    // Both the Lock Screen and the Dynamic Island use the switched state.
    expect(
      'liveUpdatesShown(isStale: context.isStale)'.allMatches(layout),
      hasLength(2),
    );
    expect(layout, isNot(contains('(state: context.state')));
  });

  test('every Dynamic Island region switches on the layout', () {
    final layout = File('lib/src/cli/ios_widget/LiveActivityWidget.swift.tmpl')
        .readAsStringSync();
    // Like the Lock Screen, each region has a `switch state.layout` whose
    // default is the building block, so a layout of your own can replace
    // any region.
    for (final call in [
      'LiveUpdatesLockScreen(state: state, activityID: context.activityID)',
      'LiveUpdatesExpandedLeading(state: state)',
      'LiveUpdatesExpandedTrailing(state: state)',
      'LiveUpdatesExpandedCenter(state: state)',
      'LiveUpdatesExpandedBottom(state: state, activityID: context.activityID)',
      'LiveUpdatesCompactLeading(state: state)',
      'LiveUpdatesCompactTrailing(state: state)',
      'LiveUpdatesMinimal(state: state)',
    ]) {
      expect(
        RegExp(
          r'switch state\.layout \{\n(?:\s*//[^\n]*\n)*\s*default:\n'
          r'(?:\s*//[^\n]*\n)*\s*'
          '${RegExp.escape(call)}'
          r'\n\s*\}',
        ).allMatches(layout),
        hasLength(1),
        reason: call,
      );
    }
  });

  test('the action intents build with Swift 6 and miss no quick result', () {
    final intent = File('lib/src/cli/ios_widget/ActionIntent.swift.tmpl')
        .readAsStringSync();
    // Swift 6 rejects mutable static state (a Runner in Swift 6 mode).
    expect(intent, isNot(contains('static var')));
    expect('static let title'.allMatches(intent), hasLength(2));
    expect('static let isDiscoverable'.allMatches(intent), hasLength(2));
    expect(intent, contains('static let authenticationPolicy'));
    // The observer is registered before the press is handed over:
    // notifications(named:) observes only once it is iterated.
    expect(intent, isNot(contains('notifications(named:')));
    final observe = intent.indexOf('addObserver(');
    expect(observe, isNot(-1));
    expect(observe, lessThan(intent.indexOf('enqueueAction:actionId:')));
    expect(intent, contains('removeObserver('));
    // Runs that ended before the press was handed over do not count.
    final arm = intent.indexOf(r'armed.withLock { $0 = true }');
    expect(arm, greaterThan(observe));
    expect(arm, lessThan(intent.indexOf('enqueueAction:actionId:')));
    // The example's copy is the template.
    expect(
      File('example/ios/LiveUpdatesWidget/LiveUpdatesActionIntent.swift')
          .readAsStringSync(),
      intent,
    );
  });

  test('the building blocks are listed as stable or marked internal', () {
    final views = File('lib/src/cli/ios_widget/Views.swift.tmpl')
        .readAsStringSync();
    final attributes = File(
      'ios/live_updates/Sources/live_updates/LiveUpdatesAttributes.swift',
    ).readAsStringSync();
    final intents = File('lib/src/cli/ios_widget/ActionIntent.swift.tmpl')
        .readAsStringSync();
    final doc = File('doc/ios-building-blocks.md').readAsStringSync();
    // Top-level types of the plugin's widget files with their doc comments
    // (not private ones, which a layout file cannot use).
    final types = [
      for (final file in [views, attributes, intents])
        ...RegExp(
          r'((?:^///[^\n]*\n)*)(?:@available[^\n]*\n)?'
          r'^(?:public )?(struct|enum|class) (\w+)',
          multiLine: true,
        ).allMatches(file),
    ];
    expect(types.length, greaterThan(40));
    for (final t in types) {
      final name = t.group(3)!;
      final internal = t.group(1)!.contains('Internal:');
      // `Name`, `Name(...)` or `Name.member`, not a file name.
      final listed = RegExp(
        '`$name'
        r'(`|\(|\.(?!swift))',
      ).hasMatch(doc);
      expect(
        internal != listed,
        isTrue,
        reason:
            '$name must be listed in doc/ios-building-blocks.md or have '
            'an "Internal:" doc comment, not both',
      );
    }
    // Every name the list gives exists.
    // Not file names (LiveUpdatesViews.swift).
    for (final m in RegExp(r'`(LiveUpdates\w+)\b(?!\.swift)').allMatches(doc)) {
      final name = m.group(1)!;
      expect(
        RegExp('(struct|enum|class) $name\\b').hasMatch(views) ||
            RegExp('(struct|enum|class) $name\\b').hasMatch(attributes),
        isTrue,
        reason: name,
      );
    }
    for (final m in RegExp(r'`(?:state\.)?(liveUpdates\w+)').allMatches(doc)) {
      final name = m.group(1)!;
      expect(
        RegExp('(func|var) $name\\b').hasMatch(views) ||
            RegExp('(func|var) $name\\b').hasMatch(attributes),
        isTrue,
        reason: name,
      );
    }
  });
}
