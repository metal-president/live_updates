#!/usr/bin/env bash
# Fails unless every gem in the given lock files has a SHA-256 checksum:
# bundle install checks a gem only against a checksum in the lock file.
set -euo pipefail
status=0
for lock in "$@"; do
  missing=$(awk '
    /^GEM$/ { section = "gem"; next }
    /^CHECKSUMS$/ { section = "sums"; next }
    /^$/ { section = "" }
    section == "gem" && /^    [^ ]/ {
      sub(/^ +/, ""); specs[$0] = 1; count++
    }
    section == "sums" && / sha256=[0-9a-f]+$/ {
      sub(/^ +/, ""); sub(/ sha256=.*/, ""); sums[$0] = 1
    }
    END {
      if (count == 0) print "(no gems found)"
      for (spec in specs) if (!(spec in sums)) print spec
    }
  ' "$lock")
  if [ -n "$missing" ]; then
    echo "::error::$lock has no checksum for: $(echo "$missing" | paste -sd ',' - | sed 's/,/, /g')"
    status=1
  fi
done
exit "$status"
