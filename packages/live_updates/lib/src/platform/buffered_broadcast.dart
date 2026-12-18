import 'dart:async';

/// A broadcast stream that keeps events until a listener takes them.
///
/// Native code delivers taps and starts once Dart observes them; keeping
/// them here means an event that arrives between subscriptions, or before
/// the first `listen`, still reaches the next listener.
///
/// An event is taken when a listener that is not paused gets it. Kept events
/// go out one at a time and synchronously, so a listener that stops (such
/// as `first`) or pauses (such as an `await for` loop whose body runs, or
/// `asyncMap`) leaves the rest kept, for the next listener or until it
/// resumes, instead of in its buffer, where they would be lost if it
/// stopped. While one listener is not paused, every listener gets each
/// event, as with any broadcast stream (a paused one in its buffer).
class BufferedBroadcast<T> {
  /// Creates the stream. [start], if given, connects the native observer on
  /// first use, which calls [add]. At most [maxKept] events are kept (the
  /// oldest are dropped); `null` keeps all.
  BufferedBroadcast([this._start, this.maxKept]);

  final void Function(void Function(T event) add)? _start;

  /// The most events kept while no listener takes them (`null`: no limit).
  final int? maxKept;

  final _kept = <T>[];
  final _listeners = <_Listener<T>>[];
  bool _started = false;
  bool _delivering = false;

  /// The stream; starts the native observer on first use.
  Stream<T> get stream {
    if (!_started) {
      _started = true;
      _start?.call(add);
    }
    return _stream;
  }

  late final Stream<T> _stream = Stream<T>.multi((controller) {
    final listener = _Listener(controller);
    controller
      ..onPause = (() => listener.paused = true)
      ..onResume = (() {
        listener.paused = false;
        scheduleMicrotask(_deliver);
      })
      ..onCancel = (() => _listeners.remove(listener));
    _listeners.add(listener);
    // After `listen` returned: `first` sets its handler only then, so an
    // event delivered inside `listen` would be lost.
    scheduleMicrotask(_deliver);
  }, isBroadcast: true);

  /// Keeps [event] until a listener takes it.
  void add(T event) {
    if (maxKept case final max? when _kept.length >= max) _kept.removeAt(0);
    _kept.add(event);
    _deliver();
  }

  /// Drops the kept events that [test] matches, which no listener needs
  /// any more.
  void removeKept(bool Function(T event) test) => _kept.removeWhere(test);

  /// Hands kept events to the listeners in order, one at a time, while one
  /// of them is not paused. An event added while one is delivered waits for
  /// its turn.
  void _deliver() {
    if (_delivering) return;
    _delivering = true;
    try {
      while (_kept.isNotEmpty && _listeners.any((l) => !l.paused)) {
        final event = _kept.removeAt(0);
        for (final l in List.of(_listeners)) {
          // A listener may stop while an earlier one gets the event.
          if (_listeners.contains(l)) l.controller.addSync(event);
        }
      }
    } finally {
      _delivering = false;
    }
  }
}

class _Listener<T> {
  _Listener(this.controller);

  final MultiStreamController<T> controller;
  bool paused = false;
}
