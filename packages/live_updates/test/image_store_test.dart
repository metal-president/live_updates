import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/src/image_scaling.dart';
import 'package:live_updates/src/image_store.dart';
import 'package:live_updates/src/platform/content_encoder.dart';

import 'big_png.dart';

void main() {
  late Directory dir;
  late ImageStore store;
  final png = File('example/assets/parcel.png').readAsBytesSync();

  setUp(() {
    dir = Directory.systemTemp.createTempSync('lu_images');
    store = ImageStore(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<(int, int)> size(File f) async {
    final codec = await ui.instantiateImageCodec(f.readAsBytesSync());
    final image = (await codec.getNextFrame()).image;
    return (image.width, image.height);
  }

  testWidgets('rejects an image that declares too many pixels', (tester) async {
    await tester.runAsync(() async {
      final big = pngDeclaring(30000, 30000);
      expect(big.length, lessThan(200));
      final file = File('${dir.path}/big.png')..writeAsBytesSync(big);
      for (final (image, name) in [
        (LiveUpdateImage.memory(big), 'image bytes'),
        (LiveUpdateImage.file(file.path), 'file ${file.path}'),
      ]) {
        await expectLater(
          store.store(image),
          throwsA(
            isA<LiveUpdateException>().having(
              (e) => e.message,
              'message',
              'Image has too many pixels: $name (30000 x 30000)',
            ),
          ),
        );
      }
      expect(dir.listSync().map((f) => f.path), [file.path]);
    });
  });

  test('the pixel limit lets photos of 48 to 50 megapixels through', () {
    expect(tooManyPixels(8064, 6048), isFalse);
    expect(tooManyPixels(8160, 6144), isFalse);
    expect(tooManyPixels(52000000, 1), isFalse);
    expect(tooManyPixels(52000001, 1), isTrue);
    expect(tooManyPixels(12000, 9000), isTrue);
  });

  testWidgets('scales to maxDimension and dedupes', (tester) async {
    await tester.runAsync(() async {
      final name = await store.store(
        LiveUpdateImage.memory(png, maxDimension: 64),
      );
      expect(name, startsWith(ImageStore.prefix));
      expect(await size(File('${dir.path}/$name')), (64, 64));
      expect(
        await store.store(LiveUpdateImage.memory(png, maxDimension: 64)),
        name,
      );
      final bigger = await store.store(
        LiveUpdateImage.memory(png, maxDimension: 512),
      );
      expect(bigger, isNot(name));
      // Never upscales.
      expect(await size(File('${dir.path}/$bigger')), (256, 256));
    });
  });

  testWidgets('an image keeps its file name', (tester) async {
    await tester.runAsync(() async {
      // The name is a hash of the size and the bytes: it must not change
      // between versions, so stored and scheduled content still finds it.
      expect(
        await store.store(LiveUpdateImage.memory(png, maxDimension: 64)),
        'lu_c61b08d70148478c1d4e269cbf983859.png',
      );
    });
  });

  testWidgets('keeps at most maxFiles images, and every scheduled or recent '
      'one', (tester) async {
    await tester.runAsync(() async {
      final now = DateTime.now();
      final old = [
        for (var i = 0; i < ImageStore.maxFiles + 5; i++)
          File('${dir.path}/lu_old$i.png')
            ..writeAsBytesSync([i])
            ..setLastModifiedSync(
              now.subtract(Duration(minutes: 900 - i ~/ 10)),
            ),
      ];
      // Used within 12 hours, such as by a live update shown now or by the
      // same call.
      final recent = [
        for (var i = 0; i < 3; i++)
          File('${dir.path}/lu_recent$i.png')
            ..writeAsBytesSync([i])
            ..setLastModifiedSync(now.subtract(const Duration(hours: 11))),
      ];
      final scheduled = [
        for (var i = 0; i < 3; i++)
          File('${dir.path}/lu_later$i.png')
            ..writeAsBytesSync([i])
            ..setLastModifiedSync(now.add(const Duration(days: 2))),
      ];
      final name = await store.store(
        LiveUpdateImage.memory(png, maxDimension: 64),
      );
      final left = dir
          .listSync()
          .whereType<File>()
          .map((f) => f.uri.pathSegments.last)
          .where((n) => n.startsWith(ImageStore.prefix))
          .toSet();
      expect(left, contains(name));
      // Images of scheduled content and recent ones stay, also beyond the
      // limit.
      for (final f in [...scheduled, ...recent]) {
        expect(left, contains(f.uri.pathSegments.last));
      }
      expect(left.length, ImageStore.maxFiles);
      // The oldest go first.
      expect(left, isNot(contains('lu_old0.png')));
      expect(left, contains('lu_old${old.length - 1}.png'));
    });
  });

  testWidgets('keeps images of scheduled content until it is shown', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final later = DateTime.now().add(const Duration(days: 3));
      final name = await store.store(
        LiveUpdateImage.file('example/assets/parcel.png'),
        keepUntil: later,
      );
      final file = File('${dir.path}/$name');
      expect(file.lastModifiedSync().difference(later).inSeconds.abs(), 0);
      // Storing it again for content shown now does not shorten that.
      await store.store(LiveUpdateImage.file('example/assets/parcel.png'));
      expect(file.lastModifiedSync().difference(later).inSeconds.abs(), 0);
      // Another write cleans up, but not this file.
      await store.store(LiveUpdateImage.memory(png, maxDimension: 32));
      expect(file.existsSync(), isTrue);
    });
  });

  testWidgets('the ended image is stored and kept until endAt', (tester) async {
    await tester.runAsync(() async {
      final endAt = DateTime.now().add(const Duration(days: 2));
      final json = jsonDecode(
        await _Encoder(dir).encodeContent(
          LiveUpdateContent(
            title: 'Order',
            endAt: endAt,
            endedContent: const LiveUpdateEndedContent(
              title: 'Done',
              image: LiveUpdateImage.file('example/assets/parcel.png'),
            ),
          ),
        ),
      ) as Map<String, Object?>;
      final name = (json['endedContent']! as Map)['image'] as String;
      expect(name, startsWith(ImageStore.prefix));
      expect(json.containsKey('image'), isFalse);
      final file = File('${dir.path}/$name');
      expect(file.lastModifiedSync().difference(endAt).inSeconds.abs(), 0);
    });
  });

  testWidgets('extra images are stored on both platforms', (tester) async {
    await tester.runAsync(() async {
      const content = LiveUpdateContent(
        title: 'Order',
        extra: {'map': 'text'},
        // Android stores pictures only for a custom layout.
        android: AndroidLiveUpdateOptions(
          customLayout: AndroidCustomLayout('live_update_custom'),
        ),
        extraImages: {
          'map': LiveUpdateImage.file('example/assets/parcel.png'),
          'courier': LiveUpdateImage.file(
            'example/assets/parcel.png',
            maxDimension: 64,
          ),
          // Cannot be stored: left out, not the whole content.
          'missing': LiveUpdateImage.file('example/assets/none.png'),
          'missingAsset': LiveUpdateImage.asset('assets/none.png'),
        },
      );
      for (final ios in [true, false]) {
        final json = jsonDecode(
          await _Encoder(dir, ios: ios).encodeContent(content),
        ) as Map<String, Object?>;
        final images = json['extraImages']! as Map;
        expect(images.keys, unorderedEquals(['map', 'courier']));
        for (final name in images.values) {
          expect(name, startsWith(ImageStore.prefix));
          expect(File('${dir.path}/$name').existsSync(), isTrue);
        }
        // Its own key: extra keeps its text values.
        expect(json['extra'], {'map': 'text'});
      }
      // Without an image directory the pictures are left out, not the
      // content.
      final noGroup = jsonDecode(
        await _Encoder(null, ios: true).encodeContent(content),
      ) as Map<String, Object?>;
      expect(noGroup.containsKey('extraImages'), isFalse);
      expect(noGroup['extra'], {'map': 'text'});
    });
  });

  testWidgets('Android stores extra pictures only for a custom layout', (
    tester,
  ) async {
    await tester.runAsync(() async {
      const content = LiveUpdateContent(
        title: 'Order',
        extra: {'a': 'shared'},
        extraImages: {'map': LiveUpdateImage.file('example/assets/parcel.png')},
      );
      final android = jsonDecode(
        await _Encoder(dir).encodeContent(content),
      ) as Map<String, Object?>;
      expect(android['extra'], {'a': 'shared'});
      expect(android.containsKey('extraImages'), isFalse);
      final withLayout = jsonDecode(
        await _Encoder(dir).encodeContent(
          content.copyWith(
            android: const AndroidLiveUpdateOptions(
              customLayout: AndroidCustomLayout('live_update_custom'),
            ),
          ),
        ),
      ) as Map<String, Object?>;
      expect((withLayout['extraImages']! as Map).keys, ['map']);
      final ios = jsonDecode(
        await _Encoder(dir, ios: true).encodeContent(content),
      ) as Map<String, Object?>;
      expect(ios['extra'], {'a': 'shared'});
      expect((ios['extraImages']! as Map).keys, ['map']);
    });
  });

  testWidgets('removes stale files', (tester) async {
    await tester.runAsync(() async {
      final stale = File('${dir.path}/${ImageStore.prefix}old.png')
        ..writeAsBytesSync([0])
        ..setLastModifiedSync(DateTime.now().subtract(const Duration(days: 2)));
      final other = File('${dir.path}/keep.txt')..writeAsStringSync('x');
      await store.store(LiveUpdateImage.file('example/assets/parcel.png'));
      expect(stale.existsSync(), isFalse);
      expect(other.existsSync(), isTrue);
    });
  });

  testWidgets('an image that cannot be read is a LiveUpdateException', (
    tester,
  ) async {
    await tester.runAsync(() async {
      final failures = {
        'missing file': LiveUpdateImage.file('example/assets/none.png'),
        'missing asset': const LiveUpdateImage.asset('assets/none.png'),
        'not an image': LiveUpdateImage.memory(Uint8List.fromList([1, 2, 3])),
        'not an image file': const LiveUpdateImage.file('pubspec.yaml'),
      };
      for (final MapEntry(key: what, value: image) in failures.entries) {
        Object? error;
        try {
          await store.store(image);
        } on Object catch (e) {
          error = e;
        }
        expect(error, isA<LiveUpdateException>(), reason: what);
        // Names the image and the type of the error, not its message.
        final message = (error! as LiveUpdateException).message;
        expect(message, isNot(contains('OS Error')), reason: what);
        expect(message, isNot(contains('Unable to load asset')), reason: what);
        expect(message, isNot(contains('Invalid image data')), reason: what);
      }
      expect(dir.listSync().where((f) => !f.path.endsWith('.tmp')), isEmpty);
    });
  });

  testWidgets('a resizing that runs out of time names the image', (
    tester,
  ) async {
    await tester.runAsync(() async {
      Object? error;
      try {
        await store.store(
          LiveUpdateImage.file('example/assets/parcel.png'),
          deadline: ImageDeadline(Duration.zero),
        );
      } on Object catch (e) {
        error = e;
      }
      expect(error, isA<LiveUpdateException>());
      expect(
        (error! as LiveUpdateException).message,
        allOf(contains('timed out'), contains('example/assets/parcel.png')),
      );
      expect(dir.listSync(), isEmpty);
    });
  });

  testWidgets('a failed main image fails the call', (tester) async {
    await tester.runAsync(() async {
      Object? error;
      try {
        await _Encoder(dir).encodeContent(
          const LiveUpdateContent(
            title: 'Order',
            image: LiveUpdateImage.file('example/assets/none.png'),
          ),
        );
      } on Object catch (e) {
        error = e;
      }
      expect(error, isA<LiveUpdateException>());
    });
  });

  testWidgets('final content without its failed images still ends the '
      'update', (tester) async {
    await tester.runAsync(() async {
      final printed = <String?>[];
      final saved = debugPrint;
      debugPrint = (message, {wrapWidth}) => printed.add(message);
      addTearDown(() => debugPrint = saved);
      const content = LiveUpdateContent(
        title: 'Delivered',
        image: LiveUpdateImage.file('example/assets/none.png'),
        endedContent: LiveUpdateEndedContent(
          title: 'Done',
          image: LiveUpdateImage.asset('assets/none.png'),
        ),
      );
      for (final encoder in [_Encoder(dir), _Encoder(null, ios: true)]) {
        printed.clear();
        final json = jsonDecode(
          await encoder.encodeFinalContent(content),
        ) as Map<String, Object?>;
        expect(json['title'], 'Delivered');
        expect(json.containsKey('image'), isFalse);
        expect(
          (json['endedContent']! as Map<String, Object?>).containsKey('image'),
          isFalse,
        );
        expect(printed, [
          contains('image of the final content left out'),
          contains('ended image of the final content left out'),
        ]);
      }
    });
  });

  test('rejects non-https network images', () async {
    await expectLater(
      store.store(
        LiveUpdateImage.network(Uri.parse('http://example.com/a.png')),
      ),
      throwsA(isA<LiveUpdateException>()),
    );
  });

  test('rejects network images it cannot reach', () async {
    for (final url in ['https:///a.png', 'https://cdn.test:70000/a.png']) {
      await expectLater(
        store.store(LiveUpdateImage.network(Uri.parse(url))),
        throwsA(
          isA<LiveUpdateException>().having(
            (e) => e.message,
            'message',
            contains('not valid'),
          ),
        ),
        reason: url,
      );
    }
  });
}

class _Encoder with ContentEncoder {
  _Encoder(this.dir, {this.ios = false});

  final Directory? dir;
  final bool ios;

  @override
  bool get storesIconAssets => ios;

  @override
  String? get imageDirectory => dir?.path;

  @override
  String get missingImageDirectoryHint => '';
}
