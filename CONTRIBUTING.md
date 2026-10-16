# Contributing

Start with the [canonical issue ledger](https://github.com/andrew-bierman/miradita/issues/19), identify the owning issue and state the user-visible acceptance path before editing. Check [setup](docs/setup.md), [architecture](docs/architecture.md) and [testing](docs/testing.md). Keep changes small enough to review independently.

Use feature branches and small gitmoji commits, for example `🐛 Preserve unknown widget fields (#4)`. Preserve existing work and personal configurations. One integrator owns builds and the physical device lane; coordinate simulator/device use rather than interrupting another test.

Keep provider schemas in adapters and shared rendering backend-neutral. Retain safe unknown data and distinguish null/unavailable values; never turn compact defaults into silent data loss. Add meaningful regression coverage for changed behavior, review independently, and report the exact build/device plus blocked or unrun acceptance. Compilation is not authenticated E2E.

Before a PR, run relevant checks, inspect the full diff and sanitize fixtures/docs/artifacts. Use the PR template to state outcomes and evidence. Do not import private development history: transfer reviewed sanitized patches only. Never commit credentials, private infrastructure details, user screenshots or raw authenticated test bundles.

This repository remains private. No public source license has been selected; contributions and private access do not grant redistribution rights. A permissive license such as MIT can be evaluated by the owner before any public release, with third-party notices retained. Do not add a license or change visibility without that decision.

## Branches and pull requests

`main` is the stable integration branch. Start each focused change from current `main` on a descriptive, short-lived branch such as `fix/settings-focus`, `feat/field-selection` or `docs/testing-guide`. Open a PR targeting `main`; use a draft while implementation or acceptance is incomplete. Keep UI changes, project renames and unrelated provider work in separate reviewable PRs.

Before merging, require the relevant native checks, independent review and acceptance evidence for affected user flows. A green compile does not replace physical-device or authentication checks. Branch protection is not yet configured; these are contributor rules, not a claim of enforced repository policy.

`bootstrap/sanitized-baseline` is retained as the initial checkpoint, not the destination for new work. Do not force-push, rewrite shared history or delete retained branches as part of routine cleanup. Repository changes do not authorize app distribution or changes to installed bundle, Keychain or saved-configuration identities.
