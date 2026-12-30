import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/live_updates_platform_interface.dart';
import 'package:live_updates/src/platform/android_platform.dart';
import 'package:live_updates/src/platform/ios_platform.dart';

class _Android extends AndroidLiveUpdatesPlatform {
  _Android(this.imageDirectory);

  @override
  final String? imageDirectory;
}

class _Ios extends IosLiveUpdatesPlatform {
  _Ios(this.imageDirectory);

  @override
  final String? imageDirectory;
}

/// A call that fails because its image cannot be read changes nothing: the
/// content does not reach the native code, so what was shown before stays, also
/// its buttons. The documentation tells so.
///
/// The native code cannot be loaded here, so a call that reaches it fails in
/// another way than for the image.
void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('live_updates_test'));
  tearDown(() => dir.deleteSync(recursive: true));

  LiveUpdateContent content(String file) => LiveUpdateContent(
    title: 'Gate',
    image: LiveUpdateImage.file(file),
    actions: const [
      LiveUpdateAction(id: 'open', title: 'Open', requiresUnlock: true),
    ],
  );

  Map<String, Future<Object?> Function(LiveUpdateContent)> calls(
    LiveUpdatesPlatform platform,
  ) => {
    'start': platform.start,
    'startOrUpdate': (c) => platform.startOrUpdate('gate', c),
    'update': (c) async => platform.update('gate', c),
  };

  Future<Object?> errorOf(Future<Object?> Function() call) async {
    try {
      await call();
      return null;
    } on Object catch (e) {
      return e;
    }
  }

  testWidgets('content whose image cannot be read does not reach the native '
      'code', (tester) async {
    await tester.runAsync(() async {
      for (final platform in <LiveUpdatesPlatform>[
        _Android(dir.path),
        _Ios(dir.path),
      ]) {
        for (final MapEntry(key: name, value: call) in calls(
          platform,
        ).entries) {
          final reason = '${platform.runtimeType}.$name';
          expect(
            await errorOf(() => call(content('example/assets/none.png'))),
            isA<LiveUpdateException>(),
            reason: reason,
          );
          final reached = await errorOf(
            () => call(content('example/assets/parcel.png')),
          );
          expect(reached, isNotNull, reason: reason);
          expect(reached, isNot(isA<LiveUpdateException>()), reason: reason);
        }
      }
    });
  });
}
