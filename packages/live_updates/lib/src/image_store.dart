import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart' show Digest, sha256;
import 'package:flutter/foundation.dart' show FlutterError;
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

  /// Target directory (App Group container on iOS, no-backup files
  /// directory on Android).
  final Directory directory;

  /// Files not used for this long are deleted on the next write.
  static const maxAge = Duration(days: 1);

  /// The most files kept: beyond it, the least recently used are deleted
  /// on the next write, except the ones used within [minAgeOverLimit]
  /// (such as by the same call or a live update shown now) and the files of
  /// content shown later (their modification time is in the future).
  static const maxFiles = 200;

  /// See [maxFiles]: the longest a live update shows by default on both
  /// platforms (8 hours, then up to 4 hours after it ended), as it does not
  /// use its files again unless the app passes them again.
  static const minAgeOverLimit = Duration(hours: 12);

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
  /// Throws a [LiveUpdateException] when the image cannot be read,
  /// downloaded, decoded or written, or when downloading or resizing it
  /// does not finish before [deadline]. Its message names the image (a URL
  /// without its query) and the type of the error, not the error's own
  /// message, which can hold the whole URL.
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
    final bool exists;
    try {
      exists = file.existsSync();
      if (exists && file.lastModifiedSync().isBefore(until)) {
        file.setLastModifiedSync(until);
      }
    } on FileSystemException catch (e) {
      throw LiveUpdateException(
        'Image could not be stored: ${_source(image)} (${_type(e)})',
      );
    }
    if (!exists) {
      final scaling = _scaleToPng(source, image.maxDimension);
      final Uint8List? png;
      try {
        png = deadline == null
            ? await scaling
            : await scaling.timeout(deadline.left);
      } on TimeoutException {
        scaling.ignore();
        throw LiveUpdateException(
          'Image resizing timed out: ${_source(image)}',
        );
      } on Exception catch (e) {
        throw LiveUpdateException(
          'Image could not be decoded: ${_source(image)} (${_type(e)})',
        );
      }
      if (png == null) {
        throw LiveUpdateException('Image encoding failed: ${_source(image)}');
      }
      // Written under a temporary name and renamed, so native code never
      // reads a partly written file (two stores of one image may overlap).
      final temp = File(
        '${file.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
      );
      try {
        directory.createSync(recursive: true);
        await temp.writeAsBytes(png, flush: true);
        if (until != now) temp.setLastModifiedSync(until);
        await temp.rename(file.path);
      } on FileSystemException catch (e) {
        throw LiveUpdateException(
          'Image could not be stored: ${_source(image)} (${_type(e)})',
        );
      }
    }
    _cleanUp(keep: name);
    return name;
  }

  static Future<Uint8List> _load(
    LiveUpdateImage image,
    ImageDeadline? deadline,
  ) async {
    if (image.bytes case final bytes?) return bytes;
    if (image.filePath case final path?) {
      try {
        return await File(path).readAsBytes();
      } on FileSystemException catch (e) {
        throw LiveUpdateException(
          'Image file could not be read: $path (${_type(e)})',
        );
      }
    }
    if (image.assetName case final name?) {
      final ByteData data;
      try {
        data = await rootBundle.load(name);
      } on Object catch (e) {
        // A missing asset is a FlutterError; other errors are mistakes in
        // the code.
        if (e is Error && e is! FlutterError) rethrow;
        throw LiveUpdateException(
          'Image asset could not be loaded: $name (${_type(e)})',
        );
      }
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
    if (!_reachable(url)) {
      throw LiveUpdateException('Image URL not valid: ${_shown(url)}');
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
    } on LiveUpdateException {
      rethrow;
    } on Exception catch (e) {
      // Such as a SocketException, an HttpException or a TlsException:
      // their messages hold the whole URL.
      throw LiveUpdateException(
        'Image download failed: ${_shown(url)} (${_type(e)})',
      );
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
        if (redirects >= 3 || target.scheme != 'https' || !_reachable(target)) {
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

  /// Whether [url] has a host and a port that a connection can use (a
  /// client throws an error, not an exception, for others).
  static bool _reachable(Uri url) =>
      url.host.isNotEmpty && (!url.hasPort || url.port > 0 && url.port < 65536);

  /// The type of [error] for an error message, named also in obfuscated
  /// builds, which rename types.
  static String _type(Object error) => switch (error) {
    PathNotFoundException() => 'PathNotFoundException',
    FileSystemException() => 'FileSystemException',
    SocketException() => 'SocketException',
    HandshakeException() => 'HandshakeException',
    TlsException() => 'TlsException',
    HttpException() => 'HttpException',
    FlutterError() => 'FlutterError',
    _ => '${error.runtimeType}',
  };

  /// [image] for an error message.
  static String _source(LiveUpdateImage image) => switch (image) {
    LiveUpdateImage(filePath: final path?) => 'file $path',
    LiveUpdateImage(assetName: final name?) => 'asset $name',
    LiveUpdateImage(url: final url?) => _shown(url),
    _ => 'image bytes',
  };

  /// [url] for an error message: without its query, fragment and user
  /// info, which can hold a signature or a password that apps must not
  /// log.
  static String _shown(Uri url) => Uri(
    scheme: url.scheme,
    host: url.host,
    port: url.hasPort ? url.port : null,
    path: url.path,
  ).toString();

  /// [source] scaled to fit [max] as PNG, or null when encoding failed.
  static Future<Uint8List?> _scaleToPng(Uint8List source, int max) async {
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
    return png?.buffer.asUint8List();
  }

  /// SHA-256 over the target size and the bytes (first 128 bits, hex).
  /// The bytes are not copied: the hash is fed in chunks.
  static String _hash(Uint8List bytes, int max) {
    late Digest digest;
    sha256.startChunkedConversion(
        ChunkedConversionSink<Digest>.withCallback((d) => digest = d.single),
      )
      ..add(ascii.encode('$max:'))
      ..add(bytes)
      ..close();
    return digest.toString().substring(0, 32);
  }

  void _cleanUp({required String keep}) {
    final now = DateTime.now();
    final cutoff = now.subtract(maxAge);
    final recent = now.subtract(minAgeOverLimit);
    final List<FileSystemEntity> entities;
    try {
      entities = directory.listSync();
    } on FileSystemException {
      return; // Cleaned up on a later write.
    }
    // The files that stay, and of those the ones that may go beyond the
    // limit (not used recently or kept for content shown later).
    var kept = 1;
    final removable = <(File, DateTime)>[];
    for (final entity in entities) {
      if (entity is! File) continue;
      final name = entity.uri.pathSegments.last;
      if (!name.startsWith(prefix) || name == keep) continue;
      try {
        final modified = entity.lastModifiedSync();
        if (modified.isBefore(cutoff)) {
          entity.deleteSync();
          continue;
        }
        kept++;
        if (modified.isBefore(recent)) removable.add((entity, modified));
      } on FileSystemException {
        // Another process may have removed it; ignore.
      }
    }
    if (kept <= maxFiles) return;
    // The least recently used first.
    removable.sort((a, b) => a.$2.compareTo(b.$2));
    for (final (file, _) in removable) {
      if (kept <= maxFiles) break;
      try {
        file.deleteSync();
      } on FileSystemException {
        // Another process may have removed it; ignore.
      }
      kept--;
    }
  }
}
