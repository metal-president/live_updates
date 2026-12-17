import 'dart:async';

import 'package:live_updates/live_updates.dart';
import 'package:meta/meta.dart';

/// Merges FCM tokens with the iOS push tokens of [LiveUpdates.tokens] into
/// one stream.
///
/// Every listener gets its own subscriptions. [LiveUpdates.tokens] replays
/// the current iOS tokens to each new listener; FCM sources replay theirs
/// as the FCM plugin does. A token is emitted when it differs from the
/// previous one of its kind (and live update), so a token that changes back
/// is reported again.
@internal
Stream<LiveUpdateToken> mergeTokens({
  required Stream<String> installationIds,
  Future<String?> Function()? initialRegistrationToken,
  Stream<String>? registrationTokenRefresh,
}) => Stream<LiveUpdateToken>.multi((listener) {
  var active = true;
  final subscriptions = <StreamSubscription<Object?>>[];
  // The latest FCM token of each type: a token that changes back (A, B, A)
  // must reach the server again. iOS tokens come deduplicated.
  final latest = <LiveUpdateTokenType, String>{};

  void error(Object e, StackTrace s) {
    if (active) listener.addError(e, s);
  }

  void Function(String?) fcm(LiveUpdateTokenType type) => (token) {
    if (!active || token == null || token.isEmpty) return;
    if (latest[type] == token) return;
    latest[type] = token;
    listener.add(LiveUpdateToken(type: type, value: token));
  };

  subscriptions.add(
    installationIds.listen(
      fcm(LiveUpdateTokenType.fcmInstallationId),
      onError: error,
    ),
  );
  // A refreshed token is newer than what the first getToken call returns
  // after it: that result is dropped then.
  var refreshed = false;
  final registration = fcm(LiveUpdateTokenType.fcmRegistrationToken);
  if (registrationTokenRefresh != null) {
    subscriptions.add(
      registrationTokenRefresh.listen((token) {
        refreshed = true;
        registration(token);
      }, onError: error),
    );
  }
  initialRegistrationToken?.call().then((token) {
    if (!refreshed) registration(token);
  }, onError: error);
  subscriptions.add(
    LiveUpdates.tokens.listen((token) {
      if (active) listener.add(token);
    }, onError: error),
  );

  listener.onCancel = () async {
    // A late getToken result is ignored from here on.
    active = false;
    final pending = List.of(subscriptions);
    subscriptions.clear();
    await Future.wait(pending.map((s) => s.cancel()));
  };
});
