# ADR-011: Develop Branch and Release Planning Branches

## Status

Accepted

## Date

2026-12-23

## Context

`main` ships releases. A `publish/*` branch bumps the version, updates the changelog and re-signs files (ADR-008), and the merge is tagged. There was no place to plan and build the next release (N+1) and the one after it (N+2) without touching `main`. Check changes (workflows and `Scripts/`) also had no place to be tested before reaching `main`.

## Decision

Add a long-lived `develop` branch, created from `main`, and plan releases as branches off `develop`.

| Branch | Created from | Purpose |
|--------|--------------|---------|
| `develop` | `main` | Integration line for unreleased work |
| `feature/release-X.Y.Z` | `develop` | Work for one planned release (next and N+2) |
| `ci/<description>` | `develop` | Changes to workflows and checks, tested on `develop` before `main` |
| `publish/vX.Y.Z` | `main` | Release prep (ADR-008), unchanged |

Rules:

- No direct commits to `develop`. Changes arrive by pull request.
- `feature/release-X.Y.Z` is a code branch under ADR-002. It cannot edit `.github/` or `Scripts/`. Put those changes on a `ci/` branch.
- A change needed by both releases goes in the next-release branch first. After it merges to `develop`, rebase the N+2 branch.
- Dependabot keeps targeting `main`. Security updates always target the default branch, and `develop` receives them through the rebase from `main`.
- Check workflows (`pr-quality-gate.yml`, `main-status-checks.yml`, `branch-path-policy.yml`, `signature-compliance.yml`) run for `develop`. `pr-quality-gate.yml` and `main-status-checks.yml` also run on demand. `auto-tag-publish.yml` and `publish.yml` do not run for `develop`.

### Create develop

```bash
git fetch origin
git switch -c develop origin/main
git push -u origin develop
git rev-parse origin/develop origin/main   # both lines show the same SHA
```

### Create release-planning branches

```bash
grep -n ModuleVersion src/CharlandCustomizations/CharlandCustomizations.psd1
git switch -c feature/release-X.Y.Z origin/develop
git push -u origin feature/release-X.Y.Z
```

Repeat for the N+2 version.

### Rebase from main

Order is fixed: `develop`, next-release branch, N+2 branch. Every commit must stay signed.

Record a recovery point for every branch before you start, and bring each local branch level with its remote branch first. A fetch updates only the `origin/*` refs, so a stale local branch could drop commits that someone else pushed. Take the undo points from the fetched `origin/*` tips, because those are what the remote holds. Local tips may be behind them.

```bash
git fetch origin
git rev-parse origin/develop origin/feature/release-X.Y.Z origin/feature/release-X.Y.W   # note all three SHAs: the undo points

git switch develop
git merge --ff-only origin/develop    # fails if local has diverged; stop and look
# ff-only also succeeds when local is ahead of the remote, so confirm the tips match
test "$(git rev-parse HEAD)" = "$(git rev-parse origin/develop)" || { echo "develop differs from origin/develop; stop"; false; }
git rebase origin/main
git log --show-signature origin/main..HEAD  # every commit shows a good signature
git push --force-with-lease origin develop

git switch feature/release-X.Y.Z
git merge --ff-only origin/feature/release-X.Y.Z
test "$(git rev-parse HEAD)" = "$(git rev-parse origin/feature/release-X.Y.Z)" || { echo "release branch differs from origin; stop"; false; }
git rebase develop
git log --show-signature develop..HEAD
git push --force-with-lease origin feature/release-X.Y.Z
```

Repeat the second block for the N+2 branch (`feature/release-X.Y.W`), including the tip check. Announce the force push if a pull request is open.
- Conflicts: fix the files, `git add`, `git rebase --continue`. Do not push until the signature listing is clean.
- Unsigned commits: `git rebase --exec 'git commit --amend --no-edit -S' origin/main`.
- Undo: on the affected branch, `git reset --hard <that branch's noted origin SHA>`, then `git push --force-with-lease` if already pushed.
- Never use plain `--force`.

### Promote develop to main

Open a pull request from `develop` into `main` and merge it with a **merge commit**. `Scripts/Test-BranchPathPolicy.ps1` accepts a same-repository pull request from `develop` into `main` (and `main` into `develop`) with mixed code and infrastructure paths, because every change on those branches was already reviewed on its own branch.

```bash
gh pr create --base main --head develop --title "Release X.Y.Z" --body "Promote develop"
gh pr merge develop --merge
git fetch origin
git switch develop
git rebase origin/main   # fast-forward: every develop commit is already in main
```

Do not squash or use "Rebase and merge" for this pull request. Both rewrite commit SHAs, so the next rebase of `develop` conflicts. After the merge, branch `publish/vX.Y.Z` off `main`, then rebase `develop` and the N+2 branch onto `main`. Hotfix, `publish/*` and Dependabot pull requests into `main` may still use squash.

### GitHub settings (owner)

- `develop` ruleset: block deletion, require pull requests and the `Branch Path Policy` status check. The bypass actor is the repository `admin` role, which only the owner (`ccharland`) holds. The owner force-pushes `develop` during the rebase routine. GitHub cannot limit a bypass to force-pushes, so the owner can also delete `develop` or push to it directly. This wider bypass is accepted because there is one admin. Revisit it if another admin is added. Without the pull request rule, direct pushes to `develop` would reach `main` under the `develop` to `main` exemption in `Scripts/Test-BranchPathPolicy.ps1` without a checked pull request.
- Branch name ruleset (`Block Malformed Branch Names`): `refs/heads/develop` must be in its exclude list, or GitHub blocks creating `develop`. Reference copy: `.github/rulesets/Branch-Name-Ruleset.json`. Apply it before creating `develop`.
- `main` ruleset: the reference copy allows merge commits. If the live ruleset requires linear history, turn that off so the merge commit is allowed.
- `main` requires branches to be up to date (`strict_required_status_checks_policy`). Rebase `develop` onto `main` before opening the promotion pull request.

## Consequences

### Positive

- The next release and the N+2 release are planned in parallel without touching `main`.
- Check changes are tested on `develop` before reaching `main`.
- Every rebase keeps signed commits.

### Negative

- `main` history is no longer linear: one merge commit per release.
- `develop` and release branches need force pushes after each rebase.
- Releases need an extra pull request (`develop` into `main`).

### Neutral

- Path policy (ADR-002) and the publish flow (ADR-008) are unchanged.
- Dependabot targets `main`.
