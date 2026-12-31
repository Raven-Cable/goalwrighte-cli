#!/usr/bin/env bash
# Run the sample's actual shell steps against a fake HTTPS host. No tokens or network.
# Bash and awk alone: ci/ is published as a repository of its own, with no Go there.
set -euo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

# Writes the block YAML used by these two files as "dotted.path<TAB>value" lines.
# List items are numbered from 0. Each line of a scalar after folding gets its own entry.
flatten() {
	awk '
	function path(   i, p) { for (i = 1; i <= depth; i++) p = p (i > 1 ? "." : "") key[i]; return p }
	function push(ind, name) { while (depth && at[depth] >= ind) depth--; at[++depth] = ind; key[depth] = name }
	function flush() { if (pending != "") print where "\t" pending; pending = "" }
	{
		if (block) {
			if ($0 ~ /^ *$/) { blank++; next }
			match($0, /^ */)
			if (RLENGTH > parent) {
				if (!margin) margin = RLENGTH
				line = substr($0, margin + 1)
				# Only adjacent, normally indented lines fold. A blank replaces the space with a newline.
				fold = style == ">" && line !~ /^[ \t]/
				if (fold && pending != "") {
					if (!blank) { pending = pending " " line; next }
					blank--
				}
				flush()
				for (; blank > 0; blank--) print where "\t"
				if (fold) pending = line
				else print where "\t" line
				next
			}
			flush()
			block = 0
		}
		if ($0 ~ /^ *(#|$)/) next
		match($0, /^ */); ind = RLENGTH; s = substr($0, ind + 1)
		if (s ~ /^- /) {
			while (depth && at[depth] >= ind) depth--
			push(ind, count[path()]++ + 0)
			s = substr(s, 3); ind += 2
		}
		if (s !~ /^[A-Za-z0-9_.-]+:( |$)/) { print "cannot read line " NR ": " $0 > "/dev/stderr"; exit 1 }
		colon = index(s, ":")
		push(ind, substr(s, 1, colon - 1))
		value = substr(s, colon + 1); sub(/^ +/, "", value)
		if (value ~ /^[|>][-+]?( +#.*)?$/) {
			style = substr(value, 1, 1)
			block = 1; parent = ind; margin = 0; blank = 0; where = path(); next
		}
		quote = substr(value, 1, 1)
		if (quote == "\"" || quote == "\047") {
			value = substr(value, 2); value = substr(value, 1, index(value, quote) - 1)
		} else {
			if (value ~ /^#/) value = ""
			sub(/ +#.*$/, "", value)
		}
		print path() "\t" value
	}
	END { flush() }' "$1"
}

# A folded command joins adjacent lines but keeps paragraph and indentation breaks.
folded=$(flatten - <<'YAML'
run: >-
  echo
  first

  echo second
    echo indented
  echo last
YAML
)
[[ $folded == $'run\techo first\nrun\techo second\nrun\t  echo indented\nrun\techo last' ]] || fail "wrong folded run script"

grep -qF '(examples/preview/README.md)' README.md || fail "missing preview guide link"
cd examples/preview

links=$(grep -oE '\]\([^)]+\)' README.md | sed 's/^](//; s/)$//')
while IFS= read -r link; do
	case $link in '' | https://*) continue ;; esac
	file=${link%%#*}
	page=${file:-README.md}
	[ -f "$page" ] || fail "missing guide link $link"
	case $link in *'#'*) ;; *) continue ;; esac
	headings=$(sed -n 's/^##* //p' "$page" | tr 'A-Z' 'a-z' | sed 's/[^a-z0-9 -]//g; s/ /-/g')
	grep -qxF -- "${link#*#}" <<<"$headings" || fail "missing guide link $link"
done <<<"$links"

message='Pickup is free at the Market Street store.'
grep -qF "$message" delivery.feature || fail "missing pickup scenario"
grep -qF "$message" public/index.html || fail "sample page missing message"

flatten preview.yml >"$tmp/workflow"
flatten ../../action.yml >"$tmp/action"
# The value at a path; a block scalar's lines.
get() { awk -v want="$1" '{ t = index($0, "\t") } substr($0, 1, t - 1) == want { print substr($0, t + 1) }' "$tmp/workflow"; }
is() { [ "$(get "$1")" = "$2" ] || fail "$3"; }

is on pull_request "wrong event"
job=jobs.preview
is $job.environment preview "missing preview environment"
head='${{ github.event.pull_request.head.sha }}'
url=$(get $job.env.PREVIEW_URL)
[[ $url == *"$head"* && $url == *'${{ github.run_id }}'* ]] || fail "preview must be unique to the revision and run"
is $job.steps.1.with.ref "$head" "checkout must use the PR head"

count=$(awk -F'[.\t]' '$1 == "jobs" && $2 == "preview" && $3 == "steps" && $4 ~ /^[0-9]+$/ && !seen[$4]++ { n++ } END { print n + 0 }' "$tmp/workflow")
[ "$count" -ge 4 ] || fail "expected the guard, checkout, deploy, check and cleanup steps"
deploy=$job.steps.$((count - 3))
check=$job.steps.$((count - 2))
cleanup=$job.steps.$((count - 1))

# Check the intended destinations and catch additional references at any scope.
for step in "$deploy" "$cleanup"; do
	is "$step.env.PREVIEW_TOKEN" '${{ secrets.PREVIEW_TOKEN }}' "missing preview token"
done
is "$check.with.api-token" '${{ secrets.GOALWRIGHTE_API_TOKEN }}' "missing CI token"
refs=$(grep -oiE 'secrets\.[A-Za-z0-9_]+' "$tmp/workflow" | sed 's/^[^.]*\.//' | sort | tr '\n' ' ')
[ "$refs" = 'GOALWRIGHTE_API_TOKEN PREVIEW_TOKEN PREVIEW_TOKEN ' ] || fail "unexpected secret use: $refs"
inputs=$(awk -F'[.\t]' '$1 == "inputs" { print $2 }' "$tmp/action" | sort -u)
[ -n "$inputs" ] || fail "action.yml has no inputs"
keys=$(awk -v prefix="$check.with." '{ t = index($0, "\t") } index($0, prefix) == 1 { print substr($0, length(prefix) + 1, t - length(prefix) - 1) }' "$tmp/workflow")
while IFS= read -r key; do
	grep -qxF -- "$key" <<<"$inputs" || fail "unknown action input $key"
done <<<"$keys"
is "$check.with.start-url" '${{ env.PREVIEW_URL }}' "wrong URL"
is "$cleanup.if" "always() && steps.deploy.outputs.upload == 'started'" "cleanup must run even on failure"
case $(get "$check.continue-on-error") in
'' | false | False | FALSE | null | '~' | no | off) ;;
*) fail "test must gate the job" ;;
esac

guard_script=$(get $job.steps.0.run)
deploy_script=$(get "$deploy.run")
cleanup_script=$(get "$cleanup.run")
[ -n "$guard_script" ] && [ -n "$deploy_script" ] && [ -n "$cleanup_script" ] || fail "a step has no run script"

for case in 'true preview.example.org pass' 'false preview.example.org fail' 'true bad.example.org/path fail'; do
	read -r same host expected <<<"$case"
	result=pass
	SAME_REPO=$same HOST=$host bash -euo pipefail -c "$guard_script" >/dev/null || result=fail
	[ "$result" = "$expected" ] || fail "wrong guard result for $same, $host"
done

cp -R public "$tmp"
(
	cd "$tmp"
	git init -q
	git add public/index.html
	git -c user.name=Test -c user.email=test@example.org -c commit.gpgSign=false commit -qm "PR head"
)
cat >"$tmp/curl" <<'SH'
#!/bin/sh
set -eu
[ "$1" = "$PREVIEW_URL" ]
args="$*"
case "$args" in
  *--upload-file*|*DELETE*)
    auth=no
    upload=
    while [ "$#" -ge 2 ]; do
      if [ "$1" = -H ] && [ "$2" = "Authorization: Bearer test-only" ]; then auth=yes; fi
      if [ "$1" = --upload-file ]; then upload=$2; fi
      shift
    done
    [ "$auth" = yes ] ;;
esac
case "$args" in
  *--upload-file*) echo PUT >>"$RUNNER_TEMP/log"
    [ "$upload" = "$RUNNER_TEMP/page.html" ]
    cmp "$upload" public/index.html
    echo "${PUT_STATUS:-201}" ;;
  *DELETE*) echo DELETE >>"$RUNNER_TEMP/log"; echo "${DELETE_STATUS:-204}" ;;
  *) echo GET >>"$RUNNER_TEMP/log"
    case "$*" in *test-only*) exit 1;; esac
    if [ "$STALE" = yes ]; then echo stale; else cat public/index.html; fi > "$RUNNER_TEMP/live.html"
    echo "${GET_STATUS:-200}" ;;
esac
SH
printf '#!/bin/sh\nexit 0\n' >"$tmp/sleep"
chmod +x "$tmp/curl" "$tmp/sleep"
unset PUT_STATUS GET_STATUS DELETE_STATUS STALE

# Runs a step's script as the runner would, with any VAR=value that follows it.
step() {
	local script=$1
	shift
	(cd "$tmp" && env PATH="$tmp:$PATH" RUNNER_TEMP="$tmp" GITHUB_OUTPUT="$tmp/output" PREVIEW_TOKEN=test-only \
		PREVIEW_URL=https://staging.example.org/previews/42-abc.html "$@" bash -euo pipefail -c "$script")
}

if step "$deploy_script" PUT_STATUS=403 STALE=no >/dev/null; then fail "rejected upload passed"; fi
[ "$(cat "$tmp/log")" = PUT ] && [ "$(cat "$tmp/output")" = upload=started ] || fail "unexpected upload failure"
step "$cleanup_script" DELETE_STATUS=404 >/dev/null || fail "wrong cleanup result for 404"
if step "$cleanup_script" DELETE_STATUS=503 >/dev/null; then fail "wrong cleanup result for 503"; fi

for case in 'no 200 pass' 'yes 200 fail' 'no 503 fail'; do
	read -r stale status expected <<<"$case"
	: >"$tmp/log"
	: >"$tmp/output"
	result=pass
	step "$deploy_script" STALE="$stale" GET_STATUS="$status" >/dev/null 2>"$tmp/err" || result=fail
	[ "$result" = "$expected" ] || fail "readiness result for stale=$stale status=$status"
	[ "$(cat "$tmp/output")" = upload=started ] || fail "cleanup not armed"
	[ "$result" = pass ] || grep -qF 'did not serve' "$tmp/err" || fail "unexpected failure: $(cat "$tmp/err")"
	step "$cleanup_script" >/dev/null || fail "cleanup failed"
	log=$(tr '\n' ' ' <"$tmp/log")
	lifecycle='^PUT (GET )+DELETE $'
	[[ $log =~ $lifecycle ]] || fail "wrong preview lifecycle: $log"
done
echo "ok: preview workflow checks the deployed bytes and removes the preview"
