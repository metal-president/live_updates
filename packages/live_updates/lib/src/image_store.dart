import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart' show sha256;
import 'package:flutter/services.dart' show rootBundle;

import 'models.dart';

/// A time limit for preparing the images of one call (all downloads and
/// resizing), counted from when it is created.
class ImageDeadline {
  /// A limit of [limit] from now.
  ImageDeadline([this.limit = ImageStore.prepareTimeout])
    : _watch = Stopwatch()..start();

  /// The whole time allowed.
  final Duration limit;
  final Stopwatch _watch;

  /// The downloads of this call by URL, so an image used twice in one call
  /// (such as the same logo as the image and the ended image) is
  /// downloaded once.
  final _downloads = <Uri, Future<Uint8List>>{};

  /// The time left (zero once it passed).
  Duration get left {
    final left = limit - _watch.elapsed;
    return left.isNegative ? Duration.zero : left;
  }
}

/// Writes [LiveUpdateImage]s as small PNG files into a directory the native
/// side can read, and returns their file names.
class ImageStore {
  /// Creates a store writing into [directory].
  ImageStore(this.directory);

  /// Target directory (App Group container on iOS, cache dir on Android).
  final Directory directory;

  /// Files not used for this long are deleted on the next write.
  static const maxAge = Duration(days: 1);

  /// Prefix of every file written by the store.
  static const prefix = 'lu_';

  /// Largest image download accepted by [LiveUpdateImage.network].
  static const maxDownloadBytes = 10 * 1024 * 1024;

  /// Time allowed for connecting and for each read of a download.
  static const downloadTimeout = Duration(seconds: 15);

  /// Time allowed for preparing the images of one call: all downloads and
  /// resizing. Shorter than the time a call holds the calls after it (10
  /// s), so that a slow download fails rather than lets a later call run
  /// first.
  static const prepareTimeout = Duration(seconds: 8);

  /// Stores [image] and returns the file name relative to [directory].
  ///
  /// [keepUntil] protects the file from clean-up until [maxAge] after that
  /// time, for content that is shown later (a scheduled live update).
  /// Throws a [LiveUpdateException] when downloading or resizing the image
  /// does not finish before [deadline].
  Future<String> store(
    LiveUpdateImage image, {
    DateTime? keepUntil,
    ImageDeadline? deadline,
  }) async {
    if (image.maxDimension <= 0) {
      throw LiveUpdateException(
        'maxDimension must be positive, got ${image.maxDimension}',
      );
    }
    final source = await _load(image, deadline);
    final name = '$prefix${_hash(source, image.maxDimension)}.png';
    final file = File('${directory.path}/$name');
    // The modification time is when the file may be cleaned up (plus
    // maxAge); never moved earlier, as a schedule may still need the file.
    final now = DateTime.now();
    final until = keepUntil != null && keepUntil.isAfter(now) ? keepUntil : now;
    if (file.existsSync()) {
      if (file.lastModifiedSync().isBefore(until)) {
        file.setLastModifiedSync(until);
      }
    } else {
      directory.createSync(recursive: true);
      final scaling = _scaleToPng(source, image.maxDimension);
      final Uint8List png;
      try {
        png = deadline == null
            ? await scaling
            : await scaling.timeout(deadline.left);
      } on TimeoutException {
        scaling.ignore();
        throw const LiveUpdateException('Image resizing timed out');
      }
      // Written under a temporary name and renamed, so native code never
      // reads a partly written file (two stores of one image may overlap).
      final temp = File(
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      await temp.writeAsBytes(png, flush: true);
      if (until != now) temp.setLastModifiedSync(until);
      await temp.rename(file.path);
    }
    _cleanUp(keep: name);
    return name;
  }

  static Future<Uint8List> _load(
    LiveUpdateImage image,
    ImageDeadline? deadline,
  ) async {
    if (image.bytes case final bytes?) return bytes;
    if (image.filePath case final path?) return File(path).readAsBytes();
    if (image.assetName case final name?) {
      final data = await rootBundle.load(name);
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    }
    final url = image.url!;
    if (deadline == null) return _get(url, null);
    return deadline._downloads[url] ??= _get(url, deadline);
  }

  /// Downloads [url] before [deadline].
  static Future<Uint8List> _get(Uri url, ImageDeadline? deadline) async {
    if (url.scheme != 'https') {
      throw LiveUpdateException(
        'Only https image URLs are allowed: ${_shown(url)}',
      );
    }
    final client = HttpClient()..connectionTimeout = downloadTimeout;
    final download = _download(client, url);
    try {
      return deadline == null
          ? await download
          : await download.timeout(deadline.left);
    } on TimeoutException {
      download.ignore();
      throw LiveUpdateException('Image download timed out: ${_shown(url)}');
    } finally {
      // Also stops a download cut off by the deadline.
      client.close(force: true);
    }
  }

  /// Downloads [url] with [client], following https redirects.
  static Future<Uint8List> _download(HttpClient client, Uri url) async {
    try {
      var target = url;
      HttpClientResponse response;
      // Redirects are followed here, so every hop must be https as well.
      for (var redirects = 0; ; redirects++) {
        final request = await client.getUrl(target).timeout(downloadTimeout);
        request.followRedirects = false;
        response = await request.close().timeout(downloadTimeout);
        final location = response.headers.value(HttpHeaders.locationHeader);
        if (!response.isRedirect || location == null) break;
        await response.drain<void>();
        target = target.resolve(location);
        if (redirects >= 3 || target.scheme != 'https') {
          throw LiveUpdateException(
            'Image redirect not allowed: ${_shown(target)}',
          );
        }
      }
      if (response.statusCode != HttpStatus.ok) {
        throw LiveUpdateException(
          'Image download failed (${response.statusCode}): ${_shown(url)}',
        );
      }
      if (response.contentLength > maxDownloadBytes) {
        throw LiveUpdateException('Image is too large: ${_shown(url)}');
      }
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(downloadTimeout)) {
        builder.add(chunk);
        if (builder.length > maxDownloadBytes) {
          throw LiveUpdateException('Image is too large: ${_shown(url)}');
        }
      }
      return builder.takeBytes();
    } on TimeoutException {
      throw LiveUpdateException('Image download timed out: ${_shown(url)}');
    }
  }

  /// [url] for an error message: without its query, fragment and user
  /// info, which can hold a signature or a password that apps must not
  /// log.
  static String _shown(Uri url) => Uri(
    scheme: url.scheme,
    host: url.host,
    port: url.hasPort ? url.port : null,
    path: url.path,
  ).toString();

  static Future<Uint8List> _scaleToPng(Uint8List source, int max) async {
    final buffer = await ui.ImmutableBuffer.fromUint8List(source);
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    final scale = [
      1.0,
      max / descriptor.width,
      max / descriptor.height,
    ].reduce((a, b) => a < b ? a : b);
    final codec = await descriptor.instantiateCodec(
      targetWidth: (descriptor.width * scale).round().clamp(1, max),
      targetHeight: (descriptor.height * scale).round().clamp(1, max),
    );
    final frame = await codec.getNextFrame();
    final png = await frame.image.toByteData(format: ui.ImageByteFormat.png);
    frame.image.dispose();
    codec.dispose();
    descriptor.dispose();
    buffer.dispose();
    if (png == null) throw const LiveUpdateException('Image encoding failed');
    return png.buffer.asUint8List();
  }

  /// SHA-256 over the target size and the bytes (first 128 bits, hex).
  static String _hash(Uint8List bytes, int max) {
    final digest = sha256.convert([...'$max:'.codeUnits, ...bytes]);
    return digest.toString().substring(0, 32);
  }

  void _cleanUp({required String keep}) {
    final cutoff = DateTime.now().subtract(maxAge);
    for (final entity in directory.listSync()) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (!name.startsWith(prefix) || name == keep) continue;
      try {
        if (entity.lastModifiedSync().isBefore(cutoff)) entity.deleteSync();
      } on FileSystemException {
        // Another process may have removed it; ignore.
      }
    }
  }
}
