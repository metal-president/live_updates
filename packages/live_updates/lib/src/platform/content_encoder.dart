import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show AssetManifest, rootBundle;

import '../icon_checks.dart';
import '../icon_store.dart';
import '../image_store.dart';
import '../log_id.dart';
import '../models.dart';
import '../serialization.dart';

export '../icon_checks.dart' show titleWarning;

/// Encodes content for the native bridges, storing its image (and on iOS its
/// asset icons) first.
mixin ContentEncoder {
  /// Where images go, or `null` when images are not available.
  String? get imageDirectory;

  /// Explains a missing [imageDirectory].
  String get missingImageDirectoryHint;

  /// Whether [LiveUpdateIcon.asset] icons are copied into [imageDirectory]
  /// (iOS, where the widget extension cannot read the app's assets). Android
  /// reads them from the app package itself.
  bool get storesIconAssets => false;

  ImageStore? _store;
  IconStore? _iconStore;

  /// Time allowed for preparing the images of one content (see
  /// [ImageStore.prepareTimeout]). Overridden in tests.
  Duration get imagePrepareTimeout => ImageStore.prepareTimeout;

  Directory get _directory => switch (imageDirectory) {
    final dir? => Directory(dir),
    null => throw LiveUpdateException(missingImageDirectoryHint),
  };

  /// JSON for [content], with `image` set to the stored file name.
  /// [showAt] is when content scheduled for later is shown: its image is
  /// kept until then. Preparing its images (downloads and resizing) takes
  /// at most [imagePrepareTimeout], from this call on: called as the native
  /// call runs, so time waiting for earlier calls does not count.
  Future<String> encodeContent(
    LiveUpdateContent content, [
    Map<String, Object?> extra = const {},
    DateTime? showAt,
  ]) => _encode(content, extra, showAt, isFinal: false);

  /// JSON for the final content of `end`, as [encodeContent] makes it,
  /// except that a picture that cannot be stored is left out (with a
  /// warning): ending the update matters more than its picture, and a
  /// failed end would leave it running.
  Future<String> encodeFinalContent(LiveUpdateContent content) =>
      _encode(content, const {}, null, isFinal: true);

  Future<String> _encode(
    LiveUpdateContent content,
    Map<String, Object?> extra,
    DateTime? showAt, {
    required bool isFinal,
  }) async {
    final deadline = ImageDeadline(imagePrepareTimeout);
    final json = {...content.toJson(), ...extra};
    assert(() {
      for (final w in iconWarnings(content, android: !storesIconAssets)) {
        debugPrint('live_updates: $w');
      }
      if (!storesIconAssets) {
        for (final w in customLayoutWarnings(content)) {
          debugPrint('live_updates: $w');
        }
      }
      return true;
    }());
    if (content.image case final image?) {
      if (await _storeImage(
            image,
            keepUntil: showAt,
            deadline: deadline,
            leftOutAs: isFinal ? 'image of the final content' : null,
          )
          case final name?) {
        json['image'] = name;
      }
    }
    if (content.endedContent?.image case final image?) {
      // Shown from endAt on: kept until then. Before the extra images, which
      // are left out when they fail: a slow one must not use up the time.
      final until = switch ((content.endAt, showAt)) {
        (final a?, final b?) => a.isAfter(b) ? a : b,
        (final a, final b) => a ?? b,
      };
      if (await _storeImage(
            image,
            keepUntil: until,
            deadline: deadline,
            leftOutAs: isFinal ? 'ended image of the final content' : null,
          )
          case final name?) {
        (json['endedContent']! as Map<String, Object?>)['image'] = name;
      }
    }
    // Custom layouts: more pictures, by name (the iOS widget reads them from
    // the same directory; Android from the image directory).
    // A picture that cannot be stored is left out (with a warning), not the
    // whole content.
    // Android stores pictures only for a custom layout, the only one that
    // shows them.
    final images = storesIconAssets
        ? content.extraImages
        : content.android?.customLayout == null
        ? const <String, LiveUpdateImage>{}
        : content.extraImages;
    if (images.isNotEmpty) {
      // A wrong size is a mistake in the code, as for the main image.
      for (final MapEntry(:key, :value) in images.entries) {
        if (value.maxDimension <= 0) {
          throw LiveUpdateException(
            'extraImages["$key"]: maxDimension must be positive, got '
            '${value.maxDimension}',
          );
        }
      }
      if (imageDirectory == null) {
        debugPrint(
          'live_updates: extra images '
          '${images.keys.map(logName).join(', ')} left out: '
          '$missingImageDirectoryHint',
        );
      } else {
        final store = _store ??= ImageStore(_directory);
        final names = <String, String>{};
        for (final MapEntry(:key, :value) in images.entries) {
          try {
            names[key] = await store.store(
              value,
              keepUntil: showAt,
              deadline: deadline,
            );
          } on LiveUpdateException catch (e) {
            // Such as a missing file or asset or a failed download; other
            // errors are mistakes in the code. Why only in debug builds: the
            // message names the image, whose path can hold an id.
            var why = '';
            assert(() {
              why = ': ${e.message}';
              return true;
            }());
            debugPrint(
              'live_updates: extra image ${logName(key)} left out$why',
            );
          }
        }
        if (names.isNotEmpty) json['extraImages'] = names;
      }
    }
    if (storesIconAssets) {
      // Only the icons the widget shows: the iOS option wins over the shared
      // one.
      await storeIconAssets([
        ?(content.ios?.icon ?? content.icon)?.assetName,
        ?content.endedContent?.icon?.assetName,
        ?content.ios?.islandIcon?.assetName,
        for (final a in content.actions) ?(a.iosIcon ?? a.icon)?.assetName,
      ]);
    }
    return jsonEncode(json);
  }

  /// The stored name of [image]. When [leftOutAs] is given, a picture that
  /// cannot be stored is left out (`null`) with a warning that names it so;
  /// a wrong size, a mistake in the code, still fails the call.
  Future<String?> _storeImage(
    LiveUpdateImage image, {
    required DateTime? keepUntil,
    required ImageDeadline deadline,
    required String? leftOutAs,
  }) async {
    if (leftOutAs == null) {
      return (_store ??= ImageStore(
        _directory,
      )).store(image, keepUntil: keepUntil, deadline: deadline);
    }
    if (image.maxDimension <= 0) {
      throw LiveUpdateException(
        '$leftOutAs: maxDimension must be positive, got ${image.maxDimension}',
      );
    }
    try {
      return await (_store ??= ImageStore(
        _directory,
      )).store(image, keepUntil: keepUntil, deadline: deadline);
    } on LiveUpdateException catch (e) {
      // Such as a missing file or asset, a failed download or no image
      // directory. Why only in debug builds: the message names the image,
      // whose path can hold an id.
      var why = '';
      assert(() {
        why = ': ${e.message}';
        return true;
      }());
      debugPrint('live_updates: $leftOutAs left out$why');
      return null;
    }
  }

  /// Warns in debug builds when [content] asks Android for promotion
  /// ([AndroidLiveUpdateMode.liveUpdate]) without a title, which Android
  /// requires to promote a notification. The notification is still posted.
  /// Called for content that is shown as a live update (start and update),
  /// not for final content, which is never promoted.
  void warnIfUntitled(LiveUpdateContent content) {
    assert(() {
      if (titleWarning(content) case final w?) debugPrint('live_updates: $w');
      return true;
    }());
  }

  /// Copies [assets] for the widget extension (see [storesIconAssets]). A
  /// name ending in `/` stands for every image asset under that folder.
  /// Assets that cannot be loaded are reported with a warning; the widget
  /// shows its default icon for them.
  Future<void> storeIconAssets(Iterable<String> assets) async {
    if (!storesIconAssets) return;
    final expanded = await expandIconAssets(assets);
    // Content without asset icons works without an App Group.
    if (expanded.isEmpty) return;
    final store = _iconStore ??= IconStore(_directory);
    for (final asset in expanded) {
      switch (await store.store(asset)) {
        case IconStoreResult.stored:
          break;
        case IconStoreResult.notLoaded:
          debugPrint(
            'live_updates: icon asset ${logName(asset)} could not be '
            'loaded; the default icon is shown instead. Check the name and '
            'the assets list in pubspec.yaml.',
          );
        case IconStoreResult.tooManyPixels:
          debugPrint(
            'live_updates: icon asset ${logName(asset)} has too many pixels to '
            'decode; the default icon is shown instead. Use a smaller image '
            '(icons are shown at most ${LiveUpdateIcon.maxDimension} pixels '
            'wide and high).',
          );
      }
    }
  }

  /// [assets] with each folder (a name ending in `/`) replaced by the image
  /// assets under it, from the app's asset manifest.
  Future<List<String>> expandIconAssets(Iterable<String> assets) async {
    final folders = [
      for (final a in assets)
        if (a.endsWith('/')) a,
    ];
    final result = [
      for (final a in assets)
        if (!a.endsWith('/')) a,
    ];
    if (folders.isEmpty) return result;
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    for (final folder in folders) {
      final found = [
        for (final a in manifest.listAssets())
          if (a.startsWith(folder) && _imageExtension.hasMatch(a)) a,
      ];
      if (found.isEmpty) {
        debugPrint('live_updates: no image assets under ${logName(folder)}.');
      }
      result.addAll(found);
    }
    return result;
  }
}

final _imageExtension = RegExp(
  r'\.(png|jpe?g|webp|gif|bmp)$',
  caseSensitive: false,
);
