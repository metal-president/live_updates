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
    // The system uses either reason while it hides private data.
    expect(
      views,
      contains(
        '  func liveUpdatesShowsPublic(_ reasons: RedactionReasons) -> Bool {\n'
        '    (reasons.contains(.privacy) || reasons.contains(.placeholder)) '
        '&& publicContent != nil\n'
        '  }\n',
      ),
    );
    String code(String block) {
      final start = views.indexOf('struct $block: View {');
      expect(start, isNot(-1), reason: block);
      final end = views.indexOf('\n}\n', start);
      return views
          .substring(start, end)
          .replaceAll(RegExp(r'^ *//.*\n', multiLine: true), '');
    }

    // Each block of the island first takes the state to show. All that
    // follows uses that one; only the colors come from the full content.
    const body = '  var body: some View {\n';
    for (final block in [
      'LiveUpdatesExpandedLeading',
      'LiveUpdatesExpandedTrailing',
      'LiveUpdatesExpandedBottom',
      'LiveUpdatesCompactLeading',
      'LiveUpdatesCompactTrailing',
      'LiveUpdatesMinimal',
      'LiveUpdatesIslandIcon',
    ]) {
      final [before, after] = code(block).split(body);
      const shown =
          '    let isPublic = '
          'self.state.liveUpdatesShowsPublic(redactionReasons)\n'
          '    let state = '
          'isPublic ? self.state.liveUpdatesPublicState : self.state\n';
      expect(after, startsWith(shown), reason: block);
      expect(
        after.substring(shown.length),
        isNot(contains('self.state')),
        reason: block,
      );
      expect(
        before
            .replaceFirst('  let state: LiveUpdatesAttributes', '')
            .replaceFirst('LiveUpdatesPalette(state, ', ''),
        isNot(matches(RegExp(r'\bstate\b'))),
        reason: block,
      );
    }
    final center = code('LiveUpdatesExpandedCenter').split(body).last;
    expect(
      center,
      startsWith(
        '    let isPublic = self.state.liveUpdatesShowsPublic(redactionReasons)\n'
        '    Text(isPublic ? state.liveUpdatesPublicState.title : state.title)\n',
      ),
    );
    expect(RegExp(r'\bstate\b').allMatches(center), hasLength(3));
    // The Lock Screen shows another view.
    expect(
      code('LiveUpdatesLockScreen').split(body).last,
      startsWith(
        '    if state.liveUpdatesShowsPublic(redactionReasons) {\n'
        '      LiveUpdatesPublicLockScreen(state: state)\n'
        '    } else {\n',
      ),
    );
    final lockScreen = code('LiveUpdatesPublicLockScreen').split(body).last;
    expect(
      lockScreen,
      startsWith('    let shown = state.liveUpdatesPublicState\n'),
    );
    expect(lockScreen, contains('LiveUpdatesStandardRow(state: shown, '));
    // The state above, the label of the row, and the last line.
    expect(RegExp(r'\bstate\b').allMatches(lockScreen), hasLength(3));
    expect(
      lockScreen,
      contains('.liveUpdatesUnredacted(state.publicContent != nil)'),
    );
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

  test('requiresUnlock buttons run the intent that asks for the unlock', () {
    final views = File('lib/src/cli/ios_widget/Views.swift.tmpl')
        .readAsStringSync();
    // One that opens the app is a link.
    expect(
      views,
      contains(
        '        if action.opensApp, '
        'let url = action.liveUpdatesURL(activityID: activityID) {\n'
        '          Link(',
      ),
    );
    // The only buttons that run in the background: without the unlock only in
    // the else of requiresUnlock.
    expect(
      RegExp(r'LiveUpdates\w*ActionIntent\(').allMatches(views),
      hasLength(2),
    );
    expect(
      RegExp(
        r'if action\.requiresUnlock \{\s*Button\(\s*'
        r'intent: LiveUpdatesSecureActionIntent\([^}]*\}[^}]*'
        r'\} else \{\s*Button\(intent: LiveUpdatesActionIntent\(',
      ).hasMatch(views),
      isTrue,
    );
    final intents = File('lib/src/cli/ios_widget/ActionIntent.swift.tmpl')
        .readAsStringSync();
    expect(
      RegExp(
        r'struct LiveUpdatesSecureActionIntent: LiveActivityIntent \{[^}]*'
        r'static let authenticationPolicy: IntentAuthenticationPolicy = '
        r'\.requiresAuthentication\n',
      ).hasMatch(intents),
      isTrue,
    );
    // Only that one tells the plugin that the press came after the unlock, by
    // the plugin's method for such presses.
    expect(
      RegExp(
        r'let secure = NSSelectorFromString\("enqueueSecureAction:actionId:"\)\n'
        r'(?: *//.*\n)*'
        r' *let enqueue =\n'
        r' *unlocked && bridge\.responds\(to: secure\)\n'
        r' *\? secure : NSSelectorFromString\("enqueueAction:actionId:"\)\n'
        r' *guard let result = bridge\.perform\(enqueue, with: activityId, ',
      ).hasMatch(intents),
      isTrue,
    );
    expect('NSSelectorFromString'.allMatches(intents), hasLength(2));
    final bridge = File(
      'ios/live_updates/Sources/live_updates/LiveUpdatesBridge.swift',
    ).readAsStringSync();
    expect(bridge, contains('@objc(enqueueSecureAction:actionId:)'));
    expect(bridge, contains('@objc(enqueueAction:actionId:)'));
    expect('unlocked: true'.allMatches(intents), hasLength(1));
    expect(
      intents.indexOf('unlocked: true'),
      greaterThan(intents.indexOf('LiveUpdatesSecureActionIntent: ')),
    );
    expect(intents, contains('unlocked: Bool = false'));
    expect(
      File('ios/live_updates/Sources/live_updates/LiveUpdatesBridge.swift')
          .readAsStringSync(),
      contains('@objc(enqueueSecureAction:actionId:)'),
    );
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

  test('only the expanded island limits the text size', () {
    // Larger text there cuts off the buttons: the island cannot grow. The
    // Lock Screen follows the text size of the user.
    final source = File('lib/src/cli/ios_widget/Views.swift.tmpl')
        .readAsStringSync();
    final limited = [
      for (final m in RegExp(
        r'^(?:private )?struct (\w+)[^\n]*\{\n(.*?)^\}\n',
        multiLine: true,
        dotAll: true,
      ).allMatches(source))
        if (m[2]!.contains('.dynamicTypeSize(')) m[1],
    ];
    expect(limited, [
      'LiveUpdatesExpandedCenter',
      'LiveUpdatesExpandedLeading',
      'LiveUpdatesExpandedTrailing',
      'LiveUpdatesExpandedBottom',
    ]);
    expect(
      RegExp(r'\.dynamicTypeSize\(\.\.\.DynamicTypeSize\.xLarge\)')
          .allMatches(source)
          .length,
      4,
    );
    expect('.dynamicTypeSize('.allMatches(source).length, 4);
    // The layout file, which is yours, needs no change for it.
    expect(
      File('lib/src/cli/ios_widget/LiveActivityWidget.swift.tmpl')
          .readAsStringSync(),
      isNot(contains('dynamicTypeSize')),
    );
  });

  test('a progress ring beside the expanded title has a fixed size', () {
    // Without one it fills the region and pushes the buttons out.
    final views = File('lib/src/cli/ios_widget/Views.swift.tmpl')
        .readAsStringSync();
    for (final side in ['Leading', 'Trailing']) {
      final region = RegExp(
        '^struct LiveUpdatesExpanded$side: View \\{\\n(.*?)^\\}\\n',
        multiLine: true,
        dotAll: true,
      ).firstMatch(views)![1]!;
      expect(
        region,
        contains(
          'LiveUpdatesIslandItem(state: state, content: "progress")'
          '.frame(width: 36, height: 36)',
        ),
        reason: side,
      );
    }
  });

  test('the expanded trailing icon and ring look like the leading ones', () {
    final views = File('lib/src/cli/ios_widget/Views.swift.tmpl')
        .readAsStringSync();
    for (final side in ['Leading', 'Trailing']) {
      final region = RegExp(
        '^struct LiveUpdatesExpanded$side: View \\{\\n(.*?)^\\}\\n',
        multiLine: true,
        dotAll: true,
      ).firstMatch(views)![1]!;
      expect(region, contains('.tint(palette.tint)'), reason: side);
      expect(
        region,
        contains(
          'LiveUpdatesIslandIcon(state: state).frame(width: 40, height: 40)',
        ),
        reason: side,
      );
    }
  });

  test(
    'a progress bar at the bottom of the island keeps clear of the corners',
    () {
      final views = File('lib/src/cli/ios_widget/Views.swift.tmpl')
          .readAsStringSync();
      expect(
        views,
        contains(
          '.modifier(LiveUpdatesCornerInset(edge: hasButtons ? [] : .horizontal, length: 12))',
        ),
      );
    },
  );

  test('the compact trailing item keeps clear of the leading one', () {
    // With two Live Activities on a wide island (iOS 27), both sides of each
    // are next to each other.
    final views = File('lib/src/cli/ios_widget/Views.swift.tmpl')
        .readAsStringSync();
    final trailing = RegExp(
      r'^struct LiveUpdatesCompactTrailing: View \{\n(.*?)^\}\n',
      multiLine: true,
      dotAll: true,
    ).firstMatch(views)![1]!;
    expect(trailing, contains('.modifier(LiveUpdatesLimitedWidthGap())'));
    expect('LiveUpdatesLimitedWidthGap()'.allMatches(views), hasLength(1));
    expect(views, contains('.padding(.leading, limitedInWidth ? 3 : 0)'));
  });

  test('the expanded island makes room only for buttons that are shown', () {
    // Before iOS 17 the content can have actions, but no button is drawn.
    final bottom =
        RegExp(
          r'^struct LiveUpdatesExpandedBottom: View \{\n(.*?)^\}\n',
          multiLine: true,
          dotAll: true,
        ).firstMatch(
          File('lib/src/cli/ios_widget/Views.swift.tmpl').readAsStringSync(),
        )![1]!;
    expect(bottom, isNot(contains('actions.isEmpty')));
    expect(bottom, contains('LiveUpdatesActionButtons.shown(state.actions)'));
    // And keeps them clear of the rounded corners, whatever is above them.
    expect(
      bottom,
      matches(
        RegExp(
          r'LiveUpdatesActionButtons\([^)]*\)\s*'
          r'\.modifier\(LiveUpdatesCornerInset\(edge: \.horizontal\)\)',
        ),
      ),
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
