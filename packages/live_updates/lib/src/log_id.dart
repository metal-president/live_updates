import 'dart:convert' show utf8;
import 'dart:math' show Random;

import 'package:crypto/crypto.dart' show Hmac, sha256;

/// A random key for [logId], new in each isolate (each Flutter engine).
final _key = List<int>.generate(16, (_) => Random.secure().nextInt(256));

/// A short stand-in for the update id [id] in logs and `toString()`: on
/// Android the id of an update started with a key is the key, which may be
/// the app's own id, such as an order number. Within one isolate (the
/// app's, or the background action handler's) the same id gives the same
/// text, so the log lines of one update can still be matched. The text
/// depends on a random key of the isolate, so a guessable id cannot be found
/// by trying.
String logId(String id) {
  final digest = Hmac(sha256, _key).convert(utf8.encode(id));
  return '#${digest.toString().substring(0, 8)}';
}

/// [error] as a log line shows it: only its type in release builds, where
/// the logs of a device can be read, since its text can hold the app's data
/// (a key, a route, a server's answer); its text in debug builds.
/// [withText] overrides the build mode, for tests.
String logError(Object error, {bool? withText}) {
  var text = withText ?? false;
  assert(() {
    text = withText ?? true;
    return true;
  }());
  return text ? '$error' : '${error.runtimeType}';
}

/// [name] (of an asset, or a key of `extraImages`) as a log line shows it:
/// only its length in release builds, since the app can build a name from its
/// data; in quotes in debug builds. [withText] overrides the build mode, for
/// tests.
String logName(String name, {bool? withText}) {
  var text = withText ?? false;
  assert(() {
    text = withText ?? true;
    return true;
  }());
  return text ? '"$name"' : '(${name.length} characters)';
}
