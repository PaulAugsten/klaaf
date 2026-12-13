# Klaaf

[![CI](https://github.com/PaulAugsten/klaaf/actions/workflows/ci.yml/badge.svg)](https://github.com/PaulAugsten/klaaf/actions/workflows/ci.yml)
[![codecov](https://codecov.io/gh/PaulAugsten/klaaf/branch/main/graph/badge.svg)](https://codecov.io/gh/PaulAugsten/klaaf)
[![OpenSSF Scorecard](https://api.scorecard.dev/projects/github.com/PaulAugsten/klaaf/badge)](https://scorecard.dev/viewer/?uri=github.com/PaulAugsten/klaaf)

Linux desktop app for WhatsApp Web. Not affiliated with WhatsApp or Meta.

## Prerequisites

- Node.js 26 or later (see [.nvmrc](.nvmrc))
- pnpm 11 or later (`packageManager` in [package.json](package.json) pins the exact version)
- [pre-commit](https://pre-commit.com/), e.g. installed with `pipx install pre-commit`
- [GitHub CLI](https://cli.github.com/), signed in with admin access, for
  [Repository setup](#repository-setup)

## Installation

1. Clone the repository:

   ```bash
   git clone https://github.com/PaulAugsten/klaaf.git
   cd klaaf
   ```

2. Install dependencies, which also installs the git hooks from
   [.pre-commit-config.yaml](.pre-commit-config.yaml):

   ```bash
   pnpm install
   ```

   If `pre-commit` isn't on your `PATH`, the install prints a warning instead of failing. Install
   pre-commit, then run `pre-commit install -t pre-commit -t commit-msg -t pre-push`.

## Usage

Run `src/index.ts` in watch mode:

```bash
pnpm dev
```

## Releases

Versioning and `CHANGELOG.md` are automated by [semantic-release](release.config.mjs) from
[Conventional Commits](https://www.conventionalcommits.org/) on every merge to `main` - see the
`release` job in [.github/workflows/ci.yml](.github/workflows/ci.yml).
PRs are squash-merged, so the **PR title** is the commit that counts - it's checked by
[pr-title.yml](.github/workflows/pr-title.yml).

## Repository setup

After creating the GitHub repo and pushing `main`, run `./scripts/setup-github.sh`. Run it again
whenever a workflow job is added, renamed, or removed, since the required checks match job IDs.

It configures:

- Squash-only merging, and auto-merge (used by Renovate)
- Dependabot alerts, which Renovate reads for security updates; Dependabot's own PRs are off
- Private vulnerability reporting, and secret scanning with push protection
- A read-only default `GITHUB_TOKEN`, with SHA-pinned actions required
- A ruleset on `main` requiring a PR and every CI check
- The `RELEASE_DEPLOY_KEY` deploy key that lets semantic-release push its release commit

Dependency updates come from a self-hosted [Renovate](.github/renovate.json5)
([workflow](.github/workflows/renovate.yml)): grouped, held back 3 days after release, and
minor/patch updates automerge once CI passes. Its commits are authored as `renovate[bot]`
and release commits as `semantic-release-bot`, unless the variables below say otherwise.
`./scripts/setup-github.sh` offers to set them to you, and does so without asking when
`SETUP_GITHUB_COMMIT_AS_ME=1` is exported.

Secrets / variables the workflows use (Settings > Secrets and variables > Actions):

| Name | Kind | Used by |
|---|---|---|
| `CODECOV_TOKEN` | secret | Coverage upload in `ci.yml` (skipped until set). |
| `CI_AUTOMATION_TOKEN` | secret | Renovate. Fine-grained PAT with read and write on Contents, Pull requests, Issues, Workflows and Commit statuses, plus read-only Dependabot alerts. Renovate is skipped until set. |
| `RENOVATE_GIT_AUTHOR` | variable | Renovate's commit author (`Name <email>`). Defaults to `renovate[bot]`. |
| `RELEASE_DEPLOY_KEY` | secret | semantic-release push to `main` (created by `setup-github.sh`). |
| `RELEASE_TOKEN` | secret | Optional PAT for semantic-release's GitHub API calls, so the release it creates can trigger workflows. Falls back to `GITHUB_TOKEN`. |
| `RELEASE_GIT_AUTHOR_NAME` / `RELEASE_GIT_AUTHOR_EMAIL` | variable | semantic-release's commit author. Defaults to `semantic-release-bot`. |
| `GITLEAKS_LICENSE` | secret | Only for repos owned by an organization. |

## Development

| Command | Purpose |
|---|---|
| `pnpm dev` | Run `src/index.ts` in watch mode. |
| `pnpm build` | Production build. |
| `pnpm lint` / `pnpm lint:fix` | Biome check / check-and-fix. |
| `pnpm format` | Biome format, write in place. |
| `pnpm typecheck` | `tsc --noEmit`. |
| `pnpm test` / `pnpm test:watch` | Vitest unit tests. |
| `pnpm test:coverage` | Vitest with coverage thresholds enforced. |
| `pnpm knip` | Find unused files, exports, and dependencies. |
| `pnpm release:dry-run` | Preview the next semantic-release version/changelog without publishing. |
