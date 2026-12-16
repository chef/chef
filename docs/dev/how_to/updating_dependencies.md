# Updating Dependencies

If you want to change our constraints (change which packages and versions we accept in the chef), there are several places to do so:

* [Gemfile](../../../Gemfile) and [Gemfile.lock](../../../Gemfile.lock):  All gem version constraints (update with `bundle update`)
* habitat/plan.sh and habitat/plan.ps1: pinned package build and runtime dependency configuration for Habitat builds.

In order to update everything, run `rake dependencies`.  Note that the [Gemfile.lock](Gemfile.lock) pins Windows platform gems, and to fully regenerate the lockfile, you must use the following commands, or run `rake dependencies:update_gemfile_lock`:

```bash
bundle lock --update --add-platform ruby x64-mingw32 x86-mingw32
```

## GitHub Actions dependencies

`.github/workflows/actions.lock` pins the direct and transitive action dependencies
of `danger.yml`, `workflow-change-guard.yml`, `windows-fips.yml`,
`selfhosted-linux-fips.yml`, `macos_verify.yml`, `kitchen.yml`, and their supporting
`verify-actions-lock.yml` workflow. Other existing workflows are not onboarded.
Never edit the lockfile by hand.

From the repository root, install the GitHub CLI extension if it is missing:

```bash
gh extension install github/gh-actions-lock
```

Regenerate after changing action dependencies in an onboarded workflow:

```bash
gh actions-lock \
  .github/workflows/danger.yml \
  .github/workflows/workflow-change-guard.yml \
  .github/workflows/windows-fips.yml \
  .github/workflows/selfhosted-linux-fips.yml \
  .github/workflows/macos_verify.yml \
  .github/workflows/kitchen.yml \
  .github/workflows/verify-actions-lock.yml
```

Verify the same scope without writing changes:

```bash
gh actions-lock --verify \
  .github/workflows/danger.yml \
  .github/workflows/workflow-change-guard.yml \
  .github/workflows/windows-fips.yml \
  .github/workflows/selfhosted-linux-fips.yml \
  .github/workflows/macos_verify.yml \
  .github/workflows/kitchen.yml \
  .github/workflows/verify-actions-lock.yml
```

The read-only `verify-actions-lock` workflow checks this scope on every PR and
push to `main`. It does not execute the checked-out application or build scripts.
Do not omit the paths: an unscoped command would onboard or require coverage for
unrelated workflows. To onboard another workflow, deliberately extend both command
lists and the verification workflow together.

Review the full generated diff, including rewritten `uses:` versions. Check each
changed `commit` as a code change; investigate any changed `owner_id` or `repo_id`.
The existing GitHub Actions Dependabot configuration maintains entries for
onboarded workflows, but does not onboard new workflows.

For moved refs, review the upstream history before using `--relock` to advance a
pin. Never use `--accept-moved` in automation. An offline `--verify-local` check can
check coverage, but cannot replace online `--verify` provenance checks.

### Reusable guard rollout

Action lockfiles do not pin reusable workflow calls (`jobs.<job_id>.uses`). The
four build/test workflows still reference
`chef/chef/.github/workflows/workflow-change-guard.yml@main` during onboarding.
After the guard's lockfile coverage has been merged, replace those four references
with the full 40-character SHA of that reviewed `chef/chef` commit. Confirm that
the selected revision contains both the intended guard and its lockfile entry;
pinning an older revision without a lockfile does not complete onboarding.

Review future guard SHA updates the same way, including source lockfile coverage.
Until Dependabot's handling of these updates has been verified, maintain this
invariant manually. Do not activate lockfile enforcement until the staged guard
pinning is complete.

### Administrative follow-up

These are separate administrator actions, not changes made by generating the
lockfile:

* Confirm effective event/actor restrictions and allowlists at every policy level.
  Locked workflows are evaluated against commit SHAs, not tag-only allowlist
  entries. Confirm runner support before enforcing the lockfile.
* Target only the six selected workflows when piloting **Require lockfile** in
  Evaluate mode, where available. Review policy insights and verify reusable
  guard source coverage before switching to Active. Do not enforce this policy
  across workflows that have not been onboarded.
* Consider requiring the new verifier check while retaining existing required
  checks, including `allchecks`. Existing CODEOWNERS provides review routing;
  explicit lockfile ownership and mandatory code-owner approval are separate
  policy decisions.
* Require disposable, isolated FIPS runners before a broader safe rollout of
  privileged PR workloads. Runner names and cleanup scripts do not prove
  ephemerality or network isolation.

### Security boundary

Dependency locking does not make execution of PR code with secrets safe. The
existing guard requests approval only for workflow/Expeditor changes, not for
every executable PR change. The secret-bearing build/test workflows and their
PR execution model remain unchanged; redesigning that trust boundary is separate
work.

The action lockfile does not lock Danger's `npm install js-yaml`, Habitat installer
downloads or packages, Docker base images, runner images, or application
dependencies. Review these inputs separately. Local CLI checks do not establish
end-to-end Windows, macOS, FIPS, Kitchen, or GitHub policy behavior.
