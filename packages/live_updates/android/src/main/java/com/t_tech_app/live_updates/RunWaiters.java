package com.t_tech_app.live_updates;

import java.util.ArrayList;
import java.util.List;
import java.util.Set;

/**
 * Callers (broadcast receivers) waiting for background runs, each with the id of its press and
 * the time (uptime ms) by which it must be finished.
 */
final class RunWaiters<T> {
  interface Finisher<T> {
    void finish(T waiter);
  }

  private final List<T> waiters = new ArrayList<>();
  private final List<String> presses = new ArrayList<>();
  private final List<Long> deadlines = new ArrayList<>();
  private final Finisher<T> finisher;

  RunWaiters(Finisher<T> finisher) {
    this.finisher = finisher;
  }

  /** Adds a waiter for the press {@code press}, to be finished by {@code deadline}. */
  void add(T waiter, String press, long deadline) {
    waiters.add(waiter);
    presses.add(press);
    deadlines.add(deadline);
  }

  /** Finishes the waiters whose presses are not in {@code keep} (they were taken). */
  void finishExcept(Set<String> keep) {
    for (int i = waiters.size() - 1; i >= 0; i--) {
      if (!keep.contains(presses.get(i))) finish(i);
    }
  }

  /** Finishes the waiters that must be finished by {@code time}. */
  void finishDueBy(long time) {
    for (int i = waiters.size() - 1; i >= 0; i--) {
      if (deadlines.get(i) <= time) finish(i);
    }
  }

  /** The earliest deadline of the waiters, or {@link Long#MAX_VALUE} when none waits. */
  long earliestDeadline() {
    long earliest = Long.MAX_VALUE;
    for (long d : deadlines) earliest = Math.min(earliest, d);
    return earliest;
  }

  /** Finishes every waiter. */
  void finishAll() {
    for (int i = waiters.size() - 1; i >= 0; i--) finish(i);
  }

  int size() {
    return waiters.size();
  }

  private void finish(int i) {
    T waiter = waiters.remove(i);
    presses.remove(i);
    deadlines.remove(i);
    finisher.finish(waiter);
  }
}
