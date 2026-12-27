#!/bin/sh
# Run the installer against a local release fixture, then check the CI wrappers.
set -eu
here=$(cd "$(dirname "$0")" && pwd)
tmp=$(mktemp -d)
srv=
trap '[ -z "$srv" ] || { kill "$srv"; wait "$srv" || true; } 2>/dev/null; rm -rf "$tmp"' EXIT

release=$tmp/releases/v0.0.1
mkdir -p "$release" "$tmp/empty"
for target in linux_amd64 linux_arm64 darwin_amd64 darwin_arm64; do
	printf '#!/bin/sh\necho v0.0.1\n' > "$release/goalwrighte_$target"
done
sums() {
	if command -v sha256sum >/dev/null; then sha256sum "$@"; else shasum -a 256 "$@"; fi
}
(cd "$release" && sums goalwrighte_* > checksums.txt)
cp -R "$release" "$tmp/valid"

# The README asks for curl and sha256sum or shasum only, so install(1) is not there to use.
mkdir "$tmp/without"
printf '#!/bin/sh\necho "install: not found" >&2\nexit 127\n' > "$tmp/without/install"
chmod +x "$tmp/without/install"

install_release() {
	PATH="$tmp/without:$PATH" GOALWRIGHTE_RELEASES="file://$tmp/releases" GOALWRIGHTE_VERSION=$1 GOALWRIGHTE_BIN_DIR=$2 sh "$here/install.sh"
}
version() {
	(cd "$tmp/empty" && "$1/goalwrighte" version)
}
refused() {
	if install_release "$1" "$tmp/bin" 2>"$tmp/err"; then
		echo "FAIL: $2 was installed" >&2
		exit 1
	fi
	grep -F "$3" "$tmp/err"
	cmp "$tmp/working" "$tmp/bin/goalwrighte"
	[ "$(version "$tmp/bin")" = v0.0.1 ]
	[ "$(ls -A "$tmp/bin")" = goalwrighte ]
	echo "ok: $2 is refused and the existing install still runs"
}
reset_fixture() {
	cp "$tmp/valid/"* "$release/"
}

install_release v0.0.1 "$tmp/bin"
[ "$(version "$tmp/bin")" = v0.0.1 ]
cp "$tmp/bin/goalwrighte" "$tmp/working"
echo "ok: the pinned release runs from an empty folder"

refused latest 'the version "latest"' 'must be a release tag'
refused '' 'an empty version' 'must be a release tag'
refused v0.0.2 'a release that does not exist' 'could not download'
refused v0.0.1/../v0.0.1 'a version that holds a path' 'must be a release tag'

rm "$release"/goalwrighte_*
refused v0.0.1 'an absent binary' 'could not download'
reset_fixture
rm "$release/checksums.txt"
refused v0.0.1 'an absent checksum file' 'could not download'
: > "$release/checksums.txt"
refused v0.0.1 'an absent checksum entry' 'exactly once with a valid SHA-256'
sed 's/^[^ ]*/invalid/' "$tmp/valid/checksums.txt" > "$release/checksums.txt"
refused v0.0.1 'a malformed checksum entry' 'exactly once with a valid SHA-256'
cat "$tmp/valid/checksums.txt" "$tmp/valid/checksums.txt" > "$release/checksums.txt"
refused v0.0.1 'a duplicate checksum entry' 'exactly once with a valid SHA-256'
reset_fixture
for bin in "$release"/goalwrighte_*; do printf '# changed\n' >> "$bin"; done
refused v0.0.1 'a binary that does not match its checksum' 'nothing was installed'

# GitHub Marketplace lists the action from action.yml: a name, a short description and
# branding with a color it accepts (#358).
action=$here/action.yml
grep -q '^name: ..*' "$action" || { echo "FAIL: action.yml has no name" >&2; exit 1; }
desc=$(sed -n 's/^description: //p' "$action")
[ -n "$desc" ] && [ ${#desc} -le 125 ] || { echo "FAIL: action.yml's description is empty or over 125 characters" >&2; exit 1; }
grep -q '^branding:' "$action" && grep -q '^  icon: ..*' "$action" &&
	grep -Eq '^  color: (white|black|yellow|blue|green|orange|red|purple|gray-dark)$' "$action" ||
	{ echo "FAIL: action.yml has no Marketplace branding" >&2; exit 1; }
echo "ok: action.yml has a name, a short description and branding"

# An input expanded into a run: script would run as shell, so every input reaches the script
# through env:.
# The same goes for a pull request's title, body and branch name, which its author chooses.
for f in "$action" "$here"/.github/workflows/*.yml "$here"/examples/pr-preview/*.yml; do
	[ -f "$f" ] || { echo "FAIL: the example file ${f#"$here"/} is missing" >&2; exit 1; }
	awk '/^ *(- *)?run: /{ind = index($0, "run:"); inrun = 1; if (/\$\{\{ *(inputs[.[]|github\.event\.pull_request\.(title|body|head\.ref))/) bad = 1; next}
		inrun && NF && match($0, /^ */) && RLENGTH < ind {inrun = 0}
		inrun && /\$\{\{ *(inputs[.[]|github\.event\.pull_request\.(title|body|head\.ref))/ {bad = 1}
		END {exit bad}' "$f" || { echo "FAIL: a run: script in $f expands an input or a pull request field" >&2; exit 1; }
done
for input in $(sed -n '/^inputs:/,/^outputs:/s/^  \([a-z-]*\):$/\1/p' "$action"); do
	grep -q "^        [A-Z_]*: \${{ inputs\.$input }}$" "$action" ||
		{ echo "FAIL: the input $input does not reach the script through env:" >&2; exit 1; }
done
echo "ok: every input reaches the action's script through env: and none is expanded in a run: script"

# These triggers run a workflow with secrets on code or events from outside the repository.
if grep -rqE --exclude=test.sh 'deployment_status|pull_request_target' "$here"; then
	echo "FAIL: ci/ names deployment_status or pull_request_target" >&2
	exit 1
fi
if grep -rE --exclude=test.sh 'uses:.*(Nemesisesq|Raven-Cable)/goalwrighte-cli@' "$here" |
	grep -vE 'goalwrighte-cli@([[:xdigit:]]{40}|<commit SHA of the v[0-9]+\.[0-9]+\.[0-9]+ tag>)([[:space:]]|$)'; then
	echo "FAIL: ci/ must pin the action by a 40-hex commit SHA" >&2
	exit 1
fi
echo "ok: ci/ uses neither trigger and pins the action by commit SHA"

# RWX caches a task by default, and a cache hit satisfies after:, so every RWX task in the
# README that deploys sets cache: false: a cached deploy would let Goalwrighte check without
# deploying.
awk '/^  - key: |^```/{if (deploy && !nocache) bad = 1; deploy = 0; nocache = 0}
	/^    run: \.\/deploy\.sh$/ {deploy = 1}
	/^    cache: false$/ {nocache = 1}
	END {exit bad}' "$here/README.md" || { echo "FAIL: an RWX deploy task in README.md does not set cache: false" >&2; exit 1; }
echo "ok: every RWX deploy task in README.md sets cache: false"

ruby "$here/test-preview.rb"

# examples/pr-preview/ is the copyable recipe for "On every pull request" that deploys the pull
# request's code to the team's own HTTPS origin first. Everything below runs on 127.0.0.1 with
# stand-ins for the deploy provider, the Goalwrighte CLI and Goal Runner: no credentials, no
# deployment, no model spend.
ex=$here/examples/pr-preview
for f in README.md workflow.yml site/index.html site/.well-known/goalwrighte-revision.txt \
	goals/preview-smoke.feature goals/preview-smoke.md scripts/deploy.sh scripts/wait-for-revision.sh \
	scripts/cleanup.sh scripts/resolve-url.sh scripts/lifecycle.sh; do
	[ -f "$ex/$f" ] || { echo "FAIL: the example file examples/pr-preview/$f is missing" >&2; exit 1; }
done
for f in "$ex"/scripts/*.sh; do
	sh -n "$f" || { echo "FAIL: ${f#"$here"/} does not parse" >&2; exit 1; }
done
echo "ok: examples/pr-preview/ has every file and its scripts parse"

unset ALLOW_HTTP_LOCALHOST PREVIEW_PROVIDER PREVIEW_DEPLOY_CMD PREVIEW_DESTROY_CMD PREVIEW_OUT_DIR
www=$tmp/www
mkdir -p "$www"
if command -v python3 >/dev/null; then
	port=$(python3 -c 'import socket; s = socket.socket(); s.bind(("127.0.0.1", 0)); print(s.getsockname()[1])')
	python3 -m http.server "$port" --bind 127.0.0.1 --directory "$www" >/dev/null 2>&1 &
elif command -v busybox >/dev/null; then
	port=$((20000 + $$ % 20000))
	busybox httpd -f -p "127.0.0.1:$port" -h "$www" >/dev/null 2>&1 &
else
	echo "FAIL: ci/test.sh needs python3 or busybox for a local HTTP server" >&2
	exit 1
fi
srv=$!
base=http://127.0.0.1:$port
i=0
until curl -s -o /dev/null "$base/"; do
	i=$((i + 1))
	[ "$i" -lt 10 ] || { echo "FAIL: the local HTTP server did not start" >&2; exit 1; }
	sleep 1
done

shaA=1111111111111111111111111111111111111111
shaB=2222222222222222222222222222222222222222
url=$(PREVIEW_PROVIDER=local PREVIEW_LOCAL_BASE_URL=$base sh "$ex/scripts/deploy.sh" "$shaA" "$www/pr-a")
[ "$url" = "$base/pr-a" ] || { echo "FAIL: deploy.sh printed: $url" >&2; exit 1; }
grep -q "Revision: $shaA" "$www/pr-a/index.html" || { echo "FAIL: the deployed page does not show the revision" >&2; exit 1; }
[ "$(cat "$www/pr-a/.well-known/goalwrighte-revision.txt")" = "$shaA" ] ||
	{ echo "FAIL: the revision file does not hold the revision" >&2; exit 1; }
! grep -rq __REVISION__ "$www/pr-a" || { echo "FAIL: a placeholder is left in the deployed site" >&2; exit 1; }
echo "ok: deploy.sh renders the revision into the page and the revision file and prints $url"

ALLOW_HTTP_LOCALHOST=1 WAIT_INTERVAL=1 sh "$ex/scripts/wait-for-revision.sh" "$url" "$shaA" 10 >/dev/null ||
	{ echo "FAIL: wait-for-revision.sh did not accept the served revision" >&2; exit 1; }
if ALLOW_HTTP_LOCALHOST=1 WAIT_INTERVAL=1 sh "$ex/scripts/wait-for-revision.sh" "$url" "$shaB" 2 >/dev/null 2>&1; then
	echo "FAIL: wait-for-revision.sh accepted a stale build" >&2
	exit 1
fi
echo "ok: wait-for-revision.sh waits for the right build and times out on a stale one"
for u in "$url" http://example.test/x http://127.0.0.1.example.test/x "http://127.0.0.1@example.test/x"; do
	if sh "$ex/scripts/wait-for-revision.sh" "$u" "$shaA" 2 >/dev/null 2>"$tmp/err"; then
		echo "FAIL: wait-for-revision.sh accepted $u without ALLOW_HTTP_LOCALHOST" >&2
		exit 1
	fi
done
for u in http://example.test/x http://127.0.0.1.example.test/x "http://127.0.0.1@example.test/x" ftp://127.0.0.1/x; do
	if ALLOW_HTTP_LOCALHOST=1 sh "$ex/scripts/wait-for-revision.sh" "$u" "$shaA" 2 >/dev/null 2>&1; then
		echo "FAIL: wait-for-revision.sh accepted $u" >&2
		exit 1
	fi
done
echo "ok: wait-for-revision.sh refuses a URL that is not https, unless ALLOW_HTTP_LOCALHOST=1 and the host is 127.0.0.1 or localhost"

# A provider whose URL changes per deploy prints it; deploy.sh reads it and prints only the URL.
out=$(PREVIEW_DEPLOY_CMD='echo "building..."; echo "Preview ready at https://pr-7.preview.example.test/app"' \
	sh "$ex/scripts/deploy.sh" "$shaA" "$tmp/provider-out" 2>/dev/null)
[ "$out" = "https://pr-7.preview.example.test/app" ] || { echo "FAIL: deploy.sh read this URL from the provider: $out" >&2; exit 1; }
echo "ok: deploy.sh reads the preview URL a provider command prints"

# The browser needs the directory slash for relative assets. Only the marker probe trims it.
directory=https://staging.example.test/previews/pr-42-137-1/
out=$(PREVIEW_DEPLOY_CMD="echo $directory" sh "$ex/scripts/deploy.sh" "$shaA" "$tmp/directory-out" 2>/dev/null)
[ "$out" = "$directory" ] || { echo "FAIL: deploy.sh changed the preview directory URL to $out" >&2; exit 1; }
ALLOW_HTTP_LOCALHOST=1 sh "$ex/scripts/wait-for-revision.sh" "$url/" "$shaA" 2 >/dev/null
echo "ok: the browser keeps the trailing slash and the revision probe accepts it"

# cleanup.sh runs the provider's destroy command, and a second run is safe.
PREVIEW_DESTROY_CMD='echo "$PREVIEW_REVISION" >> "$STUB_DESTROYED"' STUB_DESTROYED=$tmp/destroyed \
	sh "$ex/scripts/cleanup.sh" "$shaA" 2>/dev/null &&
	PREVIEW_DESTROY_CMD='echo "$PREVIEW_REVISION" >> "$STUB_DESTROYED"' STUB_DESTROYED=$tmp/destroyed \
		sh "$ex/scripts/cleanup.sh" "$shaA" 2>/dev/null ||
	{ echo "FAIL: cleanup.sh failed on a provider destroy command" >&2; exit 1; }
[ "$(grep -c "^$shaA$" "$tmp/destroyed")" = 2 ] || { echo "FAIL: cleanup.sh did not pass the revision to the destroy command" >&2; exit 1; }
echo "ok: cleanup.sh calls PREVIEW_DESTROY_CMD with the revision and can run twice"

# The workflow's step order, with the Goalwrighte CLI and Goal Runner replaced by stubs that
# record their arguments and exit as told.
bin=$tmp/stubs
mkdir -p "$bin"
printf '#!/bin/sh\necho "$0 $*" >> "$STUB_LOG"\nexit "${STUB_EXIT:-0}"\n' > "$bin/goalwrighte"
chmod +x "$bin/goalwrighte"
cp "$bin/goalwrighte" "$bin/run_goal"
lifecycle() { # name, stub exit code, goal command
	(
		export STUB_LOG=$tmp/$1.log STUB_EXIT=$2 PATH="$bin:$PATH" PREVIEW_PROVIDER=local \
			PREVIEW_LOCAL_BASE_URL=$base ALLOW_HTTP_LOCALHOST=1 WAIT_INTERVAL=1
		sh "$ex/scripts/lifecycle.sh" "$shaA" "$www/$1" sh -c "$3"
	) >"$tmp/$1.out" 2>&1
}
goal_cmd='goalwrighte --start-url "$PREVIEW_START_URL"'
mkdir "$www/existing"
echo keep > "$www/existing/marker"
if lifecycle existing 0 "$goal_cmd" || [ ! -f "$www/existing/marker" ]; then
    echo "FAIL: local rehearsal must leave existing directories alone" >&2
    exit 1
fi
lifecycle passed 0 "$goal_cmd" || { echo "FAIL: the lifecycle failed although the Goal passed" >&2; cat "$tmp/passed.out" >&2; exit 1; }
grep -q -- "--start-url $base/passed\$" "$tmp/passed.log" || { echo "FAIL: the Goal step did not get the preview URL" >&2; exit 1; }
[ ! -e "$www/passed" ] || { echo "FAIL: the preview is still there after a passing Goal" >&2; exit 1; }
echo "ok: after a passing Goal, cleanup ran and the preview is gone"
if lifecycle failed 1 "$goal_cmd"; then
	echo "FAIL: the lifecycle passed although the Goal failed" >&2
	exit 1
fi
[ -f "$tmp/failed.log" ] || { echo "FAIL: the Goal step did not run" >&2; exit 1; }
[ ! -e "$www/failed" ] || { echo "FAIL: the preview is still there after a failing Goal" >&2; exit 1; }
echo "ok: after a failing Goal, cleanup still ran and the overall exit code is non-zero"
lifecycle standalone 0 'run_goal run goals/preview-smoke.md --url "$PREVIEW_START_URL"' ||
	{ echo "FAIL: the standalone Goal Runner lifecycle failed" >&2; exit 1; }
grep -q -- "run goals/preview-smoke.md --url $base/standalone\$" "$tmp/standalone.log" ||
	{ echo "FAIL: run_goal did not get the preview URL" >&2; exit 1; }
echo "ok: the standalone Goal Runner command gets the preview URL"

# workflow.yml: comments out, so a commented alternative is not read as a step.
wf=$tmp/workflow.yml
sed '/^ *#/d' "$ex/workflow.yml" > "$wf"
step() { awk -v n="$1" '/^      - /{p = index($0, "name: " n) > 0} p' "$wf"; }
grep -q '^  pull_request:' "$wf" || { echo "FAIL: workflow.yml does not run on pull_request" >&2; exit 1; }
grep -q '^  contents: read$' "$wf" || { echo "FAIL: workflow.yml does not set permissions: contents: read" >&2; exit 1; }
grep -q 'queue: max' "$wf" || { echo "FAIL: workflow.yml does not queue pull requests on the Site" >&2; exit 1; }
step 'Goalwrighte' | grep -q '^          new-run: true$' ||
	{ echo "FAIL: a new merge revision can reuse a previous staging Run" >&2; exit 1; }
step 'Clean up the preview' | grep -q '^        if: always()$' ||
	{ echo "FAIL: workflow.yml's cleanup step does not have if: always()" >&2; exit 1; }
step 'Deploy the preview' | grep -q '^        id: deploy$' && step 'Deploy the preview' | grep -q 'GITHUB_OUTPUT' ||
	{ echo "FAIL: workflow.yml's deploy step does not write its URL to GITHUB_OUTPUT" >&2; exit 1; }
order=$(grep -E '^      - name: (Deploy the preview|Wait for the revision|Goalwrighte|Clean up the preview)$' "$wf" | sed 's/.*name: //' | tr '\n' ,)
[ "$order" = "Deploy the preview,Wait for the revision,Goalwrighte,Clean up the preview," ] ||
	{ echo "FAIL: workflow.yml's steps are in this order: $order" >&2; exit 1; }
step Goalwrighte | grep -q 'start-url: \${{ steps\.deploy\.outputs\.url }}' ||
	{ echo "FAIL: the Goalwrighte step does not start on the deployed URL" >&2; exit 1; }
[ "$(grep -c GOALWRIGHTE_API_TOKEN "$wf")" -ge 1 ] &&
	[ "$(grep -c GOALWRIGHTE_API_TOKEN "$wf")" = "$(step Goalwrighte | grep -c GOALWRIGHTE_API_TOKEN)" ] ||
	{ echo "FAIL: GOALWRIGHTE_API_TOKEN is used outside the Goalwrighte step" >&2; exit 1; }
if step Goalwrighte | grep 'secrets\.' | grep -v 'secrets\.GOALWRIGHTE_API_TOKEN'; then
	echo "FAIL: the Goalwrighte step reads a secret other than GOALWRIGHTE_API_TOKEN" >&2
	exit 1
fi
if step 'Deploy the preview' | grep -q GOALWRIGHTE_API_TOKEN || step 'Clean up the preview' | grep -q GOALWRIGHTE_API_TOKEN; then
	echo "FAIL: a provider step reads GOALWRIGHTE_API_TOKEN" >&2
	exit 1
fi
if awk '/^ *(- *)?run: /{ind = index($0, "run:"); inrun = 1; if (/secrets\./) bad = 1; next}
	inrun && NF && match($0, /^ */) && RLENGTH < ind {inrun = 0}
	inrun && /secrets\./ {bad = 1}
	END {exit !bad}' "$wf"; then
	echo "FAIL: a run: script in workflow.yml expands a secret" >&2
	exit 1
fi
grep -q 'uses: Nemesisesq/goalwrighte-cli@' "$wf" || { echo "FAIL: workflow.yml does not use the action" >&2; exit 1; }
echo "ok: workflow.yml runs on pull_request, cleans up with if: always() and keeps GOALWRIGHTE_API_TOKEN in the Goalwrighte step"

awk '/^### /{insec = /^### On every pull request$/} insec && /examples\/pr-preview\/README\.md/ {found = 1} END {exit !found}' "$here/README.md" ||
	{ echo "FAIL: README.md's 'On every pull request' section does not link examples/pr-preview/README.md" >&2; exit 1; }
echo "ok: README.md links examples/pr-preview/README.md from 'On every pull request'"

# The draft workflow needs a writable PR branch, a fresh Run and the same dynamic URL
# in both the revision check and the action. Reuse the step reader above.
sed '/^ *#/d' "$ex/auto-draft.yml" > "$wf"
grep -q '^    environment: preview$' "$wf" &&
	step 'Require a trusted branch' | grep -Fq 'test "$HEAD_REPO" = "$GITHUB_REPOSITORY"' &&
	step 'Check out the PR head' | grep -Fq 'persist-credentials: false' &&
	step 'Check that the PR still points' | grep -Fq 'test "$head" = "$REVISION"' ||
	{ echo "FAIL: auto-draft.yml lost a branch, credential or revision safeguard" >&2; exit 1; }

# Run the actual pre-deploy checks with a local gh stand-in and a simulated PR checkout.
step 'Check the revision and preview scripts' | awk '/^        run: \|$/ {body=1; next}
	body {sub(/^          /,""); print}' > "$tmp/preflight.sh"
[ -s "$tmp/preflight.sh" ] && awk '/- name: Check the revision and preview scripts/ {ready=1}
	/- name: Deploy the preview/ {exit !ready}' "$wf" &&
	step 'Clean up the preview' | grep -Fq "steps.deploy.outcome != 'skipped'" ||
	{ echo "FAIL: preflight must precede deploy and skip cleanup when deploy is skipped" >&2; exit 1; }
mkdir -p "$tmp/checkout/ci/pr-preview"
printf '%s\n' '#!/bin/sh' 'echo "$STUB_HEAD"' > "$tmp/bin/gh"
chmod +x "$tmp/bin/gh"
preflight() (
	cd "$tmp/checkout"
	PATH="$tmp/bin:$PATH" STUB_HEAD=$1 REVISION=$shaA PR=42 GITHUB_REPOSITORY=org/example sh -eu "$tmp/preflight.sh"
)
if preflight "$shaA" > "$tmp/log" 2>&1 || ! grep -q 'Update this PR branch' "$tmp/log"; then
	echo "FAIL: a branch missing preview scripts needs setup instructions" >&2; exit 1
fi
cp -R "$ex/scripts" "$tmp/checkout/ci/pr-preview/"
if preflight "$shaB" > "$tmp/log" 2>&1 || ! grep -q 'reopen the PR' "$tmp/log"; then
	echo "FAIL: a stale retry needs instructions for the generated commit" >&2; exit 1
fi
preflight "$shaA"
echo "ok: stale retries and branches without preview scripts stop before deployment"

for scope in contents pull-requests checks; do
	grep -q "^  $scope: write" "$wf" || { echo "FAIL: auto-draft.yml needs $scope: write" >&2; exit 1; }
done
for input in 'pull-request-goals: goals' 'draft: true' 'check-name: Goalwrighte UAT' 'new-run: true' \
	'start-url: ${{ steps.deploy.outputs.url }}'; do
	step Goalwrighte | grep -Fxq "          $input" || { echo "FAIL: auto-draft.yml needs $input" >&2; exit 1; }
done
grep -q '^  pull_request:$' "$wf" && grep -q '^    name: Goalwrighte UAT$' "$wf" &&
	step 'Deploy the preview' | grep -Fq 'GITHUB_OUTPUT' &&
	step 'Wait for the revision' | grep -Fq 'PREVIEW_URL: ${{ steps.deploy.outputs.url }}' &&
	step 'Clean up the preview' | grep -Fq 'if: always()' &&
	[ "$(grep -c GOALWRIGHTE_API_TOKEN "$wf")" = 1 ] &&
	step Goalwrighte | grep -Fq 'secrets.GOALWRIGHTE_API_TOKEN' ||
	{ echo "FAIL: check the trigger, job name, URL, cleanup and token scope in auto-draft.yml" >&2; exit 1; }
echo "ok: auto-draft.yml drafts missing Goals and uses the verified preview URL"

echo "ci/test.sh: all passed"
