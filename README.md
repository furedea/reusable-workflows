# reusable-workflows

Reusable GitHub Actions workflows (`on: workflow_call`) shared by furedea repositories.

## Workflows in this repository

Shared workflows, called from other repositories (each has a section below):

- `ast-grep.yml`
- `claude-review.yml`
- `codex-review.yml`
- `gha-audit.yml`
- `dependency-review.yml`
- `nix-check.yml`
- `adr-lint.yml`
- `review-gate.yml` and `auto-merge.yml` (separate callers alongside `ci.yml`)
- `mutation-full.yml` and `mutation-diff.yml` (`mutation-full.yml` from a scheduled workflow instead of `ci.yml`)
- `release-pr.yml`
- `release-publish.yml`

Composite action, called as a step: `.github/actions/nix-setup` (see "nix-setup (composite action)" below).

Workflows for this repository only, not meant to be called from elsewhere:

- `ci.yml` exercises the shared CI workflows and `nix-setup`, runs the script tests, validates the auto-merge
    policy with the packaged CLI and gates merging on `all-green`.
- `release-please.yml` creates release PRs and `vX.Y.Z` tags by calling `release-pr.yml`.

Workflow file names use kebab-case, as GitHub Actions and release-please-action do (`ls-lint` enforces it).

## Linting and formatting in a calling repository

Formatters and the linters that need no project dependencies run in each repository's own treefmt, built from the
modules of [furedea/treefmt-config](https://github.com/furedea/treefmt-config) with the repository's `flake.lock`
nixpkgs. `nix-check.yml` runs them in CI by building the flake's `checks.formatting`, and prek runs them on
pre-commit. The `base` module carries the tools that every repository needs: nixfmt, statix, deadnix, ls-lint,
actionlint and zizmor's offline audits. No workflow of this repository runs them; `gha-audit.yml` runs only zizmor's
online audits.

This repository uses the same setup: `flake.nix` builds treefmt from the `base`, `docs` and `shell` modules, and
`prek.toml` runs `treefmt --fail-on-change --no-cache` on pre-commit and commitlint on commit-msg. The dev shell
installs the hooks with `prek install`.

## Calling a shared workflow

Call a shared workflow from another repository with a full commit SHA and the release tag as the comment:

```yaml
uses: furedea/reusable-workflows/.github/workflows/<name>.yml@<full-commit-sha> # vX.Y.Z
```

release-please tags every release of this repository as `vX.Y.Z`, and Renovate opens a pull request in each
caller that moves the pinned SHA and the comment to the new release.

Do not write `# main` in the comment. zizmor's `ref-version-mismatch` audit fails when the SHA is no longer the
commit that the comment names, so every time `main` moves, the `gha-audit` of every caller would break. A release
tag does not move, so nothing happens in the callers until the next release.

Releases are made by `release-please.yml`: on every push to `main` it opens or updates a release PR from the
Conventional Commits, and merging that PR creates the tag and the GitHub release. The settings are in `release-please-config.json` and
`.release-please-manifest.json`, the default names of release-please-action. The workflow signs in as a
GitHub App, so that the release PR triggers CI; a PR opened with `GITHUB_TOKEN` does not. The App needs the
Contents, Issues and Pull requests permissions (read and write) and must be installed on this repository, which
needs the variable `RELEASE_APP_CLIENT_ID` (the App's Client ID) and the secret `RELEASE_APP_PRIVATE_KEY`. The workflow mints a token for
this repository only with `actions/create-github-app-token`.

## ast-grep.yml

Runs the ast-grep rules of [furedea/agent-config](https://github.com/furedea/agent-config)
(`agents/hooks/lint/sgconfig.yml`) against the files that a pull request changes. The rules stay in agent-config, the
single source of truth of each rule (ADR-0021 there); the workflow checks agent-config out at a pinned commit and never
copies the rules. Model-judged rules (jev-lint) are not run: they need API keys and stay advisory (ADR-0020).

- **When it scans.** Only on `pull_request` events. In every other case the job succeeds without scanning, so callers
    need no `if`. There is no baseline file and no scan of the whole tree.
- **Which findings count.** ast-grep scans the whole checkout, and
    [reviewdog](https://github.com/reviewdog/reviewdog) keeps the findings on added or modified lines
    (`-filter-mode=added`) of the diff of the pull request, which it fetches from the API; a pure rename changes no
    line. The checkout of agent-config's rules, inside the workspace, is scanned too, and its findings are dropped
    because they are outside the diff. reviewdog compares the start line of a finding, so a finding on a function counts
    when its first line changed. Violations that already exist in untouched lines are neither reported nor gating, so
    the first run in a repository does not fail on old code.
- **What fails the job.** A finding with `severity: error`, the level that ADR-0021 lets block (a rule judges one
    local construct, and "a rule is either enabled as `error` or deleted"; the revision in furedea/agent-config#203).
    Findings of any other severity are annotations and do not fail the job. ast-grep's SARIF output carries the
    rule's `message` but not its `note`.
- **Not run.** A repository's own `sgconfig.yml` is not read; only the shared rules apply.

| Input              | Default                    | Meaning                                        |
| ------------------ | -------------------------- | ---------------------------------------------- |
| `agent-config-ref` | a full SHA of agent-config | Commit of agent-config whose rules are applied |

```yaml
jobs:
    ast-grep:
        uses: furedea/reusable-workflows/.github/workflows/ast-grep.yml@<full-commit-sha> # <ref>
        permissions:
            contents: read
            pull-requests: read
```

Add `ast-grep` to `all-green`'s `needs`. Renovate moves the default `agent-config-ref` (`customManagers`), so a new
release of this repository carries new rules; pass `agent-config-ref` to pin a different commit.

ast-grep is not pinned in this workflow: it is installed with
`nix run --inputs-from github:furedea/agent-config/<agent-config-ref> nixpkgs#ast-grep`, which resolves nixpkgs from
agent-config's `flake.lock` at that commit, so `agent-config-ref` is the only pin and CI runs the ast-grep that the
agent hooks run. reviewdog comes from the `NIXPKGS_REV` of the workflow, the nixpkgs revision that `adr-lint.yml` and
`ci.yml` use; Renovate moves the revision in the three files together.

The scan is `ast-grep scan --format sarif | reviewdog -f=sarif -reporter=github-pr-annotations -filter-mode=added
-fail-level=error`, the way reviewdog documents its use in GitHub Actions: it fetches the diff of the pull request
with the job's `github.token` (`REVIEWDOG_GITHUB_API_TOKEN`), which is why the job needs `pull-requests: read` besides
`contents: read`. The caller must grant both.

`ci.yml` calls the workflow on this repository's own pull requests; that run is its test.

## claude-review.yml

Reviews every same-repository pull request with Claude Code. It posts P0 to P3 findings as inline comments
and a summary comment. Findings do not fail the job; they stay as unresolved review threads, and the ruleset's
`required_review_thread_resolution` blocks the merge until they are resolved. The calling repository must set it
to `true`. The job fails only when the review itself fails (for example an expired token). Fork pull requests are skipped
because secrets are not passed to them. Pull requests opened by bots other than `furedea-agent` (for example
Renovate) are not reviewed, because the action rejects other bots. The workflow itself skips these cases, and
runs only for `pull_request` events, so callers need no `if`.

Call it from the `ci.yml` of another repository. Pin it to a full commit SHA, pass the secret, and add the job
to `all-green`'s `needs`:

```yaml
jobs:
    claude-review:
        uses: furedea/reusable-workflows/.github/workflows/claude-review.yml@<full-commit-sha> # <ref>
        permissions:
            contents: read
            pull-requests: write
        secrets:
            claude_code_oauth_token: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}

    all-green:
        if: always()
        needs: [claude-review]
        runs-on: ubuntu-latest
        permissions: {}
        steps:
            - name: Fail if any prerequisite did not succeed
              if: contains(needs.*.result, 'failure') || contains(needs.*.result, 'cancelled') || contains(needs.*.result, 'skipped')
              run: exit 1
```

The caller needs the repository secret `CLAUDE_CODE_OAUTH_TOKEN`.

## codex-review.yml

Asks the Codex GitHub connector to review every same-repository pull request, on open and on every push, and
waits for its result. Codex ignores review requests from bots and charges repository-wide automatic reviews to
credits, so the workflow posts `@codex review` with the repository owner's token; the review then runs on the
owner's ChatGPT plan. The job reads the `codex-review-state` that Codex records in its summary comment. It
succeeds once Codex has completed the review of the head commit, whether or not it left findings, and fails when
Codex reports a failure (for example usage limits), when no review arrives within 20 minutes, or when the request
fails. It skips the same pull requests as `claude-review.yml`.

Findings stay as unresolved review threads, and the ruleset's `required_review_thread_resolution` blocks the
merge until they are resolved. The calling repository must set it to `true`.

```yaml
jobs:
    codex-review:
        uses: furedea/reusable-workflows/.github/workflows/codex-review.yml@<full-commit-sha> # <ref>
        permissions: {}
        secrets:
            codex_review_token: ${{ secrets.CODEX_REVIEW_TOKEN }}
```

Add `codex-review` to `all-green`'s `needs`. The caller needs the repository secret `CODEX_REVIEW_TOKEN`: a
fine-grained token of the owner with only Pull requests read and write. In the Codex settings, keep the
repository's automatic review on "Follow personal preferences".

## gha-audit.yml

Audits the workflows with zizmor, including its online audits, which query GitHub (for example `ref-version-mismatch`
and `known-vulnerable-actions`). It takes no inputs. actionlint and zizmor's offline audits are not run here: they run
in the caller's treefmt (see "Linting and formatting in a calling repository").

```yaml
jobs:
    gha-audit:
        uses: furedea/reusable-workflows/.github/workflows/gha-audit.yml@<full-commit-sha> # <ref>
        permissions:
            actions: read
            contents: read
```

Add `gha-audit` to `all-green`'s `needs`.

## dependency-review.yml

Fails a pull request that adds a dependency with a vulnerability at or above `fail-on-severity` (default
`high`). The review runs only for `pull_request` events of public repositories; in every other case the
caller job still succeeds, so callers need no `if`.

```yaml
jobs:
    dependency-review:
        uses: furedea/reusable-workflows/.github/workflows/dependency-review.yml@<full-commit-sha> # <ref>
        permissions:
            contents: read
        with:
            fail-on-severity: high # optional
```

Add `dependency-review` to `all-green`'s `needs`.

## nix-check.yml

Runs `nix flake check -L` to build the runner's own checks, then `nix flake check --all-systems --no-build` to
evaluate every system's outputs without building other systems' checks on the Linux runner. It takes no inputs
and uses no cache, because a cold run takes 40 to 70 seconds; add a cache only when a repository gets slow.

```yaml
jobs:
    nix-check:
        uses: furedea/reusable-workflows/.github/workflows/nix-check.yml@<full-commit-sha> # <ref>
        permissions:
            contents: read
```

Add `nix-check` to `all-green`'s `needs`.

## adr-lint.yml

Checks the MADR ADRs of the calling repository. An ADR has no front matter: every ADR present is a decision in
force, and a decision that a newer ADR replaces is deleted (git keeps it). The rationale is in furedea/agent-config#293.
The checks run in this order, and the job fails at the first one that fails:

1. markdownlint-cli2 over `<adr-dir>/**/*.md` only, with the settings of the caller's `<adr-dir>/.markdownlint.yml`.
    This step adds no settings of its own: the caller's file carries everything, for example the MADR project's
    settings. Do not enable `MD043` there: it would apply to every ADR, including the old ones below `madr-from`, which
    the next step checks instead. markdownlint-cli2 uses the nearest config, so the file must be at
    `<adr-dir>/.markdownlint.yml` (a config in a parent directory is used only when that file is absent, with
    markdownlint's defaults otherwise). `tests/adr-lint/fixtures/valid/.markdownlint.yml` shows the MADR settings:

    ```yaml
    default: true
    MD013: false
    MD024: false
    ```

2. MD043 (the heading structure of MADR) over the ADRs numbered at or above `madr-from`, by a second markdownlint-cli2 run
    whose config is fixed in the workflow: only `MD043`, requiring a title, `## Context and Problem Statement`,
    `## Considered Options` and `## Decision Outcome` in that order, with other headings allowed between and after them
    (the optional sections of MADR). The caller's `.markdownlint.yml` is not merged into it. The step is skipped when no
    ADR qualifies. A repository whose old ADRs are not MADR-shaped sets `madr-from` to the number of its first MADR ADR.
3. `lychee --offline` over `<adr-dir>`: links between ADRs.
4. A shell check of the Markdown files directly in `<adr-dir>`, except `README.md`. It reports every violation, then
    fails:
    - the file name is `NNNN_<words>.md`: four digits, an underscore, then lowercase words joined by underscores;
    - no two files have the same number;
    - the file does not start with a front matter block (`---` on the first line); delete the block, and delete any
        ADR that this one replaced;
    - on a pull request, an ADR that the pull request adds does not use a number that any ADR file in
        `<adr-dir>` ever had in the history of the base commit, so the number of a deleted ADR is never reused. Only a
        rename that git detects at 90% similarity or more and that keeps the number is exempt; deleting an ADR and adding another with its
        number is a reuse, and so is a rename edited so much that git no longer sees it as one. The whole history is
        followed, including merged side branches. This check is skipped on push events.

Anything that does not match the fixed shape is a violation; nothing is interpreted (no other ADR formats).

```yaml
jobs:
    adr-lint:
        uses: furedea/reusable-workflows/.github/workflows/adr-lint.yml@<full-commit-sha> # <ref>
        permissions:
            contents: read
        with:
            adr-dir: docs/adr # optional
            madr-from: 1 # optional
```

| Input       | Default    | Meaning                                                                     |
| ----------- | ---------- | --------------------------------------------------------------------------- |
| `adr-dir`   | `docs/adr` | Directory of the ADRs: a canonical repository-relative path (see below)     |
| `madr-from` | `1`        | Number of the first ADR checked for the MADR headings; `1` checks every ADR |

`adr-dir` must be a canonical repository-relative path, the form that git prints: not empty or absolute, no `.` or
`..` component (so no `./docs/adr` and not `.` for the repository root), no `//` and no trailing `/`. The job
fails with an error on any other spelling, before any step that uses it runs (right after the two checkouts, because the
validation is one of the checked-out scripts), instead of normalizing it.

Add `adr-lint` to `all-green`'s `needs`. The job checks out the caller's repository, then the scripts in
`scripts/adr-lint` of this repository at the commit of the called workflow (`job.workflow_repository` at
`job.workflow_sha`) into the hidden directory `.adr-lint-scripts`, so the scripts always match the workflow that
calls them. This needs this repository to stay readable by the callers' `GITHUB_TOKEN`, that is, public. The
markdownlint settings come from the caller. On pull requests the job fetches the full history to find
the numbers that the base commit has used.

`ci.yml` calls `adr-lint.yml` on the conforming fixtures in `tests/adr-lint/fixtures`, which proves that the workflow
runs end to end, and runs the bats tests in `tests/adr-lint`, which run the scripts of `scripts/adr-lint` on generated
repositories: a passing and a failing case for each condition above. Its `nix-check` job runs shellcheck and shfmt on
the scripts through the flake's treefmt (`checks.formatting`).

`.github/actionlint.yaml` ignores actionlint's "property is not defined" error for `job.workflow_repository` and
`job.workflow_sha` in `adr-lint.yml`: actionlint 1.7.12, which this repository's treefmt runs from the nixpkgs of
`flake.lock`, does not know these documented properties (rhysd/actionlint#707, #757). Remove the file once actionlint
does.

## review-gate.yml and auto-merge.yml

Pin both callers to the same reviewed release. They use [config/auto_merge.json](config/auto_merge.json)
and helpers from the commit defining the reusable job. Neither checks out the caller's code or consumes
artifacts from a PR. The optional `config-path` selects a relative JSON file in that same commit.
Keep the caller workflows, approver and App credentials under trusted control.

### Review gate

Add `.github/workflows/review-gate.yml` alongside CI. The optional `approver` input selects the trusted
GitHub login without `@` and defaults to `github.repository_owner` when omitted or empty (for example on a
personal account; set the repository variable `REVIEW_APPROVER` to override it on an organization repository).
The optional `pull-request-number` overrides the number from the PR or review event.

```yaml
name: Review gate

on:
  pull_request:
    types: [opened, reopened, synchronize, edited, labeled, unlabeled, ready_for_review, converted_to_draft]
  pull_request_review:
    types: [submitted, dismissed]

permissions: {}

jobs:
  review-gate:
    uses: furedea/reusable-workflows/.github/workflows/review-gate.yml@<full-commit-sha> # vX.Y.Z
    permissions:
      actions: write
      contents: read
      pull-requests: read
      statuses: write
    with:
      approver: ${{ vars.REVIEW_APPROVER }} # optional; falls back to github.repository_owner when unset
```

When upgrading, grant `statuses: write` to the caller job. The gate posts the `auto-merge / reason` commit status
on the inspected PR head. The PR merge box shows who approved the change, which kind qualified for auto-merge,
or why the gate blocked it. The description is limited to 140 characters. Follow the status link to the Actions
run summary for the full table of blocking reasons. If the post fails (for example on a fork PR with a read-only
token), the job warns and still writes the summary, applies the gate verdict and handles reruns as usual. Keep
this status informational.

Require `review-gate / review-gate` and `all-green` independently in the base branch ruleset. Confirm the check
names and publisher in the caller before changing its approval rules. A review reruns only the gate; when a
`pull_request_review` event changes the verdict on a commit whose `pull_request` run disagrees, the job requests a
rerun of that `pull_request` run so the prior failed check run turns green in place without a bypass (on fork pull
requests GitHub downgrades `GITHUB_TOKEN` to read-only, so the rerun step warns without failing a passing review
and the prior `pull_request` run can be rerun manually). It uses the
Actions token and accepts either the named reviewer's current approval on the exact head or static eligibility
under the shared policy. It never waits for checks or mergeability. For example, an approved `feat:` PR can pass
the gate and still needs a manual merge.

### Auto-merge

Install the auto-merge GitHub App on the caller. Grant Contents and Pull requests write access and Checks
and Commit statuses read access. Set the repository variable `AUTO_MERGE_APP_CLIENT_ID` and secret
`AUTO_MERGE_APP_PRIVATE_KEY`. Put this caller in `.github/workflows/auto-merge.yml` on the default branch.
Match the two workflow names to the callers' `name` fields.

```yaml
name: Auto-merge

on:
  workflow_run:
    workflows: [CI, Review gate]
    types: [completed]

permissions: {}

jobs:
  auto-merge:
    if: >-
      github.event.workflow_run.conclusion == 'success' &&
      (github.event.workflow_run.event == 'pull_request' ||
       github.event.workflow_run.event == 'pull_request_review')
    uses: furedea/reusable-workflows/.github/workflows/auto-merge.yml@<full-commit-sha> # vX.Y.Z
    permissions: {}
    with:
      app-client-id: ${{ vars.AUTO_MERGE_APP_CLIENT_ID }}
    secrets:
      app_private_key: ${{ secrets.AUTO_MERGE_APP_PRIVATE_KEY }}
```

The reusable workflow serializes runs per repository. An explicit `pull-request-number` inspects only that
PR. On `workflow_run`, it prioritizes PRs associated with the run (or open PRs matching `head-sha`,
defaulting to the run's head SHA) and then sweeps remaining open non-draft PRs in ascending number order,
stopping as soon as a PR merges. That way a pending run superseded by repository-wide concurrency cannot
strand another eligible PR, while `--update-next-behind` advances the next behind candidate cleanly. No
open candidates is a no-op.

The [pinned CLI](https://github.com/furedea/agent-platform/blob/v0.7.1/docs/auto_merge.md)
fetches the current head and rechecks the policy, change limits, required checks, unresolved threads and
mergeability. Only qualifying docs, test and Renovate PRs can merge. Renovate also needs a
successful `dependency-review`. The `no-auto-merge` label blocks automatic merging. A successful invocation
can report `blocked` or `pending`. Only `merged` confirms a squash merge at the inspected SHA.
The CLI can update a behind branch and, after a merge, at most one other eligible behind PR on the
same base. Renovate handles its own rebases. A short-lived App token scoped to the caller lets these
updates trigger PR CI and merges trigger base-branch push workflows.

Both jobs download the static Linux `gh-auto-merge` release binary from `furedea/agent-platform`
(`v0.7.1`) and verify its pinned SHA-256 checksum and archive contents in
`scripts/auto-merge/install_cli.sh` before running it, so neither job needs Nix or Actions caching.
To stop automatic merges immediately, disable the auto-merge caller. To change policy for pinned callers,
release the edited policy and update their pins.

## mutation-full.yml and mutation-diff.yml

Mutation testing of the caller's code with the tool of its language, which the caller's repository provides (the
furedea templates ship it). Both workflows take the same inputs; the tool runs in `working-directory` behind the words of
`command-prefix`:

| `language`   | Tool          | `mutation-full.yml`                                  | `mutation-diff.yml`                              |
| ------------ | ------------- | ---------------------------------------------------- | ------------------------------------------------ |
| `python`     | mutmut 3      | `mutmut run`                                         | the same, with the mutants of the changed files  |
| `rust`       | cargo-mutants | `cargo mutants --output <dir>`                       | the same, with `--in-diff <diff of the PR>`      |
| `go`         | gremlins      | `gremlins unleash --output <file>`                   | `gremlins unleash --output <file> --diff HEAD^1` |
| `typescript` | StrykerJS     | `stryker run --incremental --incrementalFile <file>` | the same, with `--mutate <changed files>`        |

Stryker's incremental file, always `reports/stryker-incremental.json` in `working-directory` (Stryker's default, passed
explicitly so that a different `incrementalFile` in the caller's config cannot move it), is only where the jobs read
Stryker's result: every run starts without one.

**`mutation-full.yml`** mutates the whole code base, on every event that calls it, so call it from a scheduled workflow.
It files the undetected mutants (survived, missed or lived, and those that no test covers) in one Issue: the oldest Issue
that github-actions opened with the workflow's marker (`<!-- furedea/reusable-workflows mutation-full <language>
<working-directory> -->`) in its body. A run with undetected mutants replaces its body, reopening it when it was closed,
or opens it with the title `Surviving mutants: <language>` (and ` in <working-directory>` when that is not `.`); a run
without any closes it. When the tool fails, or exits 0 without leaving its result file (a wrong `working-directory`,
say), the job fails and leaves the Issue as it was.
cargo-mutants' exit statuses for missed mutants (2) and timeouts (3) are results, not failures.

**`mutation-diff.yml`** runs only for `pull_request` events of the same repository that Dependabot did not open (the
token of a fork's or of Dependabot's pull request cannot comment) and posts the result as one comment, which later
runs update in place. A failure of the tool is reported in the comment and does not fail the job, and the job is not
meant to be required: do not add it to `all-green`. It starts from a clean state, with no result of an earlier run, and
mutates only what the pull request changes. The checkout is the merge commit, and its first parent (`HEAD^1`) is the
base, so the change is the pull request's against the current base branch:

- `rust` and `go`: the lines that the pull request changes. For `rust`, the diff names the files relative to the
    Cargo workspace that holds `working-directory`, as `--in-diff` expects.
- `python` and `typescript`: the mutants in the source files that the pull request adds or changes; the comment
    counts and lists those files only. For `python` these are the changed `.py` files other than tests (`test_*.py`,
    `*_test.py`, `conftest.py`), passed to `mutmut run` as the patterns of their mutants' names (mutmut names a mutant
    after its module path, without a leading `src.`); mutmut still runs the whole test suite once to see which tests
    cover what. For `typescript` these are the changed TypeScript and JavaScript files other than tests (`*.test.*`,
    `*.spec.*`, files in `test/`, `tests/` or `__tests__/`), declarations (`*.d.ts`) and config files (`*.config.*`).
    A pull request that changes only tests, or only other files, tests no mutant; the weekly run covers them.

The pull request's code runs only in the `mutate` job, which has `contents: read`. The job that posts runs only this
repository's scripts, with the report as data in an environment variable.

| Input               | Default                   | Meaning                                                                  |
| ------------------- | ------------------------- | ------------------------------------------------------------------------ |
| `language`          | (required)                | `python`, `rust`, `go` or `typescript`                                   |
| `command-prefix`    | (required)                | Words before the tool's command, split on whitespace (no shell quoting)  |
| `setup-command`     | `""`                      | Shell command run in `working-directory` before the tool, when not empty |
| `working-directory` | `.`                       | Directory of the project, relative to the repository root                |
| `timeout-minutes`   | `180` (full), `60` (diff) | Time limit of the job that runs the tool                                 |

The prefixes for the furedea templates, which run the tools from the flake's dev shell:

| `language`   | `command-prefix`                        | `setup-command`                                        |
| ------------ | --------------------------------------- | ------------------------------------------------------ |
| `python`     | `nix develop --command uv run --locked` |                                                        |
| `rust`       | `nix develop --command`                 |                                                        |
| `go`         | `nix develop --command go tool`         |                                                        |
| `typescript` | `nix develop --command pnpm exec`       | `nix develop --command pnpm install --frozen-lockfile` |

A scheduled `mutation.yml` for the full run, and a job in `ci.yml` for pull requests:

```yaml
name: Mutation testing

on:
    schedule:
        - cron: "0 18 * * 0" # weekly
    workflow_dispatch:

permissions: {}

jobs:
    mutation-full:
        uses: furedea/reusable-workflows/.github/workflows/mutation-full.yml@<full-commit-sha> # <ref>
        permissions:
            contents: read
            issues: write
        with:
            language: python
            command-prefix: nix develop --command uv run --locked
```

```yaml
jobs:
    mutation-diff:
        uses: furedea/reusable-workflows/.github/workflows/mutation-diff.yml@<full-commit-sha> # <ref>
        permissions:
            contents: read
            pull-requests: write
        with:
            language: python
            command-prefix: nix develop --command uv run --locked
```

The jobs read the result files of the tools: cargo-mutants' `mutants.out/outcomes.json` and `missed.txt`, the JSON
report of gremlins, Stryker's incremental file (the mutation-testing-report-schema format), and mutmut's
`mutants/**/*.meta`, which is mutmut's internal state (its exit codes map to statuses as mutmut's `status_by_exit_code`
does). The diff run also relies on how mutmut names mutants and on its message when no pattern names a mutant (a
completed run, not a failure). A new major version of mutmut may need a change here.

Like `adr-lint.yml`, both workflows check out the scripts of `scripts/mutation` at the commit of the called workflow
into `.mutation-scripts`, and `.github/actionlint.yaml` ignores actionlint's error about `job.workflow_repository` and
`job.workflow_sha` in them. The bats tests in `tests/mutation` run the scripts on the result files of real runs of
cargo-mutants 27.1.0, mutmut 3.9.0 and StrykerJS 10.1.1 in `tests/mutation/fixtures` (gremlins' file is written after
the JSON format of gremlins 0.8.0), and on a fake `gh`.

## release-pr.yml and release-publish.yml

Together they release a repository with release-please, draft releases and immutable releases. A caller's
`release.yml` runs on every push to `main`, in three jobs. The workflows only draft, attest and publish; the
releases become immutable only when the caller enables the repository setting "Enable release immutability"
(Settings > General > Releases). Enable it before the first release.

1. `release-pr` (`release-pr.yml`) opens or updates the release PR. When the PR is merged it creates the tag and a
    **draft** release, and outputs `release_created` and `tag_name`.
2. `build` (the caller's own job) builds the artifacts on the tag and uploads them as one workflow artifact.
3. `release-publish` (`release-publish.yml`) checks that the tag points to the commit of the run and that the
    release is still a draft, attests every file of the artifact, uploads the files to the draft and publishes it.

The build stays in the caller because each repository builds differently; only the release steps are shared.
The files in the artifact are exactly the release assets: put checksums and every other asset there too. The
artifact must be flat, with regular files only, no subdirectories and no hidden files (upload-artifact drops hidden
files unless `include-hidden-files` is set, and `release-publish.yml` would skip them), because each entry is attested and passed to
`gh release upload` as an asset (upload-artifact keeps the directories below a wildcard, so `dist/*` must match
files, not directories). The
attestation is signed by `release-publish.yml` at the pinned SHA, which is the builder identity to verify.

```yaml
name: Release

on:
    push:
        branches:
            - main
    workflow_dispatch: # recovery of a stuck draft, run on the tag itself
        inputs:
            tag_name:
                description: Draft release tag to build and publish; run this workflow on the same tag
                required: true
                type: string

permissions: {}

concurrency:
    group: release-${{ github.repository }}
    cancel-in-progress: false

jobs:
    release-pr:
        if: github.event_name == 'push'
        uses: furedea/reusable-workflows/.github/workflows/release-pr.yml@<full-commit-sha> # <ref>
        permissions: {}
        with:
            app-client-id: ${{ vars.RELEASE_APP_CLIENT_ID }}
        secrets:
            app_private_key: ${{ secrets.RELEASE_APP_PRIVATE_KEY }}

    build:
        needs: release-pr
        if: ${{ !cancelled() && (needs.release-pr.outputs.release_created == 'true' || github.event_name == 'workflow_dispatch') }}
        runs-on: ubuntu-24.04
        timeout-minutes: 20
        permissions:
            contents: read
        steps:
            - uses: actions/checkout@<full-commit-sha> # <ref>
              with:
                  persist-credentials: false
                  ref: ${{ needs.release-pr.outputs.tag_name || inputs.tag_name }}
            # ... build and test, writing the release assets to dist/ ...
            - uses: actions/upload-artifact@<full-commit-sha> # <ref>
              with:
                  name: release-artifacts
                  path: dist/*
                  if-no-files-found: error

    release-publish:
        needs: [release-pr, build]
        if: ${{ !cancelled() && needs.build.result == 'success' }}
        uses: furedea/reusable-workflows/.github/workflows/release-publish.yml@<full-commit-sha> # <ref>
        permissions:
            contents: write
            id-token: write
            attestations: write
        with:
            tag-name: ${{ needs.release-pr.outputs.tag_name || inputs.tag_name }}
```

`release-publish.yml` stops when the tag does not point to the commit of the run. This happens when the
release PR's merge commit is not the commit of the run that creates the tag: concurrency keeps only one pending run
per group, so a later push can cancel the run of the merge commit, and the next run then tags the merge commit
while `GITHUB_SHA` is the later one. Re-running the job does not help. Recover the draft by dispatching the
workflow on the tag itself, which makes `GITHUB_SHA` the tagged commit (`workflow_dispatch` in the example):

```bash
gh workflow run release.yml --ref vX.Y.Z -f tag_name=vX.Y.Z
```

The attestation step needs a public repository, or GitHub Enterprise Cloud for a private or internal one
([attest-build-provenance](https://github.com/actions/attest-build-provenance#usage)). On GitHub Free, Pro or Team,
a private repository cannot use `release-publish.yml`.

The caller's release-please config must set `"draft": true` and `"force-tag-creation": true` on the package.
Without `draft`, release-please publishes the release at once and `release-publish.yml` stops at its draft check.
Without `force-tag-creation`, GitHub creates no git tag for a draft, so the `build` checkout of the tag and the
tag check of `release-publish.yml` both fail.

Only a single package at the root path (`"."`) is supported. For any other path, or for several packages,
release-please emits path-prefixed outputs (`<path>--release_created`), which `release-pr.yml` does not expose, so
the release would stay a draft.

`release-pr.yml` takes `config-file` and `manifest-file` (defaults `release-please-config.json` and
`.release-please-manifest.json`); `release-publish.yml` takes `artifact-name` (default `release-artifacts`).

The release GitHub App, not `GITHUB_TOKEN` or a personal access token, opens the release PR, so that it triggers
CI. The caller needs the variable `RELEASE_APP_CLIENT_ID` and the secret `RELEASE_APP_PRIVATE_KEY`, and the App
must be installed on the repository with Contents, Issues and Pull requests permissions (read and write).

## nix-setup (composite action)

`.github/actions/nix-setup` installs Nix (`install-nix-action`, the same pinned SHA as `nix-check.yml`) and restores
the Nix store cache (`cache-nix-action`). Use it in a job that runs the repository's tools from its flake dev shell, so
that CI and a local shell use the versions in `flake.lock`.

The cache key is `<key-prefix>-<runner.os>-<runner.arch>-<hash of every .nix file and every flake.lock>`, so a change to a
file that `flake.nix` imports also changes the key (the action saves only when the exact key is absent). On a miss, the
newest cache with the same prefix, OS and architecture is restored and only the difference is built. The store is
garbage-collected to 5 GiB before it is saved, so that it stays below GitHub's 10 GiB cache quota per repository.

| Input        | Default                       | Meaning                                                                                                 |
| ------------ | ----------------------------- | ------------------------------------------------------------------------------------------------------- |
| `key-prefix` | `nix`                         | Prefix of the cache key; use a different one for jobs whose store content differs                       |
| `save`       | `github.event_name == 'push'` | Save the cache at the end of the job; pull requests only restore (a pull request cache is not reusable) |

Jobs of one workflow that share a key race to save it, and only one wins. Pass `save: false` to every job but one
if the saving job should be a fixed one.

```yaml
defaults:
    run:
        shell: nix develop --command bash -eo pipefail {0}

jobs:
    test:
        runs-on: ubuntu-24.04
        timeout-minutes: 20
        permissions:
            contents: read
        steps:
            - uses: actions/checkout@<full-commit-sha> # <ref>
              with:
                  persist-credentials: false

            # `defaults.run.shell` applies to `run` steps only, so this step needs no Nix yet.
            - uses: furedea/reusable-workflows/.github/actions/nix-setup@<full-commit-sha> # <ref>

            - run: pytest
```

Pin the action to a full commit SHA like the workflows. The dev shell must exist for the runner's system
(`x86_64-linux`).

`nix-check.yml` does not use it: a reusable workflow resolves `./.github/actions/...` in the caller's repository, and
a pinned `furedea/reusable-workflows/...@<sha>` cannot name its own release.

## Pinned tool versions

Every tool these workflows run is pinned so that its content cannot change, not only its version string.
Renovate updates each pin through the `customManagers` in `renovate.json`:

- `ast-grep.yml` (reviewdog only), `adr-lint.yml` and `ci.yml` (bats): one nixpkgs revision in the job env
    `NIXPKGS_REV` (the same value in all three files). It provides reviewdog, markdownlint-cli2, lychee and bats, and
    a nixpkgs revision fixes every input by hash. The tools are run with `nix run` from this revision instead of a
    release asset download, because a release asset is not checksum-verified and can be replaced. Renovate moves the
    revision in all three files to the head of `nixos-unstable` in one pull request.
- `mutation-full.yml` and `mutation-diff.yml` run the caller's tools, which the caller pins (for example in its
    `flake.lock`, `uv.lock`, `go.mod` or `pnpm-lock.yaml`).
- `gha-audit.yml`: zizmor `version: 1.32.0`. The pinned SHA of `zizmor-action` carries a lockfile with hashes, so
    this version fixes the content of zizmor as well.
- Nix and the Claude CLI are pinned by the SHA of the action that installs them (`install-nix-action` v31.11.3
    installs Nix 2.35.4, `claude-code-action` v1.0.268 installs Claude CLI 2.1.318). They move up together with the
    action when Renovate updates it.
- `runs-on: ubuntu-24.04` in every workflow instead of `ubuntu-latest`. GitHub provides the two newest Ubuntu
    LTS releases, and its `ubuntu-latest` migration notice advises pinning 24.04. `ubuntu-26.04` is not used because
    actionlint 1.7.12, the version in the nixpkgs of the callers' and this repository's `flake.lock`, does not know
    the label (furedea/reusable-workflows#17).
