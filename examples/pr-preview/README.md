# Test a pull request's own code before it merges

The `Goalwrighte` check from [On every pull request](../../README.md#on-every-pull-request)
opens the Site as it is deployed. This folder is a copy-and-adapt recipe for the missing part:
deploy the pull request's code to an HTTPS origin your team owns, wait until that origin serves
it, run the Goals there, and clean up.

It holds a working skeleton, not a provider integration. `scripts/deploy.sh` publishes through a
command you name in `PREVIEW_DEPLOY_CMD`; everything else (the revision marker, the wait, the
cleanup, the workflow's step order and secret handling) is ready to use.

| File | What it is |
| --- | --- |
| `workflow.yml` | The sample GitHub Actions workflow, on `pull_request` only |
| `scripts/deploy.sh` | `deploy.sh <revision> <out-dir>`: renders the site and publishes it, prints the preview URL |
| `scripts/resolve-url.sh` | Finds the URL when your provider picks a new one per deploy |
| `scripts/wait-for-revision.sh` | `wait-for-revision.sh <url> <revision> [timeout-seconds]`: polls until the origin serves the revision |
| `scripts/cleanup.sh` | `cleanup.sh <revision>`: tears the preview down, safe to run twice |
| `scripts/lifecycle.sh` | The four steps in one process, to rehearse them on your machine |
| `site/` | A static page with a revision marker and one button, standing in for your app |
| `goals/preview-smoke.feature`, `.md` | A Goal that checks the revision and the button |

## The lifecycle

1. **Deploy** the pull request's revision. The job checks out the merge commit GitHub builds for
   the pull request, and `${{ github.sha }}` is that commit. `deploy.sh` renders it into the page
   (`Revision: <sha>`) and into `/.well-known/goalwrighte-revision.txt`, then calls
   `PREVIEW_DEPLOY_CMD`. The step writes the preview URL to `$GITHUB_OUTPUT`.
2. **Wait** for the right build. A host can answer 200 with the previous build while the new one
   rolls out, or a CDN can serve its cached copy. `wait-for-revision.sh` polls the revision file
   (with a cache-busting query and `Cache-Control: no-cache`) until its body is the revision, and
   exits 1 on timeout, which fails the job before any Goal runs.
3. **Run** the Goals against that URL. The Goalwrighte step passes it as `start-url`.
   Keep `new-run: true` on shared staging. The action keys reuse on the pull request head.
   A new merge commit can change the deployed code while the head and URL stay the same.
   Every rerun starts a fresh Run and consumes the corresponding allowance.
4. **Read the check.** The Run shows up as the `Goalwrighte` GitHub check. Its job summary has each
   Goal's status and the link to the Run page. A Goal that reads the revision text is the proof
   the check judged this pull request's code, not the last deploy's.
5. **Clean up** with `if: always()`, so the preview is torn down when the Goal passes, when it
   fails and when an earlier step fails. A cancelled job (a newer commit) runs it too.
   `PREVIEW_DESTROY_CMD` must succeed when the preview is already gone.

To rehearse steps 1, 2 and 5 on your machine with no provider and no credentials,
use a fresh directory. The script refuses to reuse an existing preview directory.

```sh
mkdir -p /tmp/www && (cd /tmp/www && python3 -m http.server 8080 --bind 127.0.0.1) &
PREVIEW_PROVIDER=local PREVIEW_LOCAL_BASE_URL=http://127.0.0.1:8080 \
  ALLOW_HTTP_LOCALHOST=1 WAIT_INTERVAL=1 \
  sh scripts/lifecycle.sh "$(git rev-parse HEAD)" /tmp/www/preview \
  sh -c 'echo "the Goal would start at $PREVIEW_START_URL"'
```

`ci/test.sh` in this repository runs the same lifecycle, with the Goalwrighte CLI replaced by a
stub, and checks the workflow's shape.

## A shared staging host

If every pull request deploys to one staging host, two pull requests must not take turns
mid-run. The workflow does three things for that:

- The job's `concurrency` group is per Site with `queue: max`, so one pull request at a time
  deploys and runs, and the others wait their turn instead of being dropped. The workflow-level
  group, per pull request, with `cancel-in-progress: true` cancels the older commit of the same
  pull request.
- Deploy and run stay in **one job**. Two jobs would let the queue admit another pull request's
  deploy between yours, and the Goals would then test its code.
- `wait-for-revision.sh` checks that the host serves *this* revision before the Goals start.

Set `PREVIEW_FIXED_URL` to the staging host's address and make `PREVIEW_DEPLOY_CMD` print
nothing; `resolve-url.sh` then returns the fixed URL.

## Providers whose URL changes per deploy

`resolve-url.sh` handles them. It takes the URL from, in order, `PREVIEW_FIXED_URL`, the first
line of the file named by `PREVIEW_URL_FILE` (for a provider that writes a JSON or text output
file; have `PREVIEW_DEPLOY_CMD` extract the URL into one line), and the last `https://` URL in
what the deploy command printed. `deploy.sh` prints it, the deploy step stores it in
`$GITHUB_OUTPUT`, and the later steps read it as `steps.deploy.outputs.url`.

**The URL still has to be one Goalwrighte accepts.** Cloud checks the start URL when the Run
starts and again when it dispatches:

- **On the Site's origin** (the usual case: a staging Site whose origin is your staging host).
  The start URL must be `https`, with the Site's host and port, and no userinfo. A different
  host, plain `http`, another port or `user@host` is refused. A pull request's own subdomain is
  such a different host. The server test `TestAStartURLOffTheSitesOriginIsRefused` lists what is
  refused. Stored Goals run here.
- **On a preview host.** A Site can be given a preview host pattern. A Run may then start on a
  host that matches the pattern *and* serves the Site's Origin proof token at
  `/.well-known/goalwrighte-verification`. A host off the pattern, a matching host that does not
  serve the token, plain `http`, another port and an upper-case host are refused. Only inline Goals
  run on a preview, not stored ones: use `pull-request-goals` with the folder that holds
  `preview-smoke.feature` in place of `goals`. The action selects only new or changed
  feature files in that pull request. Grant the job `pull-requests: write` for its comment.
  The server test
  `TestAPreviewRunIsRefusedUnlessItsHostMatchesAndServesTheToken` lists these. A preview pattern
  is not something this folder sets up: ask Goalwrighte to turn it on for the Site, and make your
  deploy serve the token file.

If you have neither, keep the origin fixed and let `wait-for-revision.sh` do the work of
separating one revision from the next. The rules are in the
[pull request section of the README](../../README.md#on-every-pull-request) and the tests above.

## What needs what

| You want | You need |
| --- | --- |
| The scripts, the site, the Goal file, the workflow's shape, the rehearsal above | Only the files here, `curl` and `python3` (or `busybox httpd`) |
| Stored Goals, Runs, the `Goalwrighte` check and its job summary, Verification | Goalwrighte Cloud: a Site with Origin proof, an API token, and the action |
| `run_goal` on the Goal file, with no Cloud | Private Goal Runner and Jev access, and your own model keys (`TYPESAFE_API_KEY`, `TEXT_MODEL_API_KEY`) |

The commented `goal-runner` job at the end of `workflow.yml` is the second route. It is not
available to everyone: Goal Runner and Jev are private, you install `run_goal` at the Release you
pin, and every Goal spends your own model tokens. It also has no Run page, no check and no
Verification. Read its result's page text and `browser_errors` yourself: a Jev `DONE` is
`completed_unverified`.

## Credentials

- **Run only reviewed code with credentials.** The workflow executes scripts from the pull
  request. Use a protected environment with required reviewers for the job and keep its secrets
  there. Review the workflow and provider scripts before allowing the job to start.
- **Two secrets, two scopes.** The provider's credential (`PREVIEW_DEPLOY_TOKEN` here) goes to the
  deploy and cleanup steps only. `GOALWRIGHTE_API_TOKEN` goes to the Goalwrighte step only. The
  deploy command never sees the Goalwrighte token, and the Goalwrighte action never sees the
  provider's. `ci/test.sh` checks this in `workflow.yml`.
- **Secrets go through `env:`**, never into a `run:` script by `${{ }}`, and never an input or a
  pull request's title, description or branch name. The test checks that too.
- **Nothing public holds a secret.** The page and the revision file hold the commit SHA and the
  static text, nothing else. Do not put a token in a deployed file, a URL or a log line.
- **Fork and Dependabot pull requests get no repository secrets.** The deploy step must
  fail when its credential is missing. GitHub counts a skipped check as passed, even a required
  one. For a fork, push reviewed commits to a branch of your repository.
- The trigger is `pull_request`, with `permissions: contents: read`. The stored Goal example needs no other
  permission; add `checks: read` only if you read check results yourself. Do not use a trigger
  that runs a workflow with secrets on code from outside the repository.

## Copy it and adapt it

1. Copy this folder to `ci/pr-preview/` in your repository, and `workflow.yml` to
   `.github/workflows/goalwrighte-preview.yml`.
2. Replace `site/` with your build, or point `deploy.sh` at your build output. `deploy.sh` copies
   `site/` and rewrites `__REVISION__` in `index.html` and the revision file. Your app needs to
   serve the revision file at `/.well-known/goalwrighte-revision.txt` and, if you like, show the
   revision on a page; it is the revision file that `wait-for-revision.sh` reads.
3. Write `my-provider-deploy.sh` (or put the command inline in `PREVIEW_DEPLOY_CMD`). It runs with
   `PREVIEW_REVISION` and `PREVIEW_OUT_DIR` set, publishes the directory and prints the preview
   URL. Examples of what it can call: `fly deploy`, `vercel deploy --prebuilt`,
   `netlify deploy`, `aws s3 sync "$PREVIEW_OUT_DIR" s3://...`, `rsync`. Then write
   `my-provider-destroy.sh` for `PREVIEW_DESTROY_CMD`; it must not fail when the preview is gone.
4. Create the `preview` environment and require review before the job starts. Store
   `PREVIEW_DEPLOY_TOKEN` and `GOALWRIGHTE_API_TOKEN` as secrets in that environment.
   Fill in `<Site id>`, the Goal ids and the pinned action SHA using the
   [CLI guide](../../README.md#on-every-pull-request).
5. Edit `goals/preview-smoke.feature` for your app, or write Goals on the Site as usual. Keep one
   Goal that reads the revision text.
6. Run `sh scripts/lifecycle.sh` locally as above, then open a pull request.

Set a timeout on the deploy command and leave time for cleanup before the job timeout.
Configure preview expiry at the provider in case the runner stops before cleanup.
