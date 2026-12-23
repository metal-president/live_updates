import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/src/icon_store.dart';
import 'package:live_updates/src/platform/content_encoder.dart';

import 'big_png.dart';

class _Encoder with ContentEncoder {
  _Encoder(this.imageDirectory);

  @override
  final String imageDirectory;

  @override
  String get missingImageDirectoryHint => '';

  @override
  bool get storesIconAssets => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory dir;
  late IconStore store;
  final png = File('example/assets/parcel.png').readAsBytesSync();

  setUp(() {
    dir = Directory.systemTemp.createTempSync('lu_icons');
    store = IconStore(dir);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', (message) async {
          final key = const Utf8Codec().decode(message!.buffer.asUint8List());
          return switch (key) {
            'assets/parcel.png' => ByteData.sublistView(png),
            'assets/big.png' => ByteData.sublistView(pngDeclaring(9000, 9000)),
            _ => null,
          };
        });
  });
  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMessageHandler('flutter/assets', null);
    dir.deleteSync(recursive: true);
  });

  test('file name depends only on the asset name', () {
    // Must match LiveUpdatesImages.iconURL(asset:) in Swift.
    expect(
      IconStore.fileName('assets/parcel.png'),
      matches(RegExp(r'^[0-9a-f]{32}\.png$')),
    );
    expect(
      IconStore.fileName('assets/parcel.png'),
      'e036be2e00f1bd26358db437e998432d.png',
    );
    expect(
      IconStore.fileName('assets/a.png'),
      isNot(IconStore.fileName('assets/b.png')),
    );
  });

  testWidgets('stores a scaled PNG under icons/', (tester) async {
    await tester.runAsync(() async {
      expect(await store.store('assets/parcel.png'), IconStoreResult.stored);
      final file = File(
        '${dir.path}/icons/${IconStore.fileName('assets/parcel.png')}',
      );
      final codec = await ui.instantiateImageCodec(file.readAsBytesSync());
      final image = (await codec.getNextFrame()).image;
      expect(image.width, LiveUpdateIcon.maxDimension);
      expect(image.height, LiveUpdateIcon.maxDimension);
    });
  });

  testWidgets('reports a missing asset', (tester) async {
    await tester.runAsync(() async {
      expect(
        await store.store('assets/missing.png'),
        IconStoreResult.notLoaded,
      );
      expect(Directory('${dir.path}/icons').existsSync(), isFalse);
    });
  });

  testWidgets('reports an asset that declares too many pixels', (tester) async {
    await tester.runAsync(() async {
      expect(
        await store.store('assets/big.png'),
        IconStoreResult.tooManyPixels,
      );
      expect(Directory('${dir.path}/icons').existsSync(), isFalse);
    });
  });

  testWidgets('warns with the reason an icon is not shown', (tester) async {
    final log = <String>[];
    final original = debugPrint;
    debugPrint = (message, {wrapWidth}) => log.add(message!);
    try {
      await tester.runAsync(
        () => _Encoder(dir.path).storeIconAssets([
          'assets/parcel.png',
          'assets/missing.png',
          'assets/big.png',
        ]),
      );
    } finally {
      debugPrint = original;
    }
    expect(log, hasLength(2));
    expect(log.first, contains('"assets/missing.png" could not be loaded'));
    expect(log.first, contains('pubspec.yaml'));
    expect(log.last, contains('"assets/big.png" has too many pixels'));
    expect(log.last, isNot(contains('pubspec.yaml')));
  });
}
