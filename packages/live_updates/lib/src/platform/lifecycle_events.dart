import 'dart:async';

import 'buffered_broadcast.dart';

/// Lifecycle events from a native observer, as two streams: [events] as they
/// happen, and [startedIds], which keeps the starts until a listener takes
/// them (see [BufferedBroadcast]).
///
/// The native bridges keep starts from the app's launch until Dart observes
/// them, so a live update started by a schedule or a push while the app was
/// starting is still reported once. A kept start of an update that ended
/// before a listener took it is dropped.
class LifecycleEvents {
  /// Creates the streams. [start] connects the native observer on first use.
  ///
  /// With [dedupeStarts], a start of an id already reported is dropped
  /// until that update ends: the iOS observer may list an activity again
  /// (for example when it restarts). Android reports each start once, and a
  /// keyed update keeps its id (the key) when it starts again, so a start
  /// whose end Dart did not see must not hide the next one: it passes
  /// `false`.
  LifecycleEvents(this._start, {this.dedupeStarts = true});

  /// The most starts kept while no listener of [startedIds] takes them.
  static const maxKeptStarts = 64;

  /// Whether a start of an id already reported is dropped until it ends.
  final bool dedupeStarts;

  final void Function(void Function(String id, String event) add) _start;
  final _events = StreamController<(String, String)>.broadcast();
  final _starts = BufferedBroadcast<String>(null, maxKeptStarts);
  final _reportedStarts = <String>{};
  bool _connected = false;

  /// Events as `(id, event)`: `started`, `active`, `stale`, `ended` or
  /// `dismissed`.
  Stream<(String, String)> get events {
    _connect();
    return _events.stream;
  }

  /// Ids of live updates that started.
  Stream<String> get startedIds {
    _connect();
    return _starts.stream;
  }

  void _connect() {
    if (_connected) return;
    _connected = true;
    _start(add);
  }

  /// Reports an event of the live update [id].
  void add(String id, String event) {
    if (event == 'started') {
      if (!dedupeStarts || _reportedStarts.add(id)) _starts.add(id);
    } else if (event == 'ended' || event == 'dismissed') {
      _reportedStarts.remove(id);
      _starts.removeKept((kept) => kept == id);
    }
    _events.add((id, event));
  }
}
