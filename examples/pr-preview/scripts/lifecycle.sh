#!/bin/sh
# lifecycle.sh <revision> <out-dir> <command> [args...]
# The whole lifecycle in one process: deploy, wait for the revision, run <command> with the
# preview URL in PREVIEW_START_URL, and clean up whether or not the command passed. Exits with the
# first failure's code. workflow.yml runs these as separate steps; use this to rehearse the
# lifecycle with PREVIEW_PROVIDER=local, or in the standalone Goal Runner job.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
[ $# -ge 3 ] || { echo "usage: lifecycle.sh <revision> <out-dir> <command> [args...]" >&2; exit 2; }
rev=$1
out=$2
shift 2
# Local cleanup owns only a fresh directory created for this invocation.
if [ "${PREVIEW_PROVIDER:-}" = local ]; then
    mkdir -- "$out" || exit 1
    printf '%s\n' "$rev" > "$out/.preview-owner"
fi
export PREVIEW_OUT_DIR=$out
status=0
if url=$(sh "$here/deploy.sh" "$rev" "$out"); then
	if sh "$here/wait-for-revision.sh" "$url" "$rev"; then
		PREVIEW_START_URL=$url "$@" || status=$?
	else
		status=$?
	fi
else
	status=$?
fi
sh "$here/cleanup.sh" "$rev" || [ "$status" -ne 0 ] || status=1
exit "$status"
