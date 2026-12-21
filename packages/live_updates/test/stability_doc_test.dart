import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The declarations marked `@experimental` in `lib/`, as `Type` or
/// `Type.member`.
Set<String> experimentalInSource() {
  final found = <String>{};
  final files = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'));
  final typeDeclaration = RegExp(
    r'^(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*'
    r'(?:class|enum|mixin|extension type)\s+(\w+)',
  );
  // The member's name: the first word followed by `;`, `=` or `(`.
  final member = RegExp(r'(\w+)\s*[;=(]');
  for (final file in files) {
    final lines = file.readAsLinesSync();
    String? type;
    for (var i = 0; i < lines.length; i++) {
      final declared = typeDeclaration.firstMatch(lines[i]);
      if (declared != null) type = declared.group(1);
      if (lines[i].trim() != '@experimental') continue;
      // The declaration follows the annotation (after other annotations).
      var j = i + 1;
      while (lines[j].trim().startsWith('@')) {
        j++;
      }
      final next = lines[j];
      final nextType = typeDeclaration.firstMatch(next);
      if (nextType != null) {
        found.add(nextType.group(1)!);
        continue;
      }
      final name = member.firstMatch(next)?.group(1);
      expect(name, isNotNull, reason: '${file.path}:${j + 1}: $next');
      found.add('$type.$name');
    }
  }
  return found;
}

/// The names listed between the experimental-api markers of
/// `doc/stability.md`.
Set<String> experimentalInDocs() {
  final text = File('doc/stability.md').readAsStringSync();
  final region = RegExp(
    r'<!-- experimental-api -->(.*?)<!-- /experimental-api -->',
    dotAll: true,
  ).firstMatch(text);
  expect(region, isNotNull, reason: 'doc/stability.md has no list');
  return RegExp(
    r'^\s*- `([\w.]+)`',
    multiLine: true,
  ).allMatches(region!.group(1)!).map((m) => m.group(1)!).toSet();
}

void main() {
  test('doc/stability.md lists exactly the @experimental APIs', () {
    final source = experimentalInSource();
    expect(source, isNotEmpty);
    expect(experimentalInDocs(), source);
  });

  test('constructor parameters of experimental fields are marked too', () {
    // The analyzer reports a named argument only when the parameter itself
    // is marked, not the field it initializes.
    final members = experimentalInSource().where((n) => n.contains('.'));
    final unmarked = <String>[];
    final typeDeclaration = RegExp(
      r'^(?:(?:abstract|base|final|interface|sealed|mixin)\s+)*'
      r'(?:class|enum|mixin|extension type)\s+(\w+)',
    );
    String? type;
    for (final (i, line) in File(
      'lib/src/models.dart',
    ).readAsLinesSync().indexed) {
      type = typeDeclaration.firstMatch(line)?.group(1) ?? type;
      for (final m in RegExp(
        r'(?:^\s*|[({,]\s*)(@experimental\s+)?this\.(\w+)',
      ).allMatches(line)) {
        if (members.contains('$type.${m.group(2)}') && m.group(1) == null) {
          unmarked.add('models.dart:${i + 1}: $type.${m.group(2)}');
        }
      }
    }
    expect(unmarked, isEmpty);
  });

  test('the experimental APIs are the ones the policy names', () {
    // Android custom layouts, Android 17 metrics and semantic colors.
    expect(experimentalInSource(), {
      'AndroidCustomLayout',
      'AndroidLiveUpdateOptions.customLayout',
      'LiveUpdateSemanticStyle',
      'AndroidLiveUpdateOptions.bodySemanticStyle',
      'AndroidLiveUpdateOptions.progressSemanticStyle',
      'AndroidProgressSegment.semanticStyle',
      'AndroidProgressPoint.semanticStyle',
      'LiveUpdateMetric.semanticStyle',
      'LiveUpdateContent.criticalMetric',
    });
  });
}
