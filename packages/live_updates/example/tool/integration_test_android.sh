#!/usr/bin/env bash
# Runs the integration test on an Android device/emulator, granting the
# notification permission as soon as the test app is installed.
set -euo pipefail
cd "$(dirname "$0")/.."
DEVICE="${1:-}"
ADB="${ADB:-adb}"
PKG=com.t_tech_app.live_updates_example
# A launch that never reports the Dart VM service hangs flutter test
# forever. An attempt stops when the VM service is not found
# VM_SERVICE_SECONDS after a launch (a "Waiting for VM Service port" line
# without a "VM Service URL on device" line after it), and in any case after
# ATTEMPT_SECONDS. A stopped attempt is tried again (three attempts in all);
# a test failure is reported at once.
ATTEMPT_SECONDS="${ATTEMPT_SECONDS:-600}"
VM_SERVICE_SECONDS="${VM_SERVICE_SECONDS:-120}"
# Each attempt runs in its own process group where setsid exists (not on
# macOS), so that stopping it also ends the processes it started.
SETSID=""
command -v setsid > /dev/null && SETSID=setsid
pid=""
# Sends signal $1 to the running attempt.
signal() {
  if [ -n "$SETSID" ]; then kill -"$1" -- -"$pid"; else kill -"$1" "$pid"; fi 2> /dev/null || true
}
trap '[ -n "$pid" ] && signal TERM; exit 130' INT TERM
# Logs of failed attempts stay here (CI uploads them).
LOG_DIR="${LOG_DIR:-${RUNNER_TEMP:-/tmp}/android-logs}"
mkdir -p "$LOG_DIR"
grant() {
  for _ in $(seq 1 600); do
    if $ADB ${DEVICE:+-s "$DEVICE"} shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS 2>/dev/null; then
      return 0
    fi
    sleep 0.5
  done
}
# The line number of the last line of log $1 that contains $2, else 0.
last_line() {
  local n
  n="$(grep -n "$2" "$1" | tail -n 1 | cut -d: -f1)"
  echo "${n:-0}"
}
# Whether the last launch in log $1 still waits for its VM service.
waiting() {
  [ "$(last_line "$1" 'Waiting for VM Service port')" -gt \
    "$(last_line "$1" 'VM Service URL on device')" ]
}
# One attempt: 0 when the test passes, 124 when the attempt was stopped,
# else the status of the failed test.
run() {
  local log="$LOG_DIR/android-integration-attempt-$1.log" status=0 waited=0 stopped=0
  $SETSID perl -e 'alarm shift; exec @ARGV' "$ATTEMPT_SECONDS" \
    flutter test integration_test -v ${DEVICE:+-d "$DEVICE"} > "$log" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    sleep 5
    if waiting "$log"; then
      waited=$((waited + 5))
      if [ "$waited" -ge "$VM_SERVICE_SECONDS" ]; then
        echo "No VM service $VM_SERVICE_SECONDS seconds after the launch; stopping attempt $1."
        stopped=1
        signal TERM
        # flutter cleans up on SIGTERM; give it 15 seconds, as the cleanup
        # can wait on the same hung connection.
        for _ in 1 2 3; do kill -0 "$pid" 2>/dev/null && sleep 5; done
        signal KILL
        break
      fi
    else
      waited=0
    fi
  done
  wait "$pid" || status=$?
  # flutter exits with 0 on SIGTERM, and with 142 when the alarm ends it.
  if [ "$stopped" -eq 1 ] || [ "$status" -eq 142 ]; then
    status=124
    signal KILL
  fi
  if [ "$status" -ne 0 ] && [ "$status" -ne 124 ]; then
    # The verbose log ends with teardown traces: show the failures first.
    echo "Failures:"
    grep -E 'EXCEPTION CAUGHT|Expected:|Actual:|\[E\]|Some tests failed|Test failed' "$log" \
      | head -n 200 || true
  fi
  tail -n 60 "$log"
  echo "Attempt $1 exited with $status"
  if [ "$status" -eq 0 ]; then rm -f "$log"; fi
  return "$status"
}
for attempt in 1 2 3; do
  grant &
  GRANTER=$!
  status=0
  run "$attempt" || status=$?
  kill "$GRANTER" 2>/dev/null || true
  [ "$status" -eq 0 ] && exit 0
  [ "$status" -ne 124 ] && exit "$status"
  [ "$attempt" -lt 3 ] && echo "::warning::Attempt $attempt was stopped; retrying."
  $ADB ${DEVICE:+-s "$DEVICE"} uninstall "$PKG" >/dev/null 2>&1 || true
done
echo "All three attempts were stopped (no VM service, or out of time)."
exit 1
