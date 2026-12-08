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
///   expect(fake.byKey('order-1')?.content.title, 'Preparing');
///   fake.simulateTap('/orders/1');
///   expect(await LiveUpdates.onTap.first, '/orders/1');
/// });
/// ```
library;

export 'src/testing/fake_live_updates.dart';
