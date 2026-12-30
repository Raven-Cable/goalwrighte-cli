# Test a pull request on your own preview host

Choose this example for a static page uploaded with PUT and removed with DELETE.
For an application with its own deploy command, use the [application recipe](../pr-preview/README.md).

Use [preview.yml](preview.yml) to publish one HTML page from the PR, check it with
Goalwrighte Cloud and delete it. You provide the hosting. Cloud runs the browser
and reports a GitHub check. Each new Run counts against your [quota](../../README.md#quota).

## Choose a URL

| Your hosting setup | What to use |
| --- | --- |
| A dedicated public staging host | Give each build a separate path such as `https://staging.example.org/previews/42-abc-123.html`. This is the example below. |
| One shared staging URL | Keep deploy, readiness, check and cleanup in [one job with a queue per Site](../../README.md#on-every-pull-request). Confirm the deployed commit before testing. Restore the previous build if staging must stay online. |
| A different hostname on each deploy | Route a unique path on your verified staging host to the build through your own proxy. Keep navigation on that host. A redirect to the provider URL changes the origin. |

For stored Goals, `start-url` must use the proven Site's scheme, host and port.
A new provider hostname needs its own proven Site and Goal if you use it directly.
For inline Goals, the [application recipe](../pr-preview/README.md) explains how to use a preview host pattern instead.

## Prepare the staging Site

1. Choose a dedicated HTTPS host with no production cookies, Site credentials or real
   customer data. Treat every preview as public. Separate paths share one browser origin,
   so only publish trusted changes there.
2. Configure a `/previews/` directory. The sample uses an authenticated HTTP `PUT` to
   upload a single HTML file and `DELETE` to remove it. Both accept a bearer token scoped
   to that directory. Public `GET` must return the original bytes with status 200.
   Disable caching and set an expiry for orphaned files in case a runner stops.
3. Add the host as a Site in [Goalwrighte Cloud](https://app.goalwrighte.com).
   Complete Origin proof for the host and keep that proof in place across deploys.
4. Open **Goals → Write a Goal** and paste [delivery.feature](delivery.feature)
   into **Gherkin scenario**. Save it signed out. It checks the pickup message
   on the [sample page](public/index.html).
5. Follow [Before you start](../../README.md#before-you-start) to get the Site id,
   Goal id and an expiring CI-only token limited to this Site.

## Connect GitHub Actions

1. Create a GitHub environment named `preview` with required reviewers. Review the
   workflow and PR before releasing secrets. If your plan or repository does not
   support required reviewers, keep the secrets out of the workflow until an
   equivalent human approval gate protects them. Use a trusted branch in the same repository.
2. Add the variables to the repository and the secrets to the protected `preview`
   environment. Keep the two tokens separate.

   | Name | Type | Value |
   | --- | --- | --- |
   | `PREVIEW_HOST` | Variable | Hostname alone, such as `staging.example.org` |
   | `GOALWRIGHTE_SITE` | Variable | Staging Site id |
   | `GOALWRIGHTE_GOAL` | Variable | Saved delivery Goal id |
   | `PREVIEW_TOKEN` | Secret | Upload and delete token for your host |
   | `GOALWRIGHTE_API_TOKEN` | Secret | Site-scoped CI token |

3. In a test repository, copy [public/index.html](public/index.html) to
   `public/index.html` and [preview.yml](preview.yml) to `.github/workflows/preview.yml`.
   Commit both files. The example reads the HTML directly from the PR head.
4. Open a pull request. The job builds the filename from the PR number, head SHA
   and workflow run id. It compares the public response with the committed file
   before starting the Goal. A stale page stops the job before it spends a Run.
5. Open **Checks → preview** and follow the Run link in the job summary. The page
   should show “Pickup is free at the Market Street store.” after **Store pickup**
   opens. Cleanup deletes only that workflow's page, even if the check fails.
   Confirm the URL returns 404.

For your own app, replace the upload and delete commands with your hosting tools.
Build PR code separately from steps holding deployment credentials. Deploy the exact
head SHA, check a build identifier at the public URL and pass that URL to `start-url`.
Keep links and assets under the build's path. Replace the delivery Goal with your own.

## Check a failure

Change the pickup message in the HTML on a new commit and keep the Goal unchanged.
The check should stay red. Inspect the [exit code](../../README.md#exit-codes) and
Run evidence. Exit 5 needs [a Member's judgment](../../README.md#the-red-job-and-the-re-run).
Re-running the same job restores the same page at the same URL, so the CLI can
find the earlier Run. A new commit gets its own URL.
