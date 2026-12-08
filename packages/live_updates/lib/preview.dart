/// Approximate, Flutter-drawn previews of live updates on the iOS Lock
/// Screen, in the Dynamic Island and as Android notifications, for debug
/// screens, golden tests and widget catalogs.
///
/// The device remains the reference: see [LiveUpdatePreview].
///
/// ```dart
/// import 'package:live_updates/preview.dart';
///
/// LiveUpdatePreviewGallery(content: content);
/// ```
library;

export 'src/preview/live_update_preview.dart'
    show LiveUpdatePreview, LiveUpdatePreviewGallery, LiveUpdatePreviewSurface;
