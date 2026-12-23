import 'dart:io';

/// Exit code of a command that does not write through a symbolic link
/// (`EX_CANTCREAT`).
const linkExitCode = 73;

/// Whether any of [paths] is a symbolic link (or a junction on Windows),
/// also one whose target does not exist; prints the first one. Writing
/// through it would change a file elsewhere, such as outside the app.
///
/// Called with every file and folder a command is about to write, before it
/// writes the first one, so that it changes nothing when it stops.
bool hasLink(Iterable<String> paths) {
  for (final path in paths) {
    if (FileSystemEntity.typeSync(path, followLinks: false) !=
        FileSystemEntityType.link) {
      continue;
    }
    stderr.writeln(
      '$path is a symbolic link, so nothing was written: this command would '
      'change what it points to. Replace the link with a regular file or '
      'folder (or remove it), then run the command again.',
    );
    return true;
  }
  return false;
}

/// Writes [content] to `<path>.bak`, or to `<path>.bak.1`, `<path>.bak.2`
/// and so on when it exists, so that no earlier backup is lost. Returns the
/// file.
File writeBackup(String path, String content) {
  for (var i = 0; ; i++) {
    final file = File(i == 0 ? '$path.bak' : '$path.bak.$i');
    if (FileSystemEntity.typeSync(file.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      continue;
    }
    // Exclusive: fails for a file or link made in between.
    file.createSync(recursive: true, exclusive: true);
    return file..writeAsStringSync(content);
  }
}
