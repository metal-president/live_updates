/// Firebase Cloud Messaging integration for live_updates.
library;

import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, kDebugMode, visibleForTesting;
import 'package:live_updates/live_updates.dart';

import 'src/tokens.dart';

/// Connects FCM data messages to [LiveUpdates].
///
/// Android: FCM data messages carrying `live_updates_*` keys start, update
/// or end Live Updates through [LiveUpdates.handleRemotePayload]. Call
/// [listen] once for foreground messages and [handleMessage] from your
/// background handler.
///
/// iOS: Live Activities are updated by APNs directly, which FCM can relay.
/// Register the tokens from [tokens] with your server and send pushes with
/// FCM's `apns.live_activity_token` field (or with APNs).
abstract final class LiveUpdatesFcm {
  /// Data key that marks a message as a live_updates message.
  static const eventKey = 'live_updates_event';

  /// Whether [data] is a live_updates message.
  static bool isLiveUpdatesMessage(Map<String, Object?> data) =>
      data.containsKey(eventKey);

  /// Applies [message] if it is a live_updates message. Returns whether it
  /// was handled. Safe to call from a background message handler.
  ///
  /// On Android, throws a [LiveUpdateException] for a live_updates message
  /// it cannot apply (such as an unknown event, a missing id or content that
  /// is not a JSON object), which changes nothing. It also throws when the
  /// system rejects the notification itself; that message still counts for the
  /// order, so older ones are dropped, and it can be handled again (see
  /// [LiveUpdates.handleRemotePayload]). When the user turned off notifications
  /// or the channel, it does not throw: it returns `true`, and nothing is shown.
  static Future<bool> handleMessage(RemoteMessage message) =>
      handleData(message.data);

  /// Same as [handleMessage] for a raw data map.
  static Future<bool> handleData(Map<String, Object?> data) async {
    if (!isLiveUpdatesMessage(data)) return false;
    return LiveUpdates.handleRemotePayload(data);
  }

  /// Every token your server needs, as one stream:
  ///
  /// - the Firebase Installation ID ([LiveUpdateTokenType.fcmInstallationId],
  ///   send to it with `message.fid`) when FCM reports a registration (at
  ///   startup unless auto-init is off, possibly before you listen; after
  ///   each `FirebaseMessaging.instance.register()` call; when the ID
  ///   changes): the first report this subscription gets, then each one with
  ///   another ID, so call `register()` after listening. To get the same ID
  ///   again, for example after the user signs in to another account,
  ///   listen again and call `register()`,
  /// - optionally the legacy registration token
  ///   ([LiveUpdateTokenType.fcmRegistrationToken], `message.token`) when
  ///   [includeRegistrationToken] is `true`. Firebase only issues it while
  ///   installation IDs are turned off; with them on, the stream reports an
  ///   error for it instead,
  /// - on iOS, the tokens of [LiveUpdates.tokens]: the push-to-start token
  ///   and the push token of each live update that is running or starts
  ///   later (those started with `LiveUpdatePush.token`).
  ///
  /// Send each [LiveUpdateToken] to your server and keep the latest per
  /// device, [LiveUpdateToken.type] and [LiveUpdateToken.key]
  /// ([LiveUpdateToken.updateId] for a live update started without a key),
  /// and drop the token of a live update once it ends. Tokens let
  /// anyone holding them push to this device: send them over an
  /// authenticated connection and do not log them.
  ///
  /// ```dart
  /// LiveUpdatesFcm.tokens().listen(api.registerToken, onError: report);
  /// await FirebaseMessaging.instance.register();
  /// ```
  static Stream<LiveUpdateToken> tokens({
    FirebaseMessaging? messaging,
    bool includeRegistrationToken = false,
  }) {
    final m = messaging ?? FirebaseMessaging.instance;
    return mergeTokens(
      installationIds: m.onRegistered,
      // The registration token APIs are deprecated in favor of FIDs and fail
      // while installation IDs are turned on; they are only used when the app
      // asks for them.
      // ignore: deprecated_member_use
      initialRegistrationToken: includeRegistrationToken ? m.getToken : null,
      registrationTokenRefresh: includeRegistrationToken
          // ignore: deprecated_member_use
          ? m.onTokenRefresh
          : null,
    );
  }

  /// Handles foreground FCM messages until the subscription is cancelled.
  ///
  /// A live_updates message that cannot be applied (malformed content, or
  /// a notification that the system rejects) is
  /// reported to [onError] instead of becoming an uncaught error; without
  /// [onError] it is printed in debug builds.
  static StreamSubscription<RemoteMessage> listen({
    void Function(Object error, StackTrace stack)? onError,
    @visibleForTesting Stream<RemoteMessage>? messages,
  }) => (messages ?? FirebaseMessaging.onMessage).listen((message) async {
    try {
      await handleMessage(message);
    } on Object catch (error, stack) {
      if (onError != null) {
        onError(error, stack);
      } else if (kDebugMode) {
        // debugPrint prints in release builds too.
        debugPrint('live_updates_fcm: could not apply a message: $error');
      }
    }
  });
}
