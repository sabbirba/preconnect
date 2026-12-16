#!/usr/bin/env bash
set -euo pipefail

for _ in {1..200}; do
  results="$(gh api "repos/${GITHUB_REPOSITORY}/actions/runs/${GITHUB_RUN_ID}/jobs?filter=latest&per_page=100" \
    --jq '.jobs[] | select(.name | startswith("Checks / ")) | .conclusion // "pending"' || true)"
  if grep -qvE '^(success|pending)$' <<<"${results:-pending}"; then
    echo "Checks did not pass, so nothing is uploaded to the stores." >&2
    exit 1
  fi
  if [[ "$(grep -c '^success$' <<<"${results}")" -ge 2 ]] && ! grep -q '^pending$' <<<"${results}"; then
    echo "Checks passed."
    exit 0
  fi
  sleep 10
done

echo "Checks did not finish in time, so nothing is uploaded to the stores." >&2
exit 1
