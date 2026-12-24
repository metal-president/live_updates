import 'dart:io';
import 'dart:isolate';

import 'safe_write.dart';

/// Layout name used when none is given.
const defaultAndroidLayout = 'live_update_custom';

/// Prefix of the layout names that the generated keep file covers.
const _keptPrefix = 'live_update_';

/// `dart run live_updates:create android`: writes a collapsed and an
/// expanded notification layout (`<layout>.xml`, `<layout>_expanded.xml`)
/// to `<androidDir>/app/src/main/res/layout`, and
/// `res/raw/live_updates_keep.xml` so release builds keep them. Existing
/// files are kept unless [force], which keeps a copy of a changed layout in
/// `<androidDir>/app/live_updates_backup`.
///
/// [templates] overrides where the templates are read from (tests run
/// without package URI resolution).
Future<int> createAndroid({
  String layout = defaultAndroidLayout,
  String androidDir = 'android',
  bool force = false,
  Directory? templates,
}) async {
  final mistake = checkAndroidArguments(layout: layout, androidDir: androidDir);
  if (mistake != null) return mistake;
  final res = Directory(_resDir(androidDir));
  templates ??= await _templatesDir();
  final dir = templates;
  String render(String file) =>
      File('${dir.path}/$file')
          .readAsStringSync()
          .replaceAll('{{name}}', layout);

  final [collapsed, expanded] = _layoutPaths(androidDir, layout);
  final files = {
    collapsed: render('layout.xml.tmpl'),
    expanded: render('layout_expanded.xml.tmpl'),
  };
  for (final MapEntry(key: path, value: content) in files.entries) {
    final f = File(path);
    if (f.existsSync()) {
      if (!force) {
        stdout.writeln('keep   $path (yours to edit; --force replaces it)');
        continue;
      }
      final old = f.readAsStringSync();
      if (old == content) {
        stdout.writeln('same   $path');
        continue;
      }
      // It may hold your changes: keep a copy.
      final backup = writeBackup(_backupPath(androidDir, path), old);
      stdout.writeln('backup ${backup.path}');
    }
    f
      ..createSync(recursive: true)
      ..writeAsStringSync(content);
    stdout.writeln('write  $path');
  }
  // Shared by every layout: written once, as it may list your own layouts.
  final keep = File(_keepPath(androidDir));
  if (keep.existsSync()) {
    stdout.writeln('keep   ${keep.path}');
  } else {
    keep
      ..createSync(recursive: true)
      ..writeAsStringSync(render('keep.xml.tmpl'));
    stdout.writeln('write  ${keep.path}');
  }
  if (!layout.startsWith(_keptPrefix)) {
    stdout.writeln(
      '\n"$layout" does not start with $_keptPrefix: add '
      '@layout/$layout and @layout/${layout}_expanded to tools:keep in '
      '${keep.path}, or release builds remove them.',
    );
  }
  stdout.writeln(
    '\nDone. Edit the layouts in ${res.path}/layout and show them with\n'
    "AndroidLiveUpdateOptions(customLayout: AndroidCustomLayout('$layout', "
    "expanded: '${layout}_expanded')).",
  );
  return 0;
}

/// Prints what is wrong with the arguments of [createAndroid] and returns
/// the exit code for it, or `null` when they are fine. Reads only.
int? checkAndroidArguments({
  required String layout,
  required String androidDir,
}) {
  // Resource names: lowercase letters, digits and underscores; the expanded
  // layout adds "_expanded".
  if (!RegExp(r'^[a-z][a-z0-9_]{0,89}$').hasMatch(layout) ||
      _javaKeywords.contains(layout)) {
    stderr.writeln(
      '--layout must be a resource name (lowercase letters, digits and '
      'underscores, starting with a letter), got "$layout".',
    );
    return 64;
  }
  final res = Directory(_resDir(androidDir));
  if (!res.parent.existsSync()) {
    stderr.writeln('${res.parent.path} not found. Run from your app root.');
    return 66;
  }
  return null;
}

/// Every file and folder below `res/` and [androidDir] that [createAndroid]
/// writes with the same arguments. Files that are kept are not in it.
List<String> androidWritePaths({
  required String layout,
  required String androidDir,
  required bool force,
}) {
  final keep = File(_keepPath(androidDir));
  return [
    for (final path in _layoutPaths(androidDir, layout))
      if (force || !File(path).existsSync()) ...[
        File(path).parent.path,
        path,
        _backupDir(androidDir),
        '${_backupPath(androidDir, path)}.bak',
      ],
    if (!keep.existsSync()) ...[keep.parent.path, keep.path],
  ];
}

String _resDir(String androidDir) => '$androidDir/app/src/main/res';

/// The collapsed and the expanded layout.
List<String> _layoutPaths(String androidDir, String layout) => [
  '${_resDir(androidDir)}/layout/$layout.xml',
  '${_resDir(androidDir)}/layout/${layout}_expanded.xml',
];

String _keepPath(String androidDir) =>
    '${_resDir(androidDir)}/raw/live_updates_keep.xml';

/// Outside `res/`, where the build accepts only resource files.
String _backupDir(String androidDir) => '$androidDir/app/live_updates_backup';

/// Where copies of the layout [path] go, without `.bak`.
String _backupPath(String androidDir, String path) =>
    '${_backupDir(androidDir)}/${File(path).uri.pathSegments.last}';

/// Names that resource files cannot have (they become Java fields of R).
const _javaKeywords = {
  'abstract',
  'assert',
  'boolean',
  'break',
  'byte',
  'case',
  'catch',
  'char',
  'class',
  'const',
  'continue',
  'default',
  'do',
  'double',
  'else',
  'enum',
  'extends',
  'false',
  'final',
  'finally',
  'float',
  'for',
  'goto',
  'if',
  'implements',
  'import',
  'instanceof',
  'int',
  'interface',
  'long',
  'native',
  'new',
  'null',
  'package',
  'private',
  'protected',
  'public',
  'return',
  'short',
  'static',
  'strictfp',
  'super',
  'switch',
  'synchronized',
  'this',
  'throw',
  'throws',
  'transient',
  'true',
  'try',
  'void',
  'volatile',
  'while',
};

Future<Directory> _templatesDir() async {
  final uri = await Isolate.resolvePackageUri(
    Uri.parse('package:live_updates/src/cli/android_layout/'),
  );
  if (uri == null) throw StateError('Cannot locate package:live_updates.');
  return Directory.fromUri(uri);
}
