# Upstream reference

This repository is a private mirror of the upstream Twitchy project, used
for a personal iOS 17.5.1 build experiment (Phase 0A).

- Upstream: https://github.com/rafaelreverberi/Twitchy
- Pinned upstream commit: fc8c7af098b1193ac61c9d6d77d1326c9a5227b5
- Upstream tag: source-2026-11-07 (same commit)
- Mirror date: 2026-12-14
- Licence: MIT (see LICENSE, Copyright (c) 2026 Rafael Reverberi)

The `main` branch and the `source-2026-11-07` tag are kept exactly at the
pinned upstream commit. All local work happens on separate branches.

## Local deviations (phase-0a branch)

- Added `.github/workflows/phase0a-build.yml`: unsigned iOS device build
  on the GitHub-hosted `xcode-27` runner, triggered only by pushes to the
  `phase-0a` branch that touch the workflow file or this file.
- Added this `UPSTREAM.md`.
- Bundle identifier overridden at build time only:
  `PRODUCT_BUNDLE_IDENTIFIER=dev.twitchy.ios17`
  (no source or configuration files modified).
- Code signing disabled for the CI build (`CODE_SIGNING_ALLOWED=NO`);
  the resulting unsigned IPA is re-signed locally via SideStore.
- CloudKit remains disabled (upstream default: empty container/entitlements).
- No application code, dependencies, or features changed.

## Build requests

Append a dated line below to deliberately trigger a Phase 0A build.
Each such commit requires separate approval before it is pushed.
- Build request approved 2026-12-14: Phase 0A unsigned iOS device build.
