# live_updates example

Starts, updates and ends a live update, shows push tokens and tap routes,
and shows samples on the device and as approximate previews.

```bash
fvm flutter run
```

- iOS: the `LiveUpdatesWidget` extension was generated with
  `dart run live_updates:create ios`. Select a signing team for both
  targets to run on a device. Enable the Push Notifications capability before
  turning on "Request push token".
- "Samples" lists named samples (each built-in layout, a caption, a
  secondary row, a picture in a circle, the custom layout, hidden and ended
  content) to show on the device, with the `check()` result of each and the
  `diagnose()` report. Tapping a sample opens its approximate preview
  (`package:live_updates/preview.dart`). Edit `lib/samples_page.dart` and
  hot reload, then tap Show again; an open preview follows the edit (a new
  sample, or a new name or description, needs a hot restart).
- "Custom layout" shows the order with layouts of the app: on Android
  `android/app/src/main/res/layout/live_update_delivery*.xml` (made from the
  layouts `dart run live_updates:create android` writes, like
  `live_update_custom*.xml`), on iOS the `delivery` case in
  `ios/LiveUpdatesWidget/LiveUpdatesWidgetLiveActivity.swift`. Both read
  the same `extra` and `extraImages`.
- Android: run the integration test with `tool/integration_test_android.sh`,
  which grants the notification permission automatically. The plugin's JVM
  unit tests (Robolectric, Java 21) run with
  `./gradlew :live_updates:testDebugUnitTest` from `android/`.

See `docs/testing-remote.md` in the repository for push testing.
