/// A fake backend for testing code that uses live_updates, without a device.
///
/// ```dart
/// import 'package:live_updates/live_updates.dart';
/// import 'package:live_updates/testing.dart';
///
/// test('starts a live update for the order', () async {
///   final fake = FakeLiveUpdates()..install();
///   addTearDown(fake.uninstall);
///
///   await trackOrder('order-1'); // your code, which calls LiveUpdates
///
///   final update = fake.byKey('order-1')!;
///   expect(update.content.title, 'Preparing');
///   fake.simulateTap(update.id);
///   expect((await LiveUpdates.onTap.first).key, 'order-1');
/// });
/// ```
library;

export 'src/testing/fake_live_updates.dart';
