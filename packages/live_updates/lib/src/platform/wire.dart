/// String formats shared with the native bridges.
library;

import 'dart:convert';

import '../models.dart'
    show
        LiveUpdateActionEvent,
        LiveUpdateFailure,
        LiveUpdateTap,
        LiveUpdateToken,
        LiveUpdateTokenType;

/// A button press from the native bridges: a JSON object with `id` (unique
/// per press), `update` (update id), `action` (action id), `key` (the
/// update's key, if any) and `at` (milliseconds since 1970). Unknown fields
/// are kept by the bridges and ignored here. `null` when it is malformed.
LiveUpdateActionEvent? parsePress(String json) {
  final Object? press;
  try {
    press = jsonDecode(json);
  } on FormatException {
    return null;
  }
  if (press
      case {
        'id': final String id,
        'update': final String update,
        'action': final String action,
        'at': final num at,
      }
      when id.isNotEmpty && update.isNotEmpty && action.isNotEmpty) {
    return LiveUpdateActionEvent(
      id: id,
      updateId: update,
      actionId: action,
      key: switch (press['key']) {
        final String key => key,
        _ => null,
      },
      pressedAt: DateTime.fromMillisecondsSinceEpoch(at.round()),
    );
  }
  return null;
}

/// A tap from the native bridges: a JSON object with `update` (update id),
/// and `key` and `route` when the update has them. `null` when it is
/// malformed.
LiveUpdateTap? parseTap(String json) {
  final Object? tap;
  try {
    tap = jsonDecode(json);
  } on FormatException {
    return null;
  }
  if (tap case {'update': final String update} when update.isNotEmpty) {
    return LiveUpdateTap(
      updateId: update,
      key: switch (tap['key']) {
        final String key => key,
        _ => null,
      },
      route: switch (tap['route']) {
        final String route => route,
        _ => null,
      },
    );
  }
  return null;
}

/// A push token from the native bridges: a JSON object with `type`
/// (`pushToStart` or `activity`), `value` (hex) and, for `activity`,
/// `update` (update id) and `key`. Without `value`, the token of that
/// update is gone (the update ended). Returns `(type, update id, token)`,
/// with a `null` token for a removal, or `null` when it is malformed.
(LiveUpdateTokenType, String?, LiveUpdateToken?)? parseToken(String json) {
  final Object? token;
  try {
    token = jsonDecode(json);
  } on FormatException {
    return null;
  }
  if (token is! Map<String, Object?>) return null;
  final type = switch (token['type']) {
    'pushToStart' => LiveUpdateTokenType.pushToStart,
    'activity' => LiveUpdateTokenType.activity,
    _ => null,
  };
  if (type == null) return null;
  final update = switch (token['update']) {
    final String update when update.isNotEmpty => update,
    _ => null,
  };
  if (type == LiveUpdateTokenType.activity && update == null) return null;
  final key = switch (token['key']) {
    final String key => key,
    _ => null,
  };
  return switch (token['value']) {
    final String value when value.isNotEmpty => (
      type,
      update,
      LiveUpdateToken(
        type: type,
        value: value,
        updateId: type == LiveUpdateTokenType.activity ? update : null,
        key: type == LiveUpdateTokenType.activity ? key : null,
      ),
    ),
    null => (type, update, null),
    _ => null,
  };
}

/// `"<state>:<update id>"`: a lifecycle event, returned as `(id, state)`.
/// The state never contains `:`, so ids may.
(String, String)? parseEvent(String s) {
  final at = s.indexOf(':');
  if (at <= 0) return null;
  return (s.substring(at + 1), s.substring(0, at));
}

/// Seconds for the native `end`: -1 keeps the final content (system default
/// policy on iOS), 0 removes it now.
double dismissSeconds(Duration? dismissAfter) =>
    dismissAfter == null ? -1 : dismissAfter.inMilliseconds / 1000;

/// Schedules from the native bridges: a JSON array of `{"key": String,
/// "at": seconds since 1970}`. Malformed entries are skipped.
List<(String, DateTime)> parseSchedules(String json) {
  final Object? list;
  try {
    list = jsonDecode(json);
  } on FormatException {
    return const [];
  }
  if (list is! List) return const [];
  return [
    for (final e in list)
      if (e case {'key': final String key, 'at': final num at})
        (key, DateTime.fromMillisecondsSinceEpoch((at * 1000).round())),
  ];
}

/// The reason of an iOS bridge error from its code
/// (`LiveUpdatesBridge.Failure` in Swift; keep both in sync).
LiveUpdateFailure failureFromCode(int code) => switch (code) {
  1 => LiveUpdateFailure.disabled,
  2 => LiveUpdateFailure.limitReached,
  3 => LiveUpdateFailure.notInForeground,
  4 => LiveUpdateFailure.unsupported,
  5 => LiveUpdateFailure.ended,
  _ => LiveUpdateFailure.other,
};

/// The reason of an Android bridge exception from its name
/// (`LiveUpdatesBridge.failureReason` in Java).
LiveUpdateFailure failureFromName(String name) => switch (name) {
  'disabled' => LiveUpdateFailure.disabled,
  'limitReached' => LiveUpdateFailure.limitReached,
  'notInForeground' => LiveUpdateFailure.notInForeground,
  'unsupported' => LiveUpdateFailure.unsupported,
  'ended' => LiveUpdateFailure.ended,
  _ => LiveUpdateFailure.other,
};
