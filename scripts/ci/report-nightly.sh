#!/usr/bin/env bash
set -euo pipefail

# Keeps one issue open while the nightly run of main is red, and closes it with the next green run.
# NEEDS is the `needs` context of the workflow as JSON.
: "${NEEDS:?}" "${RUN_URL:?}"
label=nightly-failure
title='Nightly run of main failed'

# Unchanged main: nothing ran, so there is nothing to say.
if jq -e '.changes.result == "success" and .changes.outputs.run == "false"' <<< "$NEEDS" > /dev/null; then
  echo "report-nightly: main has not changed since its last green run"
  exit 0
fi

# Everything but a success counts, so a skipped or cancelled job cannot pass for a green one.
failed="$(jq -r 'to_entries[] | select(.value.result != "success") | "- \(.key): \(.value.result)"' <<< "$NEEDS")"
open="$(gh issue list --label "$label" --state open --json number --jq '.[0].number // empty')"

if [ -z "$failed" ]; then
  if [ -n "$open" ]; then
    gh issue close "$open" --comment "Green again: $RUN_URL"
  fi
  echo "report-nightly: green"
  exit 0
fi

body="$(printf '%s\n\nRun: %s' "$failed" "$RUN_URL")"
if [ -n "$open" ]; then
  gh issue comment "$open" --body "$body"
else
  gh label create "$label" --color B60205 --description 'The nightly run of main is red' --force
  gh issue create --label "$label" --title "$title" --body "$body"
fi
