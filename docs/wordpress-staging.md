# WordPress staging quickstart

Check a page of a WordPress staging Site: first as a signed-out visitor, then signed in as a
test account. `goalwrighte run` starts the Run on Goalwrighte Cloud.

## Before you begin

Use a public HTTPS staging copy you control, with test content. For a first visit, a Site
that has never passed Origin proof can have up to three read-only trial Runs, subject to
allowance. Trials cannot sign in or submit forms. Verify Origin proof for signed-in checks
and regular Runs. If proof has lapsed, renew it before starting another Run.

**LocalWP and DDEV:** keep your local environment private. Do not expose it publicly to run
this check. Wait until a reachable HTTPS staging copy exists, then run `goalwrighte run`
against that copy.

You need:

1. A reachable HTTPS WordPress staging Site, added in
   [Goalwrighte Cloud](https://app.goalwrighte.com). If your account is waiting for approval,
   sign in again after Staff approve it.
2. For pipelines, an API token that an Owner creates on the Workspace page's **API access** tab: **CI only**,
   limited to this Site, with an expiry. See [Before you start](../README.md#before-you-start)
   and [A leaked API token](../README.md#a-leaked-api-token).

## Install the CLI

Choose a release tag from this repository's releases. There is no `latest` tag. This example
pins `v1.24.0`:

```sh
export GOALWRIGHTE_VERSION=v1.24.0
curl -fsSL "https://raw.githubusercontent.com/Raven-Cable/goalwrighte-cli/$GOALWRIGHTE_VERSION/install.sh" | sh
"$HOME/.local/bin/goalwrighte" version
```

For an interactive check, run `"$HOME/.local/bin/goalwrighte" login` and select the
Workspace in your browser. To follow the pipeline examples below, supply the Site-scoped
`GOALWRIGHTE_API_TOKEN` from a secret store instead. Leave it unset for interactive login.
Keep the WordPress password in the dashboard only.

## Check a page as a visitor

The example asks for a signed-out visit without changing anything. On a verified Site,
`--site` alone does not enforce read-only mode.
Replace the page and text with your own:

```gherkin
Feature: WordPress staging visitor check

  Scenario: A signed-out visitor reads the About page
    Given I am signed out on the About page
    When I read the page without submitting a form or changing anything
    Then the page shows the text "About us"
    And the page shows a link to the Contact page
```

Use it in one of two ways:

- **Stored Goal:** choose **Goals → Write a Goal**, paste the scenario as a
  **Gherkin scenario** and save. On the Goals tab, tick the Goal and click **Run in CI** to
  see the Site id and Goal id.
- **Goal file:** save the one scenario in a `.feature` file and pass its path.

For a pipeline, set `SITE_ID`, `VISITOR_GOAL_ID` and `COMMIT_SHA` to the Site id, the saved
visitor Goal id and the commit deployed on staging. Use the actual page path.
Run the stored Goal:

```sh
"$HOME/.local/bin/goalwrighte" run --site "$SITE_ID" --goal "$VISITOR_GOAL_ID" \
  --start-url "https://staging.example.com/about/" --commit "$COMMIT_SHA"
```

Or save the example as `visitor.feature` and run the file:

```sh
"$HOME/.local/bin/goalwrighte" run --site "$SITE_ID" --goal-file ./visitor.feature \
  --start-url "https://staging.example.com/about/" --commit "$COMMIT_SHA"
```

`--start-url` must be on the Site’s HTTPS origin. Leave it out to start at the origin.
`COMMIT_SHA` is the commit of the code on staging. It lets the same command find the same Run
later. The Run happens on Goalwrighte Cloud. The CLI prints each Goal's status and the Run page
address, then exits with an exit code.

## Check a signed-in page

1. Confirm the staging host's Origin proof is complete. A signed-in Goal requires verified ownership.
2. Create a dedicated WordPress test account on staging with the least privilege the page
   needs, such as Subscriber. Do not use an Administrator or a production user.
3. An Owner stores the account's username and password **only in the Goalwrighte Cloud
   dashboard**, as the Site credential on the Site's **Settings** tab, with the Site's sign-in
   configuration.
4. Store a Goal that only reads the signed-in page, then open it and choose
   **Mark as needing sign-in**. Use a stored Goal, not a Goal file, for this check.

Never put WordPress credentials in CLI flags, shell commands, `.feature` files, CI
configuration, URLs, repository files or shared logs.

Set `PROFILE_GOAL_ID` to the signed-in Goal id. For example, open Profile and check
that the Display Name field is visible without saving edits. Adjust the URL to your site.
The command carries no WordPress credentials.

```sh
"$HOME/.local/bin/goalwrighte" run --site "$SITE_ID" --goal "$PROFILE_GOAL_ID" \
  --start-url "https://staging.example.com/wp-admin/profile.php" --commit "$COMMIT_SHA"
```

## Read the evidence and the verdict

Open the Run page address that `goalwrighte run` printed. For each Criterion, inspect the
Run's evidence. The Assessor, Goalwrighte's own agent, judges each Criterion of a Result from
that evidence: this is the Assessment. A Member's Verification takes precedence over the
Assessment, in either direction.

| Exit | Meaning |
| --- | --- |
| `0` | Passed: every Criterion was verified by a Member, or assessed passed with no Member judgment. Read the output to see which |
| `1` | Failed: a Criterion was judged failed, or a Result is not Completed unverified |
| `2` | Refused or misconfigured, such as a missing API token, a signed-in Goal without verified Origin proof or a start URL off the Site's origin |
| `5` | Completed unverified, awaiting Verification |

See [Exit codes](../README.md#exit-codes) for the rest.

On exit `5`:

1. A Member opens the Run page and records Verification for each Criterion, or chooses
   **Verify as assessed** to agree with the Assessment.
2. Run the same command again, with the same `--commit`. It finds the same Run and uses no
   quota.

See [The red job and the re-run](../README.md#the-red-job-and-the-re-run) and
[Quota](../README.md#quota).

## Keep secrets out

- Keep `GOALWRIGHTE_API_TOKEN` an expiring, Site-scoped **CI only** token, in a secret store or
  environment variable.
- Never put tokens or WordPress credentials in `.feature` files, CLI arguments, URLs,
  committed files or shared logs.
- If a token leaks, follow [A leaked API token](../README.md#a-leaked-api-token).
