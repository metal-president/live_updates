package com.t_tech_app.live_updates;

import static org.junit.Assert.assertEquals;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import org.junit.Test;

public class RunWaitersTest {
  private final List<String> finished = new ArrayList<>();
  private final RunWaiters<String> waiters = new RunWaiters<>(finished::add);

  @Test
  public void aRestartKeepsOnlyTheReceiversOfPressesNeverTaken() {
    // Both pressed before the run took one: the handler timed out on A.
    waiters.add("receiver a", "a", 9_000);
    waiters.add("receiver b", "b", 9_500);
    waiters.finishExcept(new HashSet<>(Arrays.asList("b")));
    assertEquals(Arrays.asList("receiver a"), finished);
    assertEquals(1, waiters.size());
    // The new run took B.
    waiters.finishExcept(Collections.emptySet());
    assertEquals(Arrays.asList("receiver a", "receiver b"), finished);
    assertEquals(0, waiters.size());
  }

  @Test
  public void aRunEndsBeforeTheEarliestReceiverRunsOutOfTime() {
    assertEquals(Long.MAX_VALUE, waiters.earliestDeadline());
    waiters.add("late", "l", 12_000);
    waiters.add("early", "e", 10_000);
    assertEquals(10_000, waiters.earliestDeadline());
    // Too little time left for a run: finished now.
    waiters.finishDueBy(10_000);
    assertEquals(Arrays.asList("early"), finished);
    assertEquals(12_000, waiters.earliestDeadline());
  }

  @Test
  public void aTimeoutWithoutARestartFinishesEveryone() {
    waiters.add("a", "a", 1);
    waiters.add("b", "b", 5);
    waiters.finishAll();
    assertEquals(2, finished.size());
    assertEquals(0, waiters.size());
  }
}
