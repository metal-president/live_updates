import 'dart:async';

import '../models.dart';

/// The current push tokens, as one broadcast stream that gives every new
/// listener the current token of each kind first.
///
/// A kind is the push-to-start token, or the token of one live update. The
/// native bridges report tokens from the app's start, so a listener that
/// subscribes late still learns every current token. A token equal to the
/// current one of its kind is not repeated; one that changes back is.
class TokenStore {
  /// Creates the store. [start] connects the native observer on first use.
  TokenStore(this._start);

  final void Function(
    void Function(
      LiveUpdateTokenType type,
      String? updateId,
      LiveUpdateToken? token,
    )
    report,
  )
  _start;
  final _controller = StreamController<LiveUpdateToken>.broadcast(sync: true);
  final _current = <(LiveUpdateTokenType, String?), LiveUpdateToken>{};
  bool _started = false;

  /// The stream; starts the native observer on first access.
  Stream<LiveUpdateToken> get stream {
    if (!_started) {
      _started = true;
      _start(report);
    }
    return Stream<LiveUpdateToken>.multi((listener) {
      // A snapshot: a token reported while replaying comes after it.
      for (final token in List.of(_current.values)) {
        listener.add(token);
      }
      final subscription = _controller.stream.listen(
        listener.add,
        onError: listener.addError,
        onDone: listener.close,
      );
      listener
        ..onCancel = subscription.cancel
        ..onPause = subscription.pause
        ..onResume = subscription.resume;
    });
  }

  /// Records a token of [type] (and [updateId] for an update's token), or,
  /// with a `null` [token], forgets the token of that kind because the
  /// update ended.
  void report(
    LiveUpdateTokenType type,
    String? updateId,
    LiveUpdateToken? token,
  ) {
    final kind = (type, updateId);
    if (token == null) {
      _current.remove(kind);
      return;
    }
    if (_current[kind] == token) return;
    _current[kind] = token;
    _controller.add(token);
  }
}
