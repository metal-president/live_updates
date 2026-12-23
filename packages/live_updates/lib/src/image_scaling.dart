import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:meta/meta.dart';

/// The most pixels of an image that is decoded (about 210 MB in memory).
/// Photos of 48 and 50 megapixels fit, which can have slightly more than 50
/// million pixels. Formats such as PNG are decoded at their full size before
/// they are scaled down, so a small file that declares a huge size could
/// otherwise use gigabytes.
const _maxPixels = 52000000;

/// Whether an image of [width] x [height] pixels is too big to decode.
@visibleForTesting
bool tooManyPixels(int width, int height) => width * height > _maxPixels;

/// Thrown by [scaleToPng] for an image with too many pixels to decode.
class TooManyPixelsException implements Exception {
  /// Creates the exception for an image of [width] x [height] pixels.
  const TooManyPixelsException(this.width, this.height);

  /// Width the image declares.
  final int width;

  /// Height the image declares.
  final int height;

  @override
  String toString() => 'TooManyPixelsException($width x $height)';
}

/// [source] scaled down to fit [max] x [max] pixels as PNG, or null when
/// encoding failed.
///
/// Throws a [TooManyPixelsException] before decoding an image with too many
/// pixels, and an [Exception] when [source] is not an image.
Future<Uint8List?> scaleToPng(Uint8List source, int max) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(source);
  ui.ImageDescriptor? descriptor;
  ui.Codec? codec;
  ui.Image? image;
  try {
    // Reads the header only.
    descriptor = await ui.ImageDescriptor.encoded(buffer);
    final width = descriptor.width;
    final height = descriptor.height;
    if (tooManyPixels(width, height)) {
      throw TooManyPixelsException(width, height);
    }
    final scale = [
      1.0,
      max / width,
      max / height,
    ].reduce((a, b) => a < b ? a : b);
    codec = await descriptor.instantiateCodec(
      targetWidth: (width * scale).round().clamp(1, max),
      targetHeight: (height * scale).round().clamp(1, max),
    );
    image = (await codec.getNextFrame()).image;
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    return png?.buffer.asUint8List();
  } finally {
    image?.dispose();
    codec?.dispose();
    descriptor?.dispose();
    buffer.dispose();
  }
}
