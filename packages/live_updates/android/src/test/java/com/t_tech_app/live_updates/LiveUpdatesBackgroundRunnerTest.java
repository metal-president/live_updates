package com.t_tech_app.live_updates;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.junit.runner.RunWith;
import org.robolectric.RobolectricTestRunner;
import org.robolectric.annotation.Config;

/** When a background run that stopped starts again. */
@RunWith(RobolectricTestRunner.class)
@Config(sdk = 36)
public class LiveUpdatesBackgroundRunnerTest {
  private static boolean again(
      boolean finished, boolean timedOut, boolean queued, boolean untaken) {
    return LiveUpdatesBackgroundRunner.runsAgain(0, finished, timedOut, queued, untaken);
  }

  @Test
  public void aFinishedRunStartsAgainForPressesStillQueued() {
    assertTrue(again(true, false, true, false));
    assertFalse(again(true, false, false, false));
  }

  @Test
  public void aTimedOutRunStartsAgainOnlyForPressesNoRunTook() {
    assertTrue(again(false, true, true, true));
    // The one it did not finish would likely time out again at once, and
    // nothing would keep the app running for it.
    assertFalse(again(false, true, true, false));
  }

  @Test
  public void anEngineThatDidNotStartDoesNotStartAgain() {
    assertFalse(again(false, false, true, true));
  }

  @Test
  public void runsStartAgainAtMostThreeTimesInARow() {
    assertTrue(LiveUpdatesBackgroundRunner.runsAgain(2, true, false, true, true));
    assertFalse(LiveUpdatesBackgroundRunner.runsAgain(3, true, false, true, true));
  }
}
