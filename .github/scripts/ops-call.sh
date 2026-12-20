#!/usr/bin/env bash
# POST to a Nexus ops endpoint from the ops-cron workflow.
# Usage: ops-call.sh <path>    (needs NEXUS_URL and NEXUS_ADMIN_API_KEY in the environment)
#
# Render's Cloudflare edge sometimes answers GitHub runner IPs with a bot challenge page
# ("Just a moment...", HTTP 429/403). Retrying from the same runner doesn't get past it, and the
# next scheduled run usually gets through. So a challenge is reported as a warning, not a failure.
# The SLA sweep catches up on whatever it missed the next time it runs.
# Any other error (bad key, 5xx after retries, timeout) still fails the job.
set -uo pipefail

path="$1"
body="$(mktemp)"

status="$(curl -sS -o "$body" -w '%{http_code}' --max-time 120 --retry 2 --retry-max-time 240 \
  -X POST -H "X-API-Key: $NEXUS_ADMIN_API_KEY" "$NEXUS_URL$path")"
rc=$?

if [ "$rc" -eq 0 ] && [ "${status:0:1}" = "2" ]; then
  cat "$body"; echo
  exit 0
fi

if { [ "$status" = "429" ] || [ "$status" = "403" ]; } && grep -qiE 'just a moment|cf-chl|challenge-platform' "$body"; then
  echo "::warning title=ops-cron skipped::$path got a Cloudflare bot challenge (HTTP $status) from the host's edge. Skipping this run; the next scheduled run will retry."
  exit 0
fi

echo "::error title=ops-cron failed::$path returned HTTP $status (curl exit $rc)"
head -c 2000 "$body"; echo
exit 1
