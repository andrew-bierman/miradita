# Contributing

Start with the [canonical issue ledger](https://github.com/andrew-bierman/miradita/issues/19), identify the owning issue and state the user-visible acceptance path before editing. Check [setup](docs/setup.md), [architecture](docs/architecture.md) and [testing](docs/testing.md). Keep changes small enough to review independently.

Use feature branches and small gitmoji commits, for example `🐛 Preserve unknown widget fields (#4)`. Preserve existing work and personal configurations. One integrator owns builds and the physical device lane; coordinate simulator/device use rather than interrupting another test.

Keep provider schemas in adapters and shared rendering backend-neutral. Retain safe unknown data and distinguish null/unavailable values; never turn compact defaults into silent data loss. Add meaningful regression coverage for changed behavior, review independently, and report the exact build/device plus blocked or unrun acceptance. Compilation is not authenticated E2E.

Before a PR, run relevant checks, inspect the full diff and sanitize fixtures/docs/artifacts. Use the PR template to state outcomes and evidence. Do not import private development history: transfer reviewed sanitized patches only. Never commit credentials, private infrastructure details, user screenshots or raw authenticated test bundles.

This repository remains private. No public source license has been selected; contributions and private access do not grant redistribution rights. A permissive license such as MIT can be evaluated by the owner before any public release, with third-party notices retained. Do not add a license or change visibility without that decision.
