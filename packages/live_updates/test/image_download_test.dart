import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/src/image_store.dart';
import 'package:live_updates/src/platform/content_encoder.dart';

/// A canned response for one URL.
class _Reply {
  const _Reply(
    this.status, {
    this.location,
    this.body = const [],
    this.length,
    this.error,
    this.stream,
  });

  final int status;
  final String? location;
  final List<int> body;
  final int? length;

  /// The body, instead of [body].
  final Stream<List<int>>? stream;

  /// Thrown when the request is sent, as by a connection that closed.
  final Object? error;
}

class _FakeClient implements HttpClient {
  _FakeClient(this.replies, {this.delay = Duration.zero, this.connectError});

  final Map<String, _Reply> replies;
  final requested = <Uri>[];

  /// How long each request takes to connect.
  final Duration delay;

  /// Thrown instead of connecting, as when the device is offline.
  final Object? connectError;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requested.add(url);
    await Future<void>.delayed(delay);
    if (connectError case final error?) throw error;
    return _FakeRequest(replies[url.toString()] ?? const _Reply(404));
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRequest implements HttpClientRequest {
  _FakeRequest(this.reply);

  final _Reply reply;

  @override
  bool followRedirects = true;

  @override
  int maxRedirects = 5;

  @override
  Future<HttpClientResponse> close() async {
    if (reply.error case final error?) throw error;
    return _FakeResponse(reply);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeResponse extends Stream<List<int>> implements HttpClientResponse {
  _FakeResponse(this.reply);

  final _Reply reply;

  @override
  int get statusCode => reply.status;

  @override
  bool get isRedirect => reply.status >= 300 && reply.status < 400;

  @override
  int get contentLength => reply.length ?? reply.body.length;

  @override
  HttpHeaders get headers => _FakeHeaders(reply.location);

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) =>
      (reply.stream ??
              Stream.fromIterable([if (reply.body.isNotEmpty) reply.body]))
          .listen(
            onData,
            onError: onError,
            onDone: onDone,
            cancelOnError: cancelOnError,
          );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHeaders implements HttpHeaders {
  _FakeHeaders(this.location);

  final String? location;

  @override
  String? value(String name) =>
      name == HttpHeaders.locationHeader ? location : null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Encoder with ContentEncoder {
  _Encoder(this.dir, this.imagePrepareTimeout);

  final Directory dir;

  @override
  final Duration imagePrepareTimeout;

  @override
  String? get imageDirectory => dir.path;

  @override
  String get missingImageDirectoryHint => '';
}

void main() {
  late Directory dir;
  late ImageStore store;
  final png = File('example/assets/parcel.png').readAsBytesSync();

  setUp(() {
    dir = Directory.systemTemp.createTempSync('lu_download');
    store = ImageStore(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<String> download(_FakeClient client, String url) =>
      HttpOverrides.runZoned(
        () => store.store(LiveUpdateImage.network(Uri.parse(url))),
        createHttpClient: (_) => client,
      );

  Future<Object?> failure(_FakeClient client, String url) async {
    try {
      await download(client, url);
      return null;
    } on Object catch (e) {
      return e;
    }
  }

  testWidgets('downloads an https image', (tester) async {
    await tester.runAsync(() async {
      final client = _FakeClient({
        'https://cdn.test/a.png': _Reply(200, body: png),
      });
      expect(
        await download(client, 'https://cdn.test/a.png'),
        startsWith(ImageStore.prefix),
      );
    });
  });

  testWidgets('follows https redirects', (tester) async {
    await tester.runAsync(() async {
      final client = _FakeClient({
        'https://cdn.test/a.png': const _Reply(302, location: '/b.png'),
        'https://cdn.test/b.png': _Reply(200, body: png),
      });
      await download(client, 'https://cdn.test/a.png');
      expect(client.requested.map((u) => u.path), ['/a.png', '/b.png']);
    });
  });

  testWidgets('does not read the body of a redirect', (tester) async {
    await tester.runAsync(() async {
      // A body that never ends: reading it would use data until the time
      // for the images of the call is over.
      var sent = 0;
      var cancelled = false;
      late final StreamController<List<int>> body;
      Timer? timer;
      body = StreamController<List<int>>(
        onListen: () => timer = Timer.periodic(
          const Duration(milliseconds: 5),
          (_) => body.add(List.filled(1024, sent++)),
        ),
        onCancel: () {
          cancelled = true;
          timer?.cancel();
        },
      );
      final client = _FakeClient({
        'https://cdn.test/a.png': _Reply(
          302,
          location: '/b.png',
          stream: body.stream,
        ),
        'https://cdn.test/b.png': _Reply(200, body: png),
      });
      await download(
        client,
        'https://cdn.test/a.png',
      ).timeout(const Duration(seconds: 2));
      expect(client.requested.map((u) => u.path), ['/a.png', '/b.png']);
      // The connection is given up, not left open.
      expect(cancelled, isTrue);
      expect(sent, 0);
    });
  });

  testWidgets('rejects a redirect to http', (tester) async {
    await tester.runAsync(() async {
      final client = _FakeClient({
        'https://cdn.test/a.png': const _Reply(
          301,
          location: 'http://cdn.test/a.png',
        ),
      });
      final e = await failure(client, 'https://cdn.test/a.png');
      expect(e, isA<LiveUpdateException>());
      expect(client.requested, hasLength(1)); // http was never fetched
    });
  });

  testWidgets('rejects a redirect to a URL it cannot reach', (tester) async {
    await tester.runAsync(() async {
      for (final location in [
        'https:///a.png?sig=secret',
        'https://cdn.test:70000/a.png?sig=secret',
      ]) {
        final client = _FakeClient({
          'https://cdn.test/a.png': _Reply(302, location: location),
        });
        final e = await failure(client, 'https://cdn.test/a.png');
        expect(e, isA<LiveUpdateException>(), reason: location);
        expect('$e', isNot(contains('secret')), reason: location);
        expect(client.requested, hasLength(1), reason: location);
      }
    });
  });

  testWidgets('rejects more than three redirects', (tester) async {
    await tester.runAsync(() async {
      final client = _FakeClient({
        for (var i = 0; i < 5; i++)
          'https://cdn.test/$i': _Reply(302, location: '/${i + 1}'),
      });
      expect(
        await failure(client, 'https://cdn.test/0'),
        isA<LiveUpdateException>(),
      );
      expect(client.requested, hasLength(4));
    });
  });

  testWidgets(
    'a rejected redirect names the URL of the app and the reason, not '
    'the target',
    (tester) async {
      await tester.runAsync(() async {
        for (final (location, reason) in [
          ('http://other.test/token/b.png', 'not https'),
          ('https://other.test:70000/token/b.png', 'not a valid URL'),
        ]) {
          final client = _FakeClient({
            'https://cdn.test/a.png?sig=secret': _Reply(
              302,
              location: location,
            ),
          });
          final e = await failure(client, 'https://cdn.test/a.png?sig=secret');
          expect('$e', contains('https://cdn.test/a.png ($reason)'));
          expect('$e', isNot(contains('other.test')), reason: location);
          expect('$e', isNot(contains('token')), reason: location);
          expect('$e', isNot(contains('secret')), reason: location);
        }
        final client = _FakeClient({
          for (var i = 0; i < 5; i++)
            'https://cdn.test/$i': _Reply(302, location: '/${i + 1}'),
        });
        expect(
          '${await failure(client, 'https://cdn.test/0')}',
          contains('https://cdn.test/0 (more than 3)'),
        );
      });
    },
  );

  testWidgets('rejects error responses and oversized images', (tester) async {
    await tester.runAsync(() async {
      final client = _FakeClient({
        'https://cdn.test/missing': const _Reply(404),
        'https://cdn.test/big': const _Reply(
          200,
          length: ImageStore.maxDownloadBytes + 1,
        ),
        'https://cdn.test/streamed': _Reply(
          200,
          length: -1,
          body: List.filled(ImageStore.maxDownloadBytes + 1, 0),
        ),
      });
      for (final url in [
        'https://cdn.test/missing',
        'https://cdn.test/big',
        'https://cdn.test/streamed',
      ]) {
        final e = await failure(client, url);
        expect(e, isA<LiveUpdateException>(), reason: url);
      }
      expect(dir.listSync(), isEmpty); // nothing was written
    });
  });

  testWidgets('leaves the query of a URL out of errors', (tester) async {
    await tester.runAsync(() async {
      final client = _FakeClient({});
      // The query of a signed URL is a secret that apps may log.
      for (final url in [
        'https://cdn.test/missing.png?signature=secret',
        'http://cdn.test/a.png?signature=secret',
      ]) {
        final e = await failure(client, url);
        expect(e, isA<LiveUpdateException>(), reason: url);
        expect('$e', contains('cdn.test/'), reason: url);
        expect('$e', isNot(contains('secret')), reason: url);
      }
    });
  });

  testWidgets('a failed connection is a LiveUpdateException without the '
      'query', (tester) async {
    await tester.runAsync(() async {
      const url = 'https://cdn.test/a.png?signature=secret';
      // The message of an error of dart:io has the whole URL.
      final errors = <Object, _FakeClient>{
        'SocketException': _FakeClient(
          {},
          connectError: const SocketException('Connection refused'),
        ),
        'HttpException': _FakeClient({
          url: _Reply(
            200,
            error: HttpException(
              'Connection closed before full header was received',
              uri: Uri.parse(url),
            ),
          ),
        }),
        'HandshakeException': _FakeClient(
          {},
          connectError: const HandshakeException('Bad certificate'),
        ),
      };
      for (final MapEntry(key: type, value: client) in errors.entries) {
        final e = await failure(client, url);
        expect(e, isA<LiveUpdateException>(), reason: '$type');
        expect('$e', contains('https://cdn.test/a.png'), reason: '$type');
        expect('$e', contains('$type'), reason: '$type');
        expect('$e', isNot(contains('secret')), reason: '$type');
        // The type only, not the message of the error.
        expect('$e', isNot(contains('Connection')), reason: '$type');
      }
    });
  });

  group('the images of one call', () {
    Future<Object?> encode(
      _FakeClient client,
      LiveUpdateContent content,
      Duration limit,
    ) => HttpOverrides.runZoned(() async {
      try {
        await _Encoder(dir, limit).encodeContent(content);
        return null;
      } on Object catch (e) {
        return e;
      }
    }, createHttpClient: (_) => client);

    testWidgets('fail when a download does not finish in time', (tester) async {
      await tester.runAsync(() async {
        final client = _FakeClient({
          'https://cdn.test/a.png': _Reply(200, body: png),
        }, delay: const Duration(seconds: 2));
        final watch = Stopwatch()..start();
        final e = await encode(
          client,
          LiveUpdateContent(
            title: 'Order',
            image: LiveUpdateImage.network(Uri.parse('https://cdn.test/a.png')),
          ),
          const Duration(milliseconds: 200),
        );
        expect(e, isA<LiveUpdateException>());
        expect('$e', contains('timed out'));
        expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
        expect(dir.listSync(), isEmpty);
      });
    });

    testWidgets('share one time limit', (tester) async {
      await tester.runAsync(() async {
        final client = _FakeClient({
          'https://cdn.test/a.png': _Reply(200, body: png),
          'https://cdn.test/b.png': _Reply(200, body: png),
        }, delay: const Duration(milliseconds: 500));
        final content = LiveUpdateContent(
          title: 'Order',
          image: LiveUpdateImage.network(Uri.parse('https://cdn.test/a.png')),
          endedContent: LiveUpdateEndedContent(
            title: 'Done',
            image: LiveUpdateImage.network(Uri.parse('https://cdn.test/b.png')),
          ),
        );
        // Each download alone fits; both together do not.
        final watch = Stopwatch()..start();
        final e = await encode(client, content, const Duration(seconds: 1));
        expect(e, isA<LiveUpdateException>());
        expect('$e', contains('timed out'));
        expect(watch.elapsed, lessThan(const Duration(milliseconds: 1400)));
        expect(client.requested.map((u) => u.path), ['/a.png', '/b.png']);
        // With time for both, they are stored.
        expect(
          await encode(
            _FakeClient(client.replies, delay: client.delay),
            content,
            const Duration(seconds: 5),
          ),
          isNull,
        );
      });
    });

    testWidgets('download a URL used twice once', (tester) async {
      await tester.runAsync(() async {
        final client = _FakeClient({
          'https://cdn.test/logo.png': _Reply(200, body: png),
        }, delay: const Duration(milliseconds: 600));
        final logo = Uri.parse('https://cdn.test/logo.png');
        // One download fits in the time; two would not.
        final e = await encode(
          client,
          LiveUpdateContent(
            title: 'Order',
            image: LiveUpdateImage.network(logo),
            endedContent: LiveUpdateEndedContent(
              title: 'Done',
              image: LiveUpdateImage.network(logo, maxDimension: 64),
            ),
          ),
          const Duration(seconds: 1),
        );
        expect(e, isNull);
        expect(client.requested, [logo]);
        expect(dir.listSync(), hasLength(2)); // one file per size
      });
    });

    testWidgets('give a slow extra image only the time left', (tester) async {
      await tester.runAsync(() async {
        final client = _FakeClient({
          'https://cdn.test/logo.png': _Reply(200, body: png),
        }, delay: const Duration(seconds: 2));
        final watch = Stopwatch()..start();
        // The extra image is left out; the ended image, which the content
        // needs, is stored first.
        final e = await encode(
          client,
          LiveUpdateContent(
            title: 'Order',
            android: const AndroidLiveUpdateOptions(
              customLayout: AndroidCustomLayout('live_update_custom'),
            ),
            extraImages: {
              'logo': LiveUpdateImage.network(
                Uri.parse('https://cdn.test/logo.png'),
              ),
            },
            endedContent: LiveUpdateEndedContent(
              title: 'Done',
              image: LiveUpdateImage.memory(png, maxDimension: 32),
            ),
          ),
          const Duration(milliseconds: 500),
        );
        expect(e, isNull);
        expect(watch.elapsed, lessThan(const Duration(milliseconds: 1500)));
      });
    });
  });
}
