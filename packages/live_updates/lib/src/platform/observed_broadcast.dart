import 'dart:async';

/// Button presses from a native observer that is connected only while
/// someone listens.
///
/// Native code keeps the queue: it hands Dart only the presses of the keys
/// (update ids) that current listeners take, or all of them while an
/// unfiltered listener takes presses. Presses that no listener wants stay
/// queued natively and the background action handler runs them, so nothing
/// waits in memory here. A press is taken when a listener that is not paused
/// gets it. A paused listener (such as an `await for` loop whose body runs)
/// holds its presses: they wait in the native queue, not in its buffer
/// (where they would be lost if it stopped), and not for the background
/// handler, until it resumes or stops. While another listener of the press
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
  /// `keys` (`null`: all) and keeps the events of `held` (`null`: all)
  /// queued, also from the background handler.
  final void Function(
    void Function(T event) add,
    Set<String>? keys,
    Set<String>? held,
  )
  attach;

  /// Tells native code which keys Dart takes (`null`: all) and which it
  /// holds (`null`: all), keeping their events queued for it.
  final void Function(Set<String>? keys, Set<String>? held) setFilter;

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
  Set<String>? get _keys => _keysOf(_listeners.where((l) => !l.paused));

  /// The keys of the paused listeners (`null`: all): their presses wait
  /// natively until they resume or stop.
  Set<String>? get _heldKeys => _keysOf(_listeners.where((l) => l.paused));

  static Set<String>? _keysOf(Iterable<_Listener<Object?>> listeners) =>
      listeners.any((l) => l.key == null)
      ? null
      : {for (final l in listeners) l.key!};

  void _addListener(_Listener<T> listener) {
    _listeners.add(listener);
    if (!_attached) {
      _attached = true;
      attach(_deliver, _keys, _heldKeys);
    } else {
      setFilter(_keys, _heldKeys);
    }
  }

  void _setPaused(_Listener<T> listener, bool paused) {
    listener.paused = paused;
    if (_attached) setFilter(_keys, _heldKeys);
  }

  void _removeListener(_Listener<T> listener) {
    _listeners.remove(listener);
    if (!_attached) return;
    if (_listeners.isEmpty) {
      _attached = false;
      detach();
    } else {
      setFilter(_keys, _heldKeys);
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
      // Its listeners left or paused while the press was on its way: it
      // waits natively (held for a paused one).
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
