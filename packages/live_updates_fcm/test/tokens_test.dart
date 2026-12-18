import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/live_updates_platform_interface.dart';
import 'package:live_updates_fcm/src/tokens.dart';

class _TokenPlatform extends NoopLiveUpdatesPlatform {
  final tokens$ = StreamController<LiveUpdateToken>.broadcast();

  @override
  Stream<LiveUpdateToken> get tokens => tokens$.stream;
}

const _pushToStart = LiveUpdateToken(
  type: LiveUpdateTokenType.pushToStart,
  value: 'aa',
);

const _activity = LiveUpdateToken(
  type: LiveUpdateTokenType.activity,
  value: 'bb',
  updateId: 'a2',
  key: 'order-2',
);

void main() {
  late _TokenPlatform p;
  setUp(() => LiveUpdatesPlatform.instance = p = _TokenPlatform());

  Future<void> pump() => Future<void>.delayed(Duration.zero);

  test('merges FCM and iOS tokens, FCM ones deduplicated', () async {
    final fids = StreamController<String>.broadcast();
    final got = <LiveUpdateToken>[];
    final sub = mergeTokens(installationIds: fids.stream).listen(got.add);
    await pump();

    fids
      ..add('fid-1')
      ..add('fid-1');
    p.tokens$
      ..add(_pushToStart)
      ..add(_activity);
    await pump();

    expect(got, const [
      LiveUpdateToken(
        type: LiveUpdateTokenType.fcmInstallationId,
        value: 'fid-1',
      ),
      _pushToStart,
      _activity,
    ]);
    await sub.cancel();
  });

  test('an FCM token that changes back is reported again', () async {
    final fids = StreamController<String>.broadcast();
    final got = <String>[];
    final sub = mergeTokens(installationIds: fids.stream)
        .listen((t) => got.add(t.value));
    await pump();
    fids
      ..add('A')
      ..add('B')
      ..add('A')
      ..add('A');
    await pump();
    expect(got, ['A', 'B', 'A']);
    await sub.cancel();
  });

  test('registration token only when requested', () async {
    final got = <LiveUpdateToken>[];
    final refresh = StreamController<String>.broadcast();
    final sub = mergeTokens(
      installationIds: const Stream.empty(),
      initialRegistrationToken: () async => 'reg-1',
      registrationTokenRefresh: refresh.stream,
    ).listen(got.add);
    await pump();
    refresh.add('reg-2');
    await pump();
    expect(got.map((t) => (t.type, t.value)), [
      (LiveUpdateTokenType.fcmRegistrationToken, 'reg-1'),
      (LiveUpdateTokenType.fcmRegistrationToken, 'reg-2'),
    ]);
    await sub.cancel();
  });

  test(
    'a late first registration token does not replace a newer one',
    () async {
      final first = Completer<String?>();
      final refresh = StreamController<String>.broadcast();
      final got = <String>[];
      final sub = mergeTokens(
        installationIds: const Stream.empty(),
        initialRegistrationToken: () => first.future,
        registrationTokenRefresh: refresh.stream,
      ).listen((t) => got.add(t.value));
      await pump();
      // The token changed before getToken answered with the one before.
      refresh.add('reg-2');
      await pump();
      first.complete('reg-1');
      await pump();
      expect(got, ['reg-2']);
      await sub.cancel();
    },
  );

  test('toString does not reveal the token', () {
    // A value that the short hexadecimal hash shown instead cannot contain.
    const token = LiveUpdateToken(
      type: LiveUpdateTokenType.activity,
      value: 'secret-token',
      updateId: 'a2',
      key: 'order-2',
    );
    expect(token.toString(), isNot(contains('secret-token')));
  });

  test('cancelling stops listening to the iOS tokens', () async {
    final sub = mergeTokens(installationIds: const Stream.empty())
        .listen((_) {});
    await pump();
    expect(p.tokens$.hasListener, isTrue);
    await sub.cancel();
    expect(p.tokens$.hasListener, isFalse);
  });

  test('each listener gets its own tokens', () async {
    final fids = StreamController<String>.broadcast();
    final stream = mergeTokens(installationIds: fids.stream);
    final a = <LiveUpdateToken>[];
    final b = <LiveUpdateToken>[];
    final subA = stream.listen(a.add);
    final subB = stream.listen(b.add);
    await pump();
    fids.add('fid-1');
    await pump();
    expect(a, hasLength(1));
    expect(b, hasLength(1));
    await subA.cancel();
    await subB.cancel();
  });

  test('late results after cancel are ignored', () async {
    final slow = Completer<String?>();
    final sub = mergeTokens(
      installationIds: const Stream.empty(),
      initialRegistrationToken: () => slow.future,
    ).listen((_) => fail('no token expected after cancel'));
    await sub.cancel();
    slow.complete('late');
    await pump();
  });
}
