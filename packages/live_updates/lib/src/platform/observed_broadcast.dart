import 'dart:async';

/// Button presses from a native observer that is connected only while
/// someone listens.
///
/// Native code keeps the queue: it hands Dart only the presses of the keys
/// (update ids) that current listeners want, or all of them while an
/// unfiltered listener exists. Other presses stay queued natively and the
/// background action handler runs for them, so nothing waits in memory here.
/// A press is taken when a listener that is not paused gets it: a paused
/// listener (such as an `await for` loop whose body runs) counts as not
/// listening until it resumes, so a press does not wait only in its buffer,
/// where it would be lost if it stopped. While another listener of the press
/// is not paused, a paused one gets it in its buffer too, as with any
/// broadcast stream.
class ObservedBroadcast<T> {
  /// Creates the stream.
  ObservedBroadcast({
    required this.keyOf,
    required this.attach,
    required this.setFilter,
    required this.detach,
    required this.requeue,
  });

  /// Key (update id) of an event.
  final String Function(T event) keyOf;

  /// Connects the native observer, which calls `add` for every event of
  /// `keys` (`null`: all).
  final void Function(void Function(T event) add, Set<String>? keys) attach;

  /// Tells native code which keys Dart takes (`null`: all).
  final void Function(Set<String>? keys) setFilter;

  /// Disconnects the native observer.
  final void Function() detach;

  /// Hands events back that reached Dart after their listener left.
  final void Function(List<T> events) requeue;

  final _listeners = <_Listener<T>>[];
  bool _attached = false;

  /// Events of [key] (all when `null`).
  Stream<T> stream([String? key]) => Stream<T>.multi((controller) {
    final listener = _Listener(controller, key);
    controller
      ..onPause = (() => _setPaused(listener, true))
      ..onResume = (() => _holding(() => _setPaused(listener, false)))
      ..onCancel = (() => _removeListener(listener));
    _holding(() => _addListener(listener));
  }, isBroadcast: true);

  /// The keys of the listeners that take presses now (`null`: all). Paused
  /// listeners take none.
  Set<String>? get _keys {
    final active = _listeners.where((l) => !l.paused);
    return active.any((l) => l.key == null)
        ? null
        : {for (final l in active) l.key!};
  }

  void _addListener(_Listener<T> listener) {
    _listeners.add(listener);
    if (!_attached) {
      _attached = true;
      attach(_deliver, _keys);
    } else {
      setFilter(_keys);
    }
  }

  void _setPaused(_Listener<T> listener, bool paused) {
    listener.paused = paused;
    if (_attached) setFilter(_keys);
  }

  void _removeListener(_Listener<T> listener) {
    _listeners.remove(listener);
    if (!_attached) return;
    if (_listeners.isEmpty) {
      _attached = false;
      detach();
    } else {
      setFilter(_keys);
    }
  }

  // A listener may cause another event while one is being delivered (an
  // awaited `first` resumes synchronously inside the delivery): that one is
  // delivered after it, in order.
  final _pending = <T>[];
  var _delivering = false;
  var _held = 0;

  /// Runs [work] (inside a listen or resume call) with deliveries held until
  /// it returned: a press handed to a subscription inside those calls would
  /// wait in its buffer, where it is lost if the subscription is cancelled
  /// (as `first` does after one).
  void _holding(void Function() work) {
    _held++;
    try {
      work();
    } finally {
      _held--;
    }
    if (_pending.isNotEmpty) scheduleMicrotask(_deliverPending);
  }

  void _deliver(T event) {
    _pending.add(event);
    if (_held == 0) _deliverPending();
  }

  void _deliverPending() {
    if (_delivering || _held > 0) return;
    _delivering = true;
    try {
      while (_pending.isNotEmpty) {
        _deliverNow(_pending.removeAt(0));
      }
    } finally {
      _delivering = false;
    }
  }

  void _deliverNow(T event) {
    final key = keyOf(event);
    final targets = _listeners
        .where((l) => l.key == null || l.key == key)
        .toList();
    if (targets.every((l) => l.paused)) {
      // Its listeners left or paused while the press was on its way.
      requeue([event]);
      return;
    }
    // Synchronous: delivered before a listener can cancel or pause, so none
    // is dropped in between.
    for (final l in targets) {
      // A listener may stop while an earlier one gets the press.
      if (_listeners.contains(l)) l.controller.addSync(event);
    }
  }
}

class _Listener<T> {
  _Listener(this.controller, this.key);

  final MultiStreamController<T> controller;
  final String? key;
  bool paused = false;
}
