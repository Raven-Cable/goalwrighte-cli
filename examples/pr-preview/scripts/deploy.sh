#!/bin/sh
# deploy.sh <revision> <out-dir>
# Renders the site with the revision into <out-dir>, publishes it and prints the preview URL on
# stdout. Everything else goes to stderr.
#
#   PREVIEW_PROVIDER=local   serves nothing itself: <out-dir> is a directory some web server
#                            already serves, and the URL is $PREVIEW_LOCAL_BASE_URL/<name of
#                            out-dir>. No credentials. Used by ci/test.sh and for a rehearsal.
#   otherwise                runs PREVIEW_DEPLOY_CMD with PREVIEW_REVISION and PREVIEW_OUT_DIR
#                            set, and reads the URL from what it prints (see resolve-url.sh).
#                            This is the one place to adapt to your host.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
[ $# -eq 2 ] || { echo "usage: deploy.sh <revision> <out-dir>" >&2; exit 2; }
rev=$1
out=$2
case $rev in
'' | *[!0-9A-Za-z._-]*)
	echo "deploy.sh: the revision may hold only letters, digits, . _ and -" >&2
	exit 2
	;;
esac

# Render: copy the site, then put the revision where the placeholder is.
mkdir -p "$out"
cp -R "$here/../site/." "$out/"
for f in index.html .well-known/goalwrighte-revision.txt; do
	sed "s/__REVISION__/$rev/g" "$here/../site/$f" > "$out/$f"
done
echo "deploy.sh: rendered revision $rev into $out" >&2

# Publish.
if [ "${PREVIEW_PROVIDER:-}" = local ]; then
	printf '%s/%s\n' "${PREVIEW_LOCAL_BASE_URL:-http://127.0.0.1:8080}" "$(basename "$out")"
	exit 0
fi
[ -n "${PREVIEW_DEPLOY_CMD:-}" ] || {
	echo "deploy.sh: set PREVIEW_DEPLOY_CMD to your provider's deploy command, or PREVIEW_PROVIDER=local" >&2
	exit 2
}
log=$(mktemp)
trap 'rm -f "$log"' EXIT
status=0
PREVIEW_REVISION=$rev PREVIEW_OUT_DIR=$out sh -c "$PREVIEW_DEPLOY_CMD" > "$log" || status=$?
[ "$status" -eq 0 ] || { echo "deploy.sh: PREVIEW_DEPLOY_CMD exited $status" >&2; exit "$status"; }
sh "$here/resolve-url.sh" "$log"
