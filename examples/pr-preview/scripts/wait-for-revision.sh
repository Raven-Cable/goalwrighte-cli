#!/bin/sh
# wait-for-revision.sh <url> <revision> [timeout-seconds]
# Polls <url>/.well-known/goalwrighte-revision.txt until its body is the revision, so the Goal
# never runs against a stale build or a CDN's cached copy. Exits 1 when the timeout passes.
# The URL must be https. For a test on this machine, ALLOW_HTTP_LOCALHOST=1 also allows http
# when the host is exactly 127.0.0.1 or localhost. WAIT_INTERVAL (default 5) is the seconds
# between polls.
set -eu
[ $# -ge 2 ] && [ $# -le 3 ] || { echo "usage: wait-for-revision.sh <url> <revision> [timeout-seconds]" >&2; exit 2; }
url=${1%/}
rev=$2
timeout=${3:-120}
interval=${WAIT_INTERVAL:-5}

hostport=${url#*://}
hostport=${hostport%%[/?#]*}
host=${hostport%%:*}
case $url in
*[[:space:]]* | *@*)
	echo "wait-for-revision.sh: refusing a URL with whitespace or userinfo" >&2
	exit 2
	;;
https://*) ;;
http://*)
	if [ "${ALLOW_HTTP_LOCALHOST:-}" = 1 ] && { [ "$host" = 127.0.0.1 ] || [ "$host" = localhost ]; }; then
		:
	else
		echo "wait-for-revision.sh: the URL must be https (http only for 127.0.0.1 or localhost with ALLOW_HTTP_LOCALHOST=1)" >&2
		exit 2
	fi
	;;
*)
	echo "wait-for-revision.sh: the URL must be https" >&2
	exit 2
	;;
esac

elapsed=0
while :; do
	# The query string and no-cache header ask a CDN for the current file.
	body=$(curl -fsS --max-time 10 -H 'Cache-Control: no-cache' "$url/.well-known/goalwrighte-revision.txt?revision=$rev" 2>/dev/null | tr -d '\r' || true)
	if [ "$body" = "$rev" ]; then
		echo "wait-for-revision.sh: $url serves revision $rev" >&2
		exit 0
	fi
	[ "$elapsed" -lt "$timeout" ] || break
	step=$interval
	[ $((elapsed + step)) -le "$timeout" ] || step=$((timeout - elapsed))
	sleep "$step"
	elapsed=$((elapsed + step))
done
echo "wait-for-revision.sh: $url still serves '${body:-nothing}', not $rev, after ${timeout}s" >&2
exit 1
