import 'dart:io' show Directory, File;

import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/src/log_id.dart';

void main() {
  test('logError gives only the type in release builds', () {
    // The text of an error can hold the app's data (a key, a route, a
    // server's answer): release logs can be read by other tools.
    final error = StateError('order-1234');
    expect(logError(error, withText: false), 'StateError');
    expect(logError(error, withText: true), contains('order-1234'));
    // Tests run with asserts, as debug builds do.
    expect(logError(error), contains('order-1234'));
  });

  test('library logs of caught errors go through logError', () {
    // A debugPrint outside an assert that interpolates a caught error
    // directly would print its text in release builds too.
    final offending = <String>[];
    final pattern = RegExp(r'debugPrint\([^;]*\$\{?(error|e)\b(?!\.)');
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final file in files) {
      final path = file.path;
      final source = file.readAsStringSync();
      for (final m in pattern.allMatches(source)) {
        offending.add('$path: ${m[0]}');
      }
    }
    expect(offending, isEmpty);
  });
}
