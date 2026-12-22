#!/bin/sh
# resolve-url.sh <provider-output-file>
# Prints the preview URL for a provider whose URL changes on every deploy. deploy.sh calls it with
# the output of PREVIEW_DEPLOY_CMD. The URL is, in this order:
#   1. PREVIEW_FIXED_URL, for a shared staging host whose URL never changes;
#   2. the first line of the file named by PREVIEW_URL_FILE, when the provider writes one;
#   3. the last https:// URL in the provider's output.
# The workflow reads it from deploy.sh's stdout and puts it in $GITHUB_OUTPUT for later steps.
set -eu
[ $# -eq 1 ] || { echo "usage: resolve-url.sh <provider-output-file>" >&2; exit 2; }
if [ -n "${PREVIEW_FIXED_URL:-}" ]; then
	url=$PREVIEW_FIXED_URL
elif [ -n "${PREVIEW_URL_FILE:-}" ] && [ -s "$PREVIEW_URL_FILE" ]; then
	url=$(head -n 1 "$PREVIEW_URL_FILE")
else
	url=$(grep -Eo 'https://[^[:space:]"<>)]+' "$1" | tail -n 1 | sed 's/[.,;]*$//' || true)
fi
case $url in
https://*[[:space:]]* | '')
	echo "resolve-url.sh: no https:// preview URL in the provider's output, PREVIEW_URL_FILE or PREVIEW_FIXED_URL" >&2
	exit 1
	;;
https://*) ;;
*)
	echo "resolve-url.sh: the preview URL must start with https://, not $url" >&2
	exit 1
	;;
esac
# Preserve the browser's base path. Only the revision probe needs to trim a slash.
printf '%s\n' "$url"
