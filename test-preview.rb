# Run the sample's actual shell steps against a fake HTTPS host. No tokens or network.
require "yaml"
require "tmpdir"
require "fileutils"
require "json"

Dir.chdir(__dir__)
sample = "examples/preview"
raise "missing preview guide link" unless File.read("README.md").include?("(#{sample}/README.md)")
Dir.chdir(sample)
File.read("README.md").scan(/\]\(([^)]+)\)/).flatten.each do |link|
  next if link.start_with?("https://")
  file, anchor = link.split("#", 2)
  page = File.read(file.empty? ? "README.md" : file)
  next unless anchor
  headings = page.scan(/^#+ (.*)$/).flatten.map { |h| h.downcase.gsub(/[^a-z0-9 -]/, "").tr(" ", "-") }
  raise "missing guide link #{link}" unless headings.include?(anchor)
end
raise "Goal files differ" unless File.read("delivery.md") == File.read("delivery.feature")
workflow = YAML.safe_load(File.read("preview.yml"))
job = workflow.fetch("jobs").fetch("preview")
# Psych may parse an unquoted on key as the boolean true.
raise "wrong event" unless (workflow["on"] || workflow[true]) == "pull_request"
raise "missing preview environment" unless job["environment"] == "preview"
steps = job.fetch("steps")
head = '${{ github.event.pull_request.head.sha }}'
url = job.fetch("env").fetch("PREVIEW_URL")
raise "preview must be unique to the revision and run" unless url.include?(head) && url.include?('${{ github.run_id }}')
raise "checkout must use the PR head" unless steps.fetch(1).fetch("with").fetch("ref") == head
[["true", "preview.example.org", true], ["false", "preview.example.org", false],
 ["true", "bad.example.org/path", false]].each do |same, host, expected|
  ok = system({"SAME_REPO" => same, "HOST" => host}, "bash", "-euo", "pipefail",
              "-c", steps.first.fetch("run"), out: File::NULL)
  raise "wrong guard result for #{same}, #{host}" unless ok == expected
end
deploy, check, cleanup = steps.last(3)
# Check the intended destinations and catch additional references at any scope.
[deploy, cleanup].each do |step|
  raise "missing preview token" unless step.dig("env", "PREVIEW_TOKEN") == '${{ secrets.PREVIEW_TOKEN }}'
end
raise "missing CI token" unless check.dig("with", "api-token") == '${{ secrets.GOALWRIGHTE_API_TOKEN }}'
refs = JSON.generate(workflow).scan(/secrets\.([A-Z_]+)/i)
raise "unexpected secret use" unless refs.flatten.sort == %w[GOALWRIGHTE_API_TOKEN PREVIEW_TOKEN PREVIEW_TOKEN]
inputs = YAML.safe_load(File.read("../../action.yml")).fetch("inputs")
raise "unknown action input" unless (check.fetch("with").keys - inputs.keys).empty?
raise "wrong URL" unless check["with"]["start-url"] == '${{ env.PREVIEW_URL }}'
raise "cleanup must run even on failure" unless cleanup["if"] == "always() && steps.deploy.outputs.upload == 'started'"
raise "test must gate the job" if check["continue-on-error"]

Dir.mktmpdir do |dir|
  FileUtils.cp_r("public", dir)
  Dir.chdir(dir) do
    system("git", "init", "-q", exception: true)
    system("git", "add", "public/index.html", exception: true)
    system("git", "-c", "user.name=Test", "-c", "user.email=test@example.org", "-c", "commit.gpgSign=false", "commit", "-qm", "PR head", exception: true)
  end
  env = {"PATH" => "#{dir}:#{ENV.fetch("PATH")}", "RUNNER_TEMP" => dir,
         "PREVIEW_URL" => "https://staging.example.org/previews/42-abc.html",
         "PREVIEW_TOKEN" => "test-only", "GITHUB_OUTPUT" => "#{dir}/output"}
  File.write("#{dir}/curl", <<~'SH')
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
  File.chmod(0755, "#{dir}/curl")
  File.write("#{dir}/sleep", "#!/bin/sh\nexit 0\n")
  File.chmod(0755, "#{dir}/sleep")
  rejected = env.merge("PUT_STATUS" => "403", "STALE" => "no")
  if system(rejected, "bash", "-euo", "pipefail", "-c", deploy.fetch("run"), chdir: dir, out: File::NULL)
    raise "rejected upload passed"
  end
  raise "unexpected upload failure" unless File.read("#{dir}/log") == "PUT\n" && File.read(env["GITHUB_OUTPUT"]).strip == "upload=started"
  {"404" => true, "503" => false}.each do |code, expected|
    ok = system(env.merge("DELETE_STATUS" => code), "bash", "-euo", "pipefail", "-c", cleanup.fetch("run"), chdir: dir, out: File::NULL)
    raise "wrong cleanup result for #{code}" unless ok == expected
  end
  [["no", "200"], ["yes", "200"], ["no", "503"]].each do |stale, status|
    File.write("#{dir}/log", "")
    File.write(env["GITHUB_OUTPUT"], "")
    ok = system(env.merge("STALE" => stale, "GET_STATUS" => status), "bash", "-euo", "pipefail", "-c", deploy.fetch("run"), chdir: dir, err: "#{dir}/err")
    raise "readiness result for stale=#{stale}" unless ok == (stale == "no" && status == "200")
    raise "cleanup not armed" unless File.read(env["GITHUB_OUTPUT"]).strip == "upload=started"
    raise "unexpected failure" if !ok && !File.read("#{dir}/err").include?("did not serve")
    system(env, "bash", "-euo", "pipefail", "-c", cleanup.fetch("run"), chdir: dir, exception: true)
    raise "wrong preview lifecycle" unless File.read("#{dir}/log").match?(/\APUT\n(GET\n)+DELETE\n\z/)
  end
end
puts "ok: preview workflow checks the deployed bytes and removes the preview"

# Exercise the standalone verdict without invoking a model or reading provider keys.
Dir.mktmpdir do |dir|
  File.write("#{dir}/run_goal", <<~'SH')
    #!/bin/sh
    [ "$1" = run ] && [ -f "$2" ] && [ "$3" = --url ] && [ "$4" = "$URL" ] || exit 2
    shift 4
    [ "$*" = "--non-interactive --max-steps 10 --timeout 2m --verify-completion --debug" ] || exit 2
    echo "$RESULT"
    exit "${FAKE_RUN_EXIT:-0}"
  SH
  File.chmod(0755, "#{dir}/run_goal")
  url = "http://127.0.0.1:8080/"
  message = "Pickup is free at the Market Street store."
  raise "sample page missing message" unless File.read("public/index.html").include?(message)
  good = {status: "completed_unverified", url: url, browser_errors: {count: 0},
          model_verification: {verdict: "complete", evidence: {"page-text" => {text: message}}}}
  env = {"PATH" => "#{dir}:#{ENV.fetch("PATH")}", "URL" => url,
         "RESULT" => JSON.generate(results: [good]), "FAKE_RUN_EXIT" => "3"}
  system(env, "sh", "local.sh", url, out: File::NULL, err: File::NULL)
  raise "runner error lost" unless $?.exitstatus == 3
  [{}, {status: "incomplete"}, {url: "http://elsewhere/"}, {browser_errors: {count: 1}}, {model_verification: nil},
   {model_verification: good[:model_verification].merge(verdict: "incomplete")},
   {model_verification: {verdict: "complete", evidence: {}}}].each do |change|
    env = {"PATH" => "#{dir}:#{ENV.fetch("PATH")}", "URL" => url,
           "RESULT" => JSON.generate(results: [good.merge(change)])}
    ok = system(env, "sh", "local.sh", url, out: File::NULL, err: File::NULL)
    raise "wrong local verdict for #{change}" unless ok == change.empty?
  end
end
puts "ok: standalone check requires the right page, message and clean browser evidence"
