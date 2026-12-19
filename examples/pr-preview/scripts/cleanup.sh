#!/bin/sh
# cleanup.sh <revision>
# Tears the preview down. Safe to run twice and after a failed deploy.
#   PREVIEW_PROVIDER=local   removes the directory PREVIEW_OUT_DIR.
#   otherwise                runs PREVIEW_DESTROY_CMD with PREVIEW_REVISION set; the command
#                            must succeed when the preview is already gone.
set -eu
[ $# -eq 1 ] || { echo "usage: cleanup.sh <revision>" >&2; exit 2; }
rev=$1
if [ "${PREVIEW_PROVIDER:-}" = local ]; then
	case ${PREVIEW_OUT_DIR:-} in
	'' | / | .) echo "cleanup.sh: PREVIEW_OUT_DIR is not a preview directory" >&2; exit 2 ;;
	esac
	[ -e "$PREVIEW_OUT_DIR" ] || exit 0
    if [ -L "$PREVIEW_OUT_DIR" ] || [ ! -f "$PREVIEW_OUT_DIR/.preview-owner" ] ||
        [ "$(cat "$PREVIEW_OUT_DIR/.preview-owner")" != "$rev" ]; then
        echo "cleanup.sh: refusing to remove a directory outside this rehearsal" >&2
        exit 2
    fi
    rm -rf -- "$PREVIEW_OUT_DIR"
	echo "cleanup.sh: removed $PREVIEW_OUT_DIR" >&2
	exit 0
fi
if [ -z "${PREVIEW_DESTROY_CMD:-}" ]; then
	echo "cleanup.sh: PREVIEW_DESTROY_CMD is not set; nothing to tear down" >&2
	exit 0
fi
PREVIEW_REVISION=$rev sh -c "$PREVIEW_DESTROY_CMD"
echo "cleanup.sh: tore down the preview of $rev" >&2
