import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/src/cli/create.dart';

void main() {
  late Directory root;
  late String android;
  setUp(() {
    root = Directory.systemTemp.createTempSync('lu_ca_');
    android = '${root.path}/android';
    Directory('$android/app/src/main').createSync(recursive: true);
  });
  tearDown(() => root.deleteSync(recursive: true));

  Future<int> run([List<String> extra = const []]) => create([
    'android',
    '--android-dir',
    android,
    ...extra,
  ], androidTemplates: Directory('lib/src/cli/android_layout'));

  File res(String path) => File('$android/app/src/main/res/$path');

  test('writes both layouts and the keep file', () async {
    expect(await run(), 0);
    final collapsed = res('layout/live_update_custom.xml').readAsStringSync();
    final expanded = res('layout/live_update_custom_expanded.xml')
        .readAsStringSync();
    for (final id in [
      'live_update_title',
      'live_update_body',
      'live_update_progress',
      'live_update_timer',
    ]) {
      expect(collapsed, contains('@+id/$id"'), reason: id);
      expect(expanded, contains('@+id/$id"'), reason: id);
    }
    expect(expanded, contains('@+id/live_update_image"'));
    expect(expanded, contains('@+id/live_update_extra_status"'));
    expect(collapsed, contains("AndroidCustomLayout('live_update_custom'"));
    expect(collapsed, isNot(contains('{{name}}')));
    // No background color, so the system frame's colors show through.
    expect(collapsed, isNot(contains('android:background')));
    expect(expanded, isNot(contains('android:background')));
    expect(
      res('raw/live_updates_keep.xml').readAsStringSync(),
      contains('tools:keep="@layout/live_update_*"'),
    );
  });

  test('keeps your files unless --force', () async {
    expect(await run(), 0);
    res('layout/live_update_custom.xml').writeAsStringSync('<!-- mine -->');
    res('raw/live_updates_keep.xml').writeAsStringSync('<!-- my keep -->');
    expect(await run(), 0);
    expect(
      res('layout/live_update_custom.xml').readAsStringSync(),
      '<!-- mine -->',
    );
    expect(await run(['--force']), 0);
    expect(
      res('layout/live_update_custom.xml').readAsStringSync(),
      contains('live_update_title'),
    );
    // Your version is kept as a copy, outside res/: Android builds accept
    // only resource files there.
    expect(
      File('$android/app/live_updates_backup/live_update_custom.xml.bak')
          .readAsStringSync(),
      '<!-- mine -->',
    );
    expect(
      Directory('$android/app/src/main/res/layout')
          .listSync()
          .map((f) => f.uri.pathSegments.last),
      {'live_update_custom.xml', 'live_update_custom_expanded.xml'},
    );
    // The keep file may list your own layouts: never replaced.
    expect(
      res('raw/live_updates_keep.xml').readAsStringSync(),
      '<!-- my keep -->',
    );
  });

  test('--layout names the files', () async {
    expect(await run(['--layout', 'live_update_courier']), 0);
    expect(res('layout/live_update_courier.xml').existsSync(), isTrue);
    expect(res('layout/live_update_courier_expanded.xml').existsSync(), isTrue);
    expect(
      res('layout/live_update_courier.xml').readAsStringSync(),
      contains("expanded: 'live_update_courier_expanded'"),
    );
  });

  test('rejects names that are not resource names', () async {
    for (final name in ['Courier', '1courier', 'my-layout', '', 'class']) {
      expect(await run(['--layout', name]), 64, reason: name);
    }
  });

  test('needs an Android app project', () async {
    expect(await create(['android', '--android-dir', '${root.path}/none']), 66);
  });

  test('the example layouts are the generated ones', () {
    final dir = Directory('lib/src/cli/android_layout');
    const example = 'example/android/app/src/main/res';
    for (final (template, file) in [
      ('layout.xml.tmpl', 'layout/live_update_custom.xml'),
      ('layout_expanded.xml.tmpl', 'layout/live_update_custom_expanded.xml'),
      ('keep.xml.tmpl', 'raw/live_updates_keep.xml'),
    ]) {
      expect(
        File('$example/$file').readAsStringSync(),
        File('${dir.path}/$template')
            .readAsStringSync()
            .replaceAll('{{name}}', 'live_update_custom'),
        reason: file,
      );
    }
  });

  test('the templates fit what the library binds', () {
    final dir = Directory('lib/src/cli/android_layout');
    final collapsed = File('${dir.path}/layout.xml.tmpl').readAsStringSync();
    // Platform text appearances only: no extra dependency.
    expect(collapsed, isNot(contains('Compat')));
    expect(collapsed, contains('TextAppearance.Material.Notification'));
    expect(collapsed, contains('<Chronometer'));
    expect(collapsed, contains('<ProgressBar'));
  });

  group('symbolic links', () {
    late Directory outside;
    setUp(() => outside = Directory('${root.path}/outside')..createSync());

    /// Everything in the app and outside it, with the content of files.
    Map<String, String> tree() => {
      for (final e in root.listSync(recursive: true, followLinks: false))
        e.path: e is File ? e.readAsStringSync() : '',
    };

    test('stop the command before it writes anything', () async {
      final target = File('${outside.path}/target')..writeAsStringSync('own');
      final backups = '$android/app/live_updates_backup';
      final cases = <String, String>{
        res('layout').path: outside.path,
        res('layout/live_update_custom.xml').path: target.path,
        // The last file written, and one whose target does not exist.
        res('raw/live_updates_keep.xml').path: '${outside.path}/missing',
        backups: outside.path,
        '$backups/live_update_custom.xml.bak': target.path,
      };
      for (final MapEntry(key: path, value: to) in cases.entries) {
        if (path.startsWith(backups)) {
          res('layout/live_update_custom.xml')
            ..createSync(recursive: true)
            ..writeAsStringSync('<!-- mine -->');
        }
        final link = Link(path)..createSync(to, recursive: true);
        final before = tree();
        expect(await run(['--force']), 73, reason: path);
        expect(tree(), before, reason: path);
        link.deleteSync();
        if (res('').existsSync()) res('').parent.deleteSync(recursive: true);
        final made = Directory(backups);
        if (made.existsSync()) made.deleteSync(recursive: true);
        Directory('$android/app/src/main').createSync(recursive: true);
      }
    });

    test('are fine for files that are kept', () async {
      expect(await run(), 0);
      final own = File('${outside.path}/layout.xml')
        ..writeAsStringSync('<!-- mine -->');
      final layout = res('layout/live_update_custom.xml')..deleteSync();
      Link(layout.path).createSync(own.path);
      expect(await run(), 0);
      expect(own.readAsStringSync(), '<!-- mine -->');
      expect(await run(['--force']), 73);
      expect(own.readAsStringSync(), '<!-- mine -->');
    });

    test('are fine for res/ and the Android directory', () async {
      Link('$android/app/src/main/res').createSync(outside.path);
      expect(await run(), 0);
      expect(
        File('${outside.path}/layout/live_update_custom.xml').existsSync(),
        isTrue,
      );
      final link = Link('${root.path}/linked')..createSync(android);
      expect(
        await create([
          'android',
          '--android-dir',
          link.path,
          '--force',
        ], androidTemplates: Directory('lib/src/cli/android_layout')),
        0,
      );
    });
  });

  test('keeps every backup', () async {
    expect(await run(), 0);
    for (final text in ['<!-- 1 -->', '<!-- 2 -->', '<!-- 3 -->']) {
      res('layout/live_update_custom.xml').writeAsStringSync(text);
      expect(await run(['--force']), 0);
    }
    final backups = '$android/app/live_updates_backup/live_update_custom.xml';
    expect(File('$backups.bak').readAsStringSync(), '<!-- 1 -->');
    expect(File('$backups.bak.1').readAsStringSync(), '<!-- 2 -->');
    expect(File('$backups.bak.2').readAsStringSync(), '<!-- 3 -->');
  });
}
