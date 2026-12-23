#!/bin/sh
# Run against an already running preview with the standalone Goal Runner.
set -eu
url=${1:?Pass the full preview URL, including the final slash or file name}
dir=$(cd "$(dirname "$0")" && pwd)
out=$(mktemp)
trap 'rm -f "$out"' EXIT
run_goal run "$dir/delivery.md" --url "$url" --non-interactive \
  --max-steps 10 --timeout 2m --verify-completion --debug > "$out" || {
  code=$?
  cat "$out"
  exit "$code"
}
cat "$out"
# A completed run alone does not establish that the message appeared.
jq -e --arg url "$url" '
  (.results | length) == 1 and
  (.results[0] |
    .status == "completed_unverified" and .url == $url and
    .browser_errors.count == 0 and
    .model_verification.verdict == "complete" and
    (.model_verification.evidence["page-text"].text // "" | contains("Pickup is free at the Market Street store.")))
' "$out" >/dev/null || { echo "Check the final page, pickup message and browser errors" >&2; exit 1; }
echo "The preview showed the pickup message with no browser errors."
