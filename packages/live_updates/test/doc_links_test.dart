// Links to the guides from code, messages and READMEs point to main on
// GitHub, also from published versions: the files and headings they name
// must stay.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

final _link = RegExp(
  r'blob/main/packages/live_updates/doc/([a-z0-9_-]+\.md)(?:#([a-z0-9_-]+))?',
);

/// GitHub's anchor for a Markdown heading.
String _slug(String heading) => heading
    .trim()
    .toLowerCase()
    .replaceAll('`', '')
    .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!)
    .replaceAll(RegExp(r'[^\w\- ]'), '')
    .replaceAll(' ', '-');

Set<String> _anchors(File file) {
  final anchors = <String>{};
  final seen = <String, int>{};
  var fenced = false;
  for (final line in file.readAsLinesSync()) {
    if (line.trimLeft().startsWith('```')) {
      fenced = !fenced;
      continue;
    }
    if (fenced) continue;
    final heading = RegExp(r'^#{1,6}\s+(.*)$').firstMatch(line);
    if (heading == null) continue;
    final slug = _slug(heading[1]!);
    final count = seen[slug] ?? 0;
    seen[slug] = count + 1;
    anchors.add(count == 0 ? slug : '$slug-$count');
  }
  return anchors;
}

void main() {
  test('links to the guides name files and headings that exist', () {
    final sources = [
      for (final dir in ['lib', 'android/src/main', 'ios', 'tool'])
        ...Directory(dir).listSync(recursive: true).whereType<File>(),
      File('README.md'),
      // Each version's CHANGELOG stays on pub.dev.
      File('CHANGELOG.md'),
      ...Directory('../live_updates_fcm/lib')
          .listSync(recursive: true)
          .whereType<File>(),
      File('../live_updates_fcm/README.md'),
      File('../live_updates_fcm/example/example.md'),
    ];
    final broken = <String>[];
    var links = 0;
    for (final source in sources) {
      final String text;
      try {
        text = source.readAsStringSync();
      } on FileSystemException {
        continue; // Not text.
      }
      for (final match in _link.allMatches(text)) {
        links++;
        final guide = File('doc/${match[1]}');
        if (!guide.existsSync()) {
          broken.add('${source.path}: ${match[0]} (no file)');
        } else if (match[2] case final anchor?
            when !_anchors(guide).contains(anchor)) {
          broken.add('${source.path}: ${match[0]} (no heading)');
        }
      }
    }
    expect(links, greaterThan(10), reason: 'the links were not found');
    expect(broken, isEmpty);
  });
}
