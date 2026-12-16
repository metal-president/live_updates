import 'dart:async';

/// Lifecycle events from a native observer, as two streams: [events] as they
/// happen, and [startedIds], which keeps the starts that come before anything
/// listens for the first listener.
///
/// The native bridges keep starts from the app's launch until Dart observes
/// them, so a live update started by a schedule or a push while the app was
/// starting is still reported once.
class LifecycleEvents {
  /// Creates the streams. [start] connects the native observer on first use.
  LifecycleEvents(this._start);

  /// The most starts kept while nothing listens to [startedIds].
  static const maxKeptStarts = 64;

  final void Function(void Function(String id, String event) add) _start;
  final _events = StreamController<(String, String)>.broadcast();
  late final _started = StreamController<String>.broadcast(
    onListen: _flushStarts,
  );
  final _keptStarts = <String>[];
  // Native observers may list a live update again (for example when the
  // observer restarts), so each start is reported once until the update
  // ends: on Android a keyed update keeps its id (the key) when it starts
  // again.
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
    return _started.stream;
  }

  void _connect() {
    if (_connected) return;
    _connected = true;
    _start(add);
  }

  /// Reports an event of the live update [id].
  void add(String id, String event) {
    if (event == 'started' && _reportedStarts.add(id)) {
      if (_started.hasListener) {
        _started.add(id);
      } else {
        if (_keptStarts.length == maxKeptStarts) _keptStarts.removeAt(0);
        _keptStarts.add(id);
      }
    } else if (event == 'ended' || event == 'dismissed') {
      _reportedStarts.remove(id);
    }
    _events.add((id, event));
  }

  void _flushStarts() {
    final kept = List.of(_keptStarts);
    _keptStarts.clear();
    kept.forEach(_started.add);
  }
}
