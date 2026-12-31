# Goalwrighte CLI

`goalwrighte` is the command a pipeline runs to start a Run on Goalwrighte Cloud and learn how
its Goals stand. It starts a Run of a Site's stored Goals with an API token, waits for the
Results and then for the Assessment, prints each Goal's status and the Run page's address, and
exits.

A Result is never a pass by itself. The Assessor, Goalwrighte's own agent, judges each
Criterion of every Result from the Run's evidence as passed, failed or unclear: that is the
Assessment. A Member's judgment of a Criterion counts over the Assessment of it, in either
direction. The job exits by how each Criterion then stands:

| State | Exit |
| --- | --- |
| A Member verified every Criterion passed | 0 |
| The Assessor judged every Criterion passed, and no Member verified | 0, and the output says "Assessed passed. No Member has verified." |
| Every Criterion is passed, some by a Member and the rest by the Assessment | 0, and the output says "Every Criterion passed, in part by the Assessment. No Member has verified every Criterion." |
| Any Criterion failed, by a Member or by the Assessor with no Member judgment | 1 |
| Any Criterion unclear or not assessed, none failed | 5 |

The output says verified only of a Member's Verification. An Assessment that is pending,
unavailable or in a state the CLI does not know never gives exit 0.

To let only a Member's Verification give exit 0, an Owner ticks **A Member must verify** in
the CI gate card of the Site's Settings tab, which holds for every pipeline, or one pipeline
passes `--require-verification`. Every Run then exits 5 until a Member verifies it.

This repository holds the release binaries (linux and darwin, amd64 and arm64) with their
checksums, and a thin wrapper for GitHub, GitLab and RWX. Each wrapper only installs the
binary and runs it.

## Exit codes

| Exit | Meaning |
| --- | --- |
| 0 | Every Criterion passed: verified by a Member, or assessed passed with no Member judgment |
| 1 | A Result other than Completed unverified, or a Criterion judged failed, by a Member or by the Assessor with no Member judgment |
| 2 | Refused or misconfigured, including an empty API token |
| 3 | Platform failure, the wait for the Results ran out, or an answer the CLI does not know |
| 4 | `quota_exhausted`: the Run does not fit what is left of the Plan's allowance this month (Runs, or Goal executions on the Goal-execution Plans) or of a paid Spending limit; see [Quota](#quota) |
| 5 | Completed unverified, awaiting Verification: a Criterion is unclear or not assessed and no Member judged it, or a Member must verify |

The wait for the Assessment is bounded: `--wait-assessment` (5 minutes by default) once the
Results arrive. When it runs out the job exits 5 and says the Assessment is still pending;
with a known commit and without `--new-run`, running the job again reads the same Run and
uses no Run quota. With `--require-verification` the CLI does
not wait for it. On a Site where a Member must verify it still waits, though the Assessment
cannot change the exit code there; pass `--require-verification` as well to skip the wait.

## Before you start

1. Verify the Site’s Origin proof for regular CI runs. A public Site that has never passed
   proof can have up to three read-only trial Runs, subject to allowance. Trials cannot sign
   in or send forms. If proof lapses, verify it again before starting a Run.
2. The Goals are stored on the Site. The CLI starts them by id. On the Site's Goals tab, tick
   the Goals and click **Run in CI**: it shows their ids and these examples with the ids and
   the current release filled in. `GET /v1/sites` and `GET /v1/sites/{site}/goals` list them
   too.
3. An Owner creates a CI-only API token on the Workspace page, limited to the Site if you
   like, with an expiry. Store it where your pipeline keeps
   secrets, under the name `GOALWRIGHTE_API_TOKEN`. Read "A leaked API token" below first.

Every example names a release tag such as `v1.2.3`. There is no "latest": choose a tag from
this repository's releases. The GitHub example pins the action by that tag's commit too, as
[GitHub](#github) says.

## WordPress staging quickstart

Follow the [WordPress staging quickstart](docs/wordpress-staging.md) to check a page of a
reachable HTTPS WordPress staging Site, as a signed-out visitor and signed in as a test
account, and to read the Run's evidence and verdict.

## The red job and the re-run

A job that exits 5 is red until a Member judges what the Assessor could not: a Criterion it
left unclear, a Run it could not assess (a Site with Screenshots off gets no Assessment), or
every Run where a Member must verify. When the Site's Screenshots are off, the job's output
says so.

1. The job starts a Run, the Results arrive, and the job exits 5. Its output has the Run
   page's address.
2. A Member opens the Run page and records Verification for each Criterion, or agrees with
   the Assessment in one step with Verify as assessed.
3. The Member re-runs the job. It finds the same Run, starts nothing, uses no quota, and
   exits 0 when every Criterion is passed or 1 when one is failed.

A Member can also overrule an Assessment after a job went green or red: re-running the job
then exits by the Member's judgment.

The second invocation finds the Run because the CLI sends an `Idempotency-Key` built from the
Site, the commit, the Goals, `--start-url` and `--timeout`. A Run that ended `failed` or `canceled`, or has a cancel
requested, does not hold its key, so a re-run after it starts a new Run. `--new-run` starts another Run on a
commit that already has one.

To wait in the job instead of re-running it, pass `--wait-verification 30m`. The job then
keeps polling for that long and exits 5 only when the time runs out.

## GitHub

Pin the action by commit SHA, not by tag: a tag can be moved, a commit cannot. The `version`
input names the CLI release the action installs and is checked against that release's
checksums. This prints the tag's 40-hex commit SHA for both lightweight and annotated tags:

```sh
git ls-remote https://github.com/Nemesisesq/goalwrighte-cli refs/tags/v1.2.3 'refs/tags/v1.2.3^{}' | tail -n 1 | cut -f 1
```

After a deploy:

```yaml
on:
  push:
    branches: [main]

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@<commit SHA> # deploy.sh is read from the checkout
      - run: ./deploy.sh

  goalwrighte:
    needs: deploy
    runs-on: ubuntu-latest
    steps:
      - uses: Nemesisesq/goalwrighte-cli@<commit SHA of the v1.2.3 tag> # v1.2.3
        with:
          api-token: ${{ secrets.GOALWRIGHTE_API_TOKEN }}
          version: v1.2.3
          site: <Site id>
          goals: |
            <Goal id>
            <Goal id>
```

Every night (on the free Plan, read [Quota](#quota) first):

```yaml
on:
  schedule:
    - cron: "17 6 * * *"

jobs:
  goalwrighte:
    runs-on: ubuntu-latest
    steps:
      - uses: Nemesisesq/goalwrighte-cli@<commit SHA of the v1.2.3 tag> # v1.2.3
        with:
          api-token: ${{ secrets.GOALWRIGHTE_API_TOKEN }}
          version: v1.2.3
          site: <Site id>
          goals: <Goal id> <Goal id>
          # The commit is often the same as last night's, so the first attempt starts a new
          # Run. A re-run of the job after Verification finds that Run.
          new-run: ${{ github.run_attempt == 1 }}
```

The action's other inputs are `start-url`, `timeout`, `wait`, `wait-assessment`,
`wait-verification`, `require-verification` (`true`) and `base-url`. The CLI writes each Goal's status and the Run page link to the job summary. The
action's outputs are `exit-code`, the CLI's exit code, and `run-url`, the Run page.

### On every pull request

This runs the Site's stored Goals on each pull request and reports a check named Goalwrighte.

Choose a recipe for hosting your own preview.

- Use the [static page example](examples/preview/README.md) for one HTML file on a
  host with PUT and DELETE. It includes the page, a Goal and a workflow.
- Use the [application example](examples/pr-preview/README.md) to run your deployment
  command and verify a revision marker before checking the application.

1. On the Site's Goals tab, tick the Goals, click **Run in CI** and open **GitHub pull
   requests**. Copy the workflow: your ids and the current release are filled in.
   An agent connected to the [Goalwrighte MCP](https://app.goalwrighte.com/mcp) gets the same
   from `read_ci_setup` with the provider `github-pr`.
2. An Owner creates a CI-only API token on the Workspace page's **API access** tab, limited to
   this Site and with an expiry.
3. In the GitHub repository, open Settings, then Secrets and variables, then Actions, and store
   it as a repository secret named `GOALWRIGHTE_API_TOKEN`.
4. Commit the workflow as `.github/workflows/goalwrighte-pull-request.yml` and open a pull
   request.
5. Read the check. Its job summary has each Goal's status and the Run page's link.
6. Optional: make the check required in the repository's branch rules, so a failure blocks
   merging.

```yaml
on:
  pull_request:

permissions:
  contents: read

# A new commit cancels the Run of the commit before it.
concurrency:
  group: goalwrighte-${{ github.event.pull_request.number }}
  cancel-in-progress: true

jobs:
  goalwrighte:
    name: Goalwrighte
    # One pull request at a time uses the Site; the others wait their turn.
    concurrency:
      group: goalwrighte-site-<Site id>
      queue: max
    runs-on: ubuntu-latest
    steps:
      # To test this pull request's code, deploy it to the Site in steps here, before the
      # Goalwrighte step, and clean up after it with `if: always()`.
      # examples/pr-preview/ has these steps, the scripts they call and a sample Goal.
      - uses: Nemesisesq/goalwrighte-cli@<commit SHA of the v1.2.3 tag> # v1.2.3
        with:
          api-token: ${{ secrets.GOALWRIGHTE_API_TOKEN }}
          version: v1.2.3
          site: <Site id>
          goals: |
            <Goal id>
            <Goal id>
```

What to expect:

- **The Goals open the Site as it is deployed, not the pull request's code.** To test that code,
  use a staging Site and deploy the pull request to it in steps of this job, before the
  Goalwrighte step. Keep them in this job: its `concurrency` lets one pull request at a time
  deploy and run, so no other deploy replaces the code under test.
  [examples/pr-preview/](examples/pr-preview/README.md) is a copyable recipe: deploy, wait for
  the right build, run, read the check and clean up.
- Each new commit starts a Run, which counts against the Plan. Read [Quota](#quota).
- A pull request from a fork or from Dependabot gets no repository secrets, so the check fails
  with exit 2 and says why. Do not skip the job for them: GitHub counts a skipped check as
  passed, even a required one. For Dependabot, store the token as a Dependabot secret of the
  same name too. For a fork, push its reviewed commits to a branch of your repository.
- Exit 5 fails the check until a Member judges the Run. Read
  [The red job and the re-run](#the-red-job-and-the-re-run).

### A pull request's own Goal

A repository can keep its Goals as files, one Gherkin scenario each, in a folder such as
`goals/`. With `pull-request-goals`, a pull request job runs the `.feature` files the pull
request adds or changes in that folder or its subfolders, as Goals of one Run. They are sent with the Run and are
not stored on the Site. Goals the pull request does not touch do not run: leave those to a
scheduled job.

```yaml
on:
  pull_request:

permissions:
  contents: read
  pull-requests: write

jobs:
  goalwrighte:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@<commit SHA> # the goal files are read from the checkout
      - uses: Nemesisesq/goalwrighte-cli@<commit SHA of the v1.2.3 tag> # v1.2.3
        with:
          api-token: ${{ secrets.GOALWRIGHTE_API_TOKEN }}
          version: v1.2.3
          site: <Site id>
          pull-request-goals: goals
```

A pull request that adds or changes no `.feature` file there starts no Run. The job exits 2 and
writes one comment on the pull request saying how to write the Goal; a later push rewrites that
comment instead of adding another. `goals` may be given as well: those stored Goals then run in
the same Run, before the pull request's own.

#### Have Goalwrighte write the Goal

[Complete GitHub Actions example](examples/pr-preview/README.md#automatic-acceptance-tests-on-a-pr-preview) — deploy a PR preview, verify the revision, draft a missing test, run it at the deployment URL and clean up.

With `draft: true`, a pull request that has no Goal is not refused. In the same job, Goalwrighte:

1. writes the standard Goal, one scenario, from the pull request's title, description and diff;
2. commits it as `goals/pull-request-<number>.feature` on the pull request's branch;
3. shows it in the comment on the pull request, which encourages a read and asks for no approval;
4. runs it, and reports the Run as a check on the commit it just made.

Nothing waits for anyone to read the Goal. Editing the file and pushing runs the edited Goal, as
any goal file the pull request changes.

```yaml
permissions:
  contents: write # commits the Goal to the pull request's branch
  pull-requests: write
  checks: write # reports the Run on the commit that added the Goal

# ... the job above, with:
          pull-request-goals: goals
          draft: true
          check-name: Goalwrighte UAT # this job's name, as branch protection knows it
```

A commit pushed with the job's token starts no workflow, so the pull request's new head would
carry no check; the job writes one itself, named by `check-name`, on that commit. The title,
description and up to 60,000 bytes of the diff are sent to Goalwrighte and from there to the model
that drafts Goals: leave `draft` off for a repository whose diffs must not leave it. A pull request
from a fork gets the how-to comment only, since the job cannot write to its branch. When the
draft fails, the job falls back to that comment and exits 2.

A drafted Goal that would pass without the change tests nothing. With `base-site`, the id of a
Site that serves the pull request's base commit (production, when pull requests run against a
preview or staging Site), the drafted Goal also runs there. When it passes there too, a follow-up
comment on the pull request says so and links that Run. This fails nothing and waits for nobody: it uses
one more Run, and the job waits for it after its own Run, up to `wait` plus `wait-assessment`.
Without a Site that serves the base commit, leave it out.

Writing your own Goals is free and unlimited. Automated drafting has limits of its own: a title of
at most 300 characters, a description of at most 10,000 and a diff of at most 64 KiB. On the Goal-execution Plans each
Workspace also has a monthly draft allowance, apart from Goal executions: a test allowance of 10
drafts per Free Workspace per UTC month, with a finite limit for each paid Plan still to be set
([#490](https://github.com/Nemesisesq/goalwrighte-cloud/issues/490), not enforced yet). A draft
uses no Goal execution; running it does.

From a shell, `--draft-missing-goal`, `--check-name <name>` and `--base-site <id>` do the same.
`--goal-file <path>` runs any file holding one scenario, once per file, and
`--pull-request-goals <folder>` does what the input does. The second reads `GITHUB_REF`,
`GITHUB_REPOSITORY`, `GITHUB_WORKSPACE` and `GITHUB_TOKEN`.

A pull request from a fork gets no repository secrets, so the API token is empty and the job
exits 2. Start Runs from your own branches and from schedules.

To tolerate exit 5, run the CLI from a shell step instead of the action:

```yaml
      - env:
          GOALWRIGHTE_API_TOKEN: ${{ secrets.GOALWRIGHTE_API_TOKEN }}
          GOALWRIGHTE_VERSION: v1.2.3
        run: |
          curl -fsSL "https://raw.githubusercontent.com/Nemesisesq/goalwrighte-cli/$GOALWRIGHTE_VERSION/install.sh" | sh
          "$HOME/.local/bin/goalwrighte" run --site <Site id> --goal <Goal id> \
            --commit "$GITHUB_SHA" --ref "$GITHUB_REF" || [ $? -eq 5 ]
```

A job that tolerates exit 5 is green with a Criterion nobody judged passed. It says the Results
arrived, not that a Goal passed.

## GitLab

`gitlab.yml` holds a hidden job, `.goalwrighte-run`. Include it at a release tag and extend
it. The API token comes from a masked and protected CI/CD variable named
`GOALWRIGHTE_API_TOKEN`; a protected variable reaches protected branches only, so a job on
any other branch has no token and exits 2.

```yaml
include:
  - remote: https://raw.githubusercontent.com/Nemesisesq/goalwrighte-cli/v1.2.3/gitlab.yml

stages: [deploy, verify]

deploy:
  stage: deploy
  script: ./deploy.sh
  rules:
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH && $CI_PIPELINE_SOURCE == "push"

goalwrighte:
  extends: .goalwrighte-run
  stage: verify
  rules:
    - if: $CI_COMMIT_BRANCH == $CI_DEFAULT_BRANCH && $CI_PIPELINE_SOURCE == "push"
  variables:
    GOALWRIGHTE_VERSION: v1.2.3
    GOALWRIGHTE_SITE: <Site id>
    GOALWRIGHTE_GOALS: <Goal id> <Goal id>

# Every night: add a pipeline schedule on the default branch (Build > Pipeline schedules).
goalwrighte-nightly:
  extends: .goalwrighte-run
  stage: verify
  rules:
    - if: $CI_PIPELINE_SOURCE == "schedule"
  variables:
    GOALWRIGHTE_VERSION: v1.2.3
    GOALWRIGHTE_SITE: <Site id>
    GOALWRIGHTE_GOALS: <Goal id> <Goal id>
    GOALWRIGHTE_NEW_RUN: "true"
    GOALWRIGHTE_REQUIRE_VERIFICATION: "true"
    GOALWRIGHTE_WAIT_VERIFICATION: 30m
```

Optional variables: `GOALWRIGHTE_START_URL`, `GOALWRIGHTE_TIMEOUT`, `GOALWRIGHTE_WAIT`,
`GOALWRIGHTE_WAIT_ASSESSMENT`, `GOALWRIGHTE_WAIT_VERIFICATION`,
`GOALWRIGHTE_REQUIRE_VERIFICATION` (`"true"`), `GOALWRIGHTE_NEW_RUN` (`"true"`) and
`GOALWRIGHTE_BASE_URL`.

A scheduled pipeline on a commit that already has a Run finds that Run. The nightly job sets
`GOALWRIGHTE_NEW_RUN: "true"` to start a new one each night, and a retried job then starts
another, so it requires Member Verification and waits for it: verify while the job waits.

To tolerate exit 5:

```yaml
goalwrighte:
  extends: .goalwrighte-run
  allow_failure:
    exit_codes: 5
```

## RWX

Copy `rwx.yml` into `.rwx/` and fill in the release tag, the Site id and the Goal ids. Its
`base` must have `curl` and `sha256sum` or `shasum`. The task sets `cache: false`: a cache hit would report an earlier exit code without starting a
Run. A deploy task sets it too: a cache hit would let the check run without deploying. Keep the API token in a locked vault that only your repository's main branch may read.

After a deploy:

```yaml
on:
  github:
    push:
      if: ${{ event.git.branch == 'main' }}
      init:
        commit-sha: ${{ event.git.sha }}
        ref: ${{ event.git.ref }}

base:
  image: ubuntu:26.04
  config: rwx/base 1.2.1

tasks:
  - key: code
    call: git/clone 2.4.1
    with:
      repository: https://github.com/<owner>/<repository>.git
      ref: ${{ init.commit-sha }}
      github-token: ${{ github.token }}

  - key: deploy
    use: code
    cache: false
    run: ./deploy.sh

  - key: goalwrighte-run
    after: [deploy]
    cache: false
    env:
      GOALWRIGHTE_API_TOKEN: ${{ vaults.goalwrighte.secrets.GOALWRIGHTE_API_TOKEN }}
      GOALWRIGHTE_VERSION: v1.2.3
      COMMIT: ${{ init.commit-sha }}
      REF: ${{ init.ref }}
    run: |
      curl -fsSL -o install.sh "https://raw.githubusercontent.com/Nemesisesq/goalwrighte-cli/$GOALWRIGHTE_VERSION/install.sh"
      GOALWRIGHTE_BIN_DIR="$PWD/bin" sh install.sh
      exec ./bin/goalwrighte run --site <Site id> --goal <Goal id> --commit "$COMMIT" --ref "$REF"
```

Every night, in a second run definition such as `.rwx/goalwrighte-nightly.yml`. A cron
schedule runs on the default branch:

```yaml
on:
  cron:
    - key: goalwrighte-nightly
      schedule: '17 6 * * *'
      init:
        commit-sha: ${{ event.git.sha }}
        ref: ${{ event.git.ref }}

base:
  image: ubuntu:26.04
  config: rwx/base 1.2.1

tasks:
  - key: goalwrighte-run
    cache: false
    env:
      GOALWRIGHTE_API_TOKEN: ${{ vaults.goalwrighte.secrets.GOALWRIGHTE_API_TOKEN }}
      GOALWRIGHTE_VERSION: v1.2.3
      COMMIT: ${{ init.commit-sha }}
      REF: ${{ init.ref }}
    run: |
      curl -fsSL -o install.sh "https://raw.githubusercontent.com/Nemesisesq/goalwrighte-cli/$GOALWRIGHTE_VERSION/install.sh"
      GOALWRIGHTE_BIN_DIR="$PWD/bin" sh install.sh
      exec ./bin/goalwrighte run --site <Site id> --goal <Goal id> --commit "$COMMIT" --ref "$REF" \
        --new-run --require-verification --wait-verification 30m
```

The commit is often the same as last night's, so `--new-run` starts a Run each night; a retried
task starts another, so verify while the task waits.

RWX sets no commit or ref for a task that does not clone the repository, so the trigger hands
both to the task. `exec` lets the signal of a canceled run reach the CLI, which cancels the
Run. To tolerate exit 5, drop `exec` and end the last line with `|| [ $? -eq 5 ]`.

## Any other CI

`install.sh` is POSIX sh. It needs `curl` and either `sha256sum` or `shasum`, downloads the
binary for the machine's OS and architecture, and installs nothing unless its SHA-256 is the
one in the release's `checksums.txt`.

```sh
export GOALWRIGHTE_VERSION=v1.2.3
curl -fsSL "https://raw.githubusercontent.com/Nemesisesq/goalwrighte-cli/$GOALWRIGHTE_VERSION/install.sh" | sh

# GOALWRIGHTE_API_TOKEN comes from your pipeline's secret store.
"$HOME/.local/bin/goalwrighte" run --site <Site id> --goal <Goal id> --goal <Goal id> \
  --commit "$(git rev-parse HEAD)" --pipeline-url "<this pipeline's https URL>"
```

`GOALWRIGHTE_BIN_DIR` changes where the binary goes. To tolerate exit 5, end the last command
with `|| [ $? -eq 5 ]`.

```
goalwrighte run --site <id> [--goal <id> ...] [--goal-file <path> ...]
    [--pull-request-goals <folder> [--draft-missing-goal] [--check-name <name>] [--base-site <id>]]
    [--start-url <URL>] [--timeout <seconds>] [--wait <duration>]
    [--wait-assessment <duration>] [--wait-verification <duration>]
    [--require-verification] [--new-run] [--base-url <URL>]
    [--commit <sha>] [--ref <ref>] [--pipeline-url <URL>]
goalwrighte version
```

The commit, ref and pipeline URL are shown on the Run page, so a Member can see what they are
verifying.

## Checking a hosted WordPress staging site

### Sign in

| Sign-in | For |
| --- | --- |
| `goalwrighte login`, "Sign in to the CLI" consent page | interactive terminal runs |
| MCP OAuth at `https://app.goalwrighte.com/mcp`, "Connect an agent" consent page | an agent |
| `GOALWRIGHTE_API_TOKEN` | "CI only" for `/v1` pipelines, or "Full access" for headless MCP |

For an agent, the [Goalwrighte plugin](https://github.com/Raven-Cable/goalwrighte-plugins) sets up
Claude Code (`/mcp`, then Authenticate) and Codex (`codex mcp login goalwrighte`).

If a new account is pending approval, wait for approval and sign in again. Until then there is no
Workspace and no Run can start.

### The staging origin

Use an owned, reachable public HTTPS staging origin, such as `https://staging.example.com`, not
production. LocalWP and DDEV loopback addresses are unreachable by the hosted runner: use a
reachable public HTTPS staging copy instead. Private networks and HTTP access gates such as HTTP
Basic Auth are not supported.

### Visitor walkthrough

1. Run `goalwrighte login`. On the "Sign in to the CLI" consent page, choose the Workspace
   for staging and select **Allow**. Use `--member` on each command after login. Otherwise an exported
   `GOALWRIGHTE_API_TOKEN` takes precedence over your login and may select another Workspace.

   ```sh
   goalwrighte login
   goalwrighte sites --member
   ```

   Each Site's Origin proof is `Not checked yet`, `Verified`, `Failed` or `Lapsed`.

2. Find the enquiry form without submitting it:

   ```sh
   goalwrighte run --url https://staging.example.com --ask "Find the enquiry form on the Contact page. Do not submit it." --member
   ```

   The first `goalwrighte run --url` for an unproven origin guides an Owner through adding the
   Site and checking Origin proof, or continuing with a limited read-only trial Run. Review the
   drafted Goal, then answer `Start this Run? [yes/no]`. The trial and `--ask` both block form
   submissions. Use `--ask` to keep that protection after proof.

3. To reuse the check, save this as `enquiry-form.feature`. After proof, an ordinary Run of a
   saved Goal has no read-only enforcement. It relies on the Goal's instruction to stop without
   submitting the form.

   ```gherkin
   Feature: Enquiries
     Scenario: Enquiry form is visible
       Given I open the home page
       When I open the Contact page
       And I do not submit the enquiry form
       Then an enquiry form with name, email and message fields is visible
   ```

   ```sh
   goalwrighte goal save --site https://staging.example.com --goal-file enquiry-form.feature --member
   goalwrighte run --url https://staging.example.com --goal "Enquiry form is visible" --member
   ```

   Saving a Goal needs `goalwrighte login` or a Full access token; a CI-only token cannot.

4. Read the history and evidence:

   ```sh
   goalwrighte history --member
   goalwrighte inspect --run <id> --evidence --screenshots-dir <dir> --member
   goalwrighte inspect --run <id> --screenshot <step-id> --out <path> --member
   ```

`Assessed passed`, `Assessed failed` and `Unclear` are the automated Assessment. `Verified passed`
is human Verification, recorded by a Member on the Run page and never by the CLI.

### Signed-in prerequisites

1. Origin proof is `Verified`: signing in needs a Verified Origin. Unproven Sites only allow read-only trial Runs and never sign in.
2. An Owner enters the Username and Password of a dedicated least-privilege WordPress staging
   account on the dashboard "Site credential" page, `/sites/{site}/credential` (Site Settings ->
   Site credential -> Store a Site credential). Neither goes in a file, flag or command.
3. The sign-in labels are set on "Sign-in configuration", `/sites/{site}/sign-in`, or with the
   Owner-only MCP tool `save_sign_in_config`. Use `read_sign_in_config` to check the configuration
   and `site_credential_status` to check whether the Site credential is stored.
4. A stored Site Goal is saved with
   `goalwrighte goal save --site <url-or-id> --goal-file <path> --needs-sign-in --member`,
   or marked with "Mark as needing sign-in" on the Goal page or the MCP tool `set_goal_sign_in`.
   On `goalwrighte run`, `--ask` always runs read-only. Inline `--goal-file` Runs and inline
   `goals` on the MCP tool `start_run` do not sign in.

Once signed in, inspect the page only. Do not submit forms, publish content or make purchases.

Shipped limits:

- Sign-in supports a single-step same-origin HTTPS username-and-password HTML form only.
  Both `Sign-in URL` and `Success URL` must be on the Site's origin. The visible control labels
  must match the controls' accessible names exactly. The landing URL must match `Success URL` exactly.
- A Site has one Site credential.
- A failed sign-in skips the Goal: `Skipped: sign-in failed`.
- No MFA or 2FA, no CAPTCHA or bot challenge, and no off-origin SSO redirect.
- No private network and no HTTP Basic Auth.

## A leaked API token

An API token belongs to the Workspace and works until it expires or an Owner revokes it.
What its holder can do depends on its access:

- **CI only**, the default and all the CLI needs: read Sites, Goals and Runs and start and
  cancel Runs, which uses the Plan's quota, through `/v1` only. It cannot use the MCP server
  or write Goals. Limited to one Site, it sees nothing of the Workspace's other Sites.
- **Full access**: also acts as a Member of the Workspace through the MCP server, so it can
  write Goals. Tokens created before 1 December 2026 have Full access and no expiry; replace
  them with CI-only ones.

No API token can record Verification.

- Keep it in your pipeline's secret store and nowhere else: a repository secret on GitHub, a
  masked and protected variable on GitLab, a locked vault on RWX.
- Do not give it to jobs that run code from outside your repository, such as pull requests
  from forks.
- Create one API token per pipeline, so revoking one stops one pipeline.
- Give it an expiry, and create its replacement before then.
- If it leaks, an Owner revokes it on the Workspace page and creates another.

## Quota

What the allowance counts depends on the Workspace's Plan. The Plan tab of the Workspace page
says which: Runs, or Goal executions.

### Run-based Plans

- Each Run the CLI starts counts against the Plan's monthly Run quota. The free Plan includes
  20 Runs a month and refuses Runs past them; Starter and Pro bill them as overage.
- A schedule that starts a new Run every night uses about 30 a month, more than the free Plan
  includes. On the free Plan, schedule twice a week instead: `cron: "17 6 * * 1,4"` starts about
  9 Runs a month.
- A finished Run whose every Goal ended in a platform or model engine error does not count, nor
  as overage: the model provider rate-limited, refused Goalwrighte's keys, failed or could not
  be reached, or Chrome could not start. An engine error the Site can cause, such as
  `StalePage`, `BrowserError` or a step that ran past its deadline, counts.
- A Run canceled before it starts does not count; one canceled after it starts does.

### Goal-execution Plans

These are not on sale yet. They are released together with their public pricing.

- A Run uses one Goal execution for each Goal in it: checking five Goals four times uses 20,
  whether grouped in four Runs of five or run separately.
- Free includes 50 a month and blocks further ones. Starter (500), Pro (2,000) and Agency
  (6,000) allow optional overage, up to a monthly spending limit an Owner sets, which starts
  at $0.
- A schedule that starts a new Run every night uses about 30 a month for each Goal in it.
- Each Goal counts on its own, not with its Run. One that never started does not count: the Run
  was canceled or its shared timeout ran out first. One that started counts, also when the Run
  is then canceled.
- A Goal stopped by a failure of the platform or a model provider does not count, whatever the
  other Goals of its Run did. An error the Site can cause counts. A Goal whose login
  prerequisite failed, or that was skipped with the Goal it depends on, does not count.
- A Run that does not fit what is left of the allowance, or of the Spending limit, is refused
  whole and the job exits 4. A site out of read-only Runs exits 2 instead, and a Run awaiting
  Verification exits 5.
- A retry with the same `Idempotency-Key`, as the CLI sends for a commit, reads the Run it
  started and uses no more. A failed, canceled or cancel-requested Run releases the key, so the
  retry starts a new Run, which can use Goal executions again. A deliberate rerun counts again.
- Where executions are not metered (everywhere but development and the Stripe sandbox today),
  the allowance caps the Runs started, and no usage is reported.

#### Caller compatibility

The action and `gitlab.yml` need no change. Both run the CLI non-interactively, so it asks for
no preflight, prints no cost and sends no `max_additional_cents`: the Owner's Spending limit caps
what a pipeline spends. A person who confirms a preview in a terminal sends the previewed cost as
that maximum.

| Server | What a pipeline sees |
| --- | --- |
| Legacy Plan, or Goal executions not metered | No change |
| Goal executions metered | No preflight and no printed cost. A start past the allowance or Spending limit is refused with the server's message and the job exits 4 |
| Earlier Release | A direct API request with `max_additional_cents` is refused (400), never run uncapped |

### On either

- A schedule reuses a Run only when its commit, Goals, start URL and timeout match one that
  still holds its key. With no commit, after a failed, canceled or cancel-requested Run, or with
  `new-run`, it starts another.
- A re-run that finds its Run starts nothing and uses no allowance. `--new-run` always starts a
  Run, which counts again.
- When the allowance is used up the CLI exits 4. It exits 4 as well when a Run ends with the
  failure reason `quota_exhausted`.
- `--timeout` cannot exceed the Plan's maximum; a larger value is refused and the job exits 2.
