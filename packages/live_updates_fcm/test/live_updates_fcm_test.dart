import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:live_updates/live_updates.dart';
import 'package:live_updates/live_updates_platform_interface.dart';
import 'package:live_updates_fcm/live_updates_fcm.dart';

class _RecordingPlatform extends NoopLiveUpdatesPlatform {
  final payloads = <Map<String, Object?>>[];

  @override
  Future<bool> handleRemotePayload(Map<String, Object?> data) async {
    payloads.add(data);
    return true;
  }
}

void main() {
  late _RecordingPlatform platform;
  setUp(() => LiveUpdatesPlatform.instance = platform = _RecordingPlatform());

  test('forwards live_updates messages', () async {
    const data = {
      'live_updates_event': 'update',
      'live_updates_id': 'order-1',
      'live_updates_content': '{"title":"On the way","progress":0.5}',
    };
    expect(
      await LiveUpdatesFcm.handleMessage(const RemoteMessage(data: data)),
      isTrue,
    );
    expect(platform.payloads, [data]);
  });

  test('listen reports a message that cannot be applied', () async {
    LiveUpdatesPlatform.instance = _ThrowingPlatform();
    final messages = StreamController<RemoteMessage>();
    final errors = <Object>[];
    final sub = LiveUpdatesFcm.listen(
      messages: messages.stream,
      onError: (e, _) => errors.add(e),
    );
    messages.add(
      const RemoteMessage(
        data: {
          'live_updates_event': 'update',
          'live_updates_id': 'order-1',
          'live_updates_content': '{bad',
        },
      ),
    );
    await pumpEventQueue();
    expect(errors, hasLength(1));
    await sub.cancel();
  });

  test('without onError, listen prints the error in debug builds', () async {
    LiveUpdatesPlatform.instance = _ThrowingPlatform();
    final printed = <String?>[];
    final saved = debugPrint;
    debugPrint = (message, {wrapWidth}) => printed.add(message);
    addTearDown(() => debugPrint = saved);
    final messages = StreamController<RemoteMessage>();
    final sub = LiveUpdatesFcm.listen(messages: messages.stream);
    messages.add(
      const RemoteMessage(
        data: {
          'live_updates_event': 'update',
          'live_updates_id': 'order-1',
          'live_updates_content': '{bad',
        },
      ),
    );
    await pumpEventQueue();
    expect(kDebugMode, isTrue);
    expect(printed, [contains('could not apply a message')]);
    await sub.cancel();
  });

  test('tokens uses the registration token only when asked to', () async {
    final messaging = _FakeMessaging();
    final got = <(LiveUpdateTokenType, String)>[];
    var sub = LiveUpdatesFcm.tokens(messaging: messaging)
        .listen((t) => got.add((t.type, t.value)));
    await pumpEventQueue();
    messaging.registered.add('fid-1');
    messaging.refresh.add('reg-2');
    await pumpEventQueue();
    expect(got, [(LiveUpdateTokenType.fcmInstallationId, 'fid-1')]);
    expect(messaging.getTokenCalls, 0);
    await sub.cancel();

    got.clear();
    sub = LiveUpdatesFcm.tokens(
      messaging: messaging,
      includeRegistrationToken: true,
    ).listen((t) => got.add((t.type, t.value)));
    await pumpEventQueue();
    messaging.refresh.add('reg-3');
    messaging.registered.add('fid-1');
    await pumpEventQueue();
    expect(got, [
      (LiveUpdateTokenType.fcmRegistrationToken, 'reg-1'),
      (LiveUpdateTokenType.fcmRegistrationToken, 'reg-3'),
      (LiveUpdateTokenType.fcmInstallationId, 'fid-1'),
    ]);
    expect(messaging.getTokenCalls, 1);
    await sub.cancel();
  });

  test('ignores other messages', () async {
    expect(await LiveUpdatesFcm.handleData({'chat': 'hi'}), isFalse);
    expect(platform.payloads, isEmpty);
  });
}

class _ThrowingPlatform extends NoopLiveUpdatesPlatform {
  @override
  Future<bool> handleRemotePayload(Map<String, Object?> data) async =>
      throw const FormatException('malformed content');
}

/// FCM with installation IDs and registration tokens the test adds.
class _FakeMessaging extends Fake implements FirebaseMessaging {
  final registered = StreamController<String>.broadcast();
  final refresh = StreamController<String>.broadcast();
  var getTokenCalls = 0;

  @override
  Stream<String> get onRegistered => registered.stream;

  @override
  Stream<String> get onTokenRefresh => refresh.stream;

  @override
  Future<String?> getToken({
    String? vapidKey,
    String? serviceWorkerScriptPath,
  }) async {
    getTokenCalls++;
    return 'reg-1';
  }
}
