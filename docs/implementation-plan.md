# Implementation Plan

## Phase 1: Native Shell

- Create `macos/GitHubWidget.swift`.
- Create `macos/build-app.sh` and `macos/run-app.sh`.
- Create an AppKit accessory `NSPanel`.
- Implement drag, corner-relative position persistence, and screen clamping.
- Render static data from `fixtures/normalized-prs.sample.json`.

Exit criteria:

- App builds with `swiftc`.
- Floating panel launches.
- Right-click menu works.
- Expanded, compact, and minimal fixture views render without clipping.

## Phase 2: Integration

- Implement `gh` command runner with timeout.
- Parse `gh search prs` JSON.
- Parse `gh pr view <url>` JSON.
- Normalize check rows from `gh pr view <url>` `statusCheckRollup`.
- Capture stdout and stderr separately.
- Normalize auth, network, rate limit, and command failures.

Exit criteria:

- Parser works against all fixture files.
- Missing auth and command failures produce readable UI states.

## Phase 3: Watcher

- Implement `GitHubPRPoller`.
- Search every 60 seconds.
- Hydrate every returned PR with review and check rollup detail.
- Prevent overlapping refresh cycles.
- Mark snapshots stale after 5 minutes.

Exit criteria:

- Open PRs update in the widget.
- Approval and check status appear per visible PR.
- Manual refresh works immediately.

## Phase 4: UX Polish

- Add browser-open on double-click.
- Add selected/hovered PR handling.
- Add sort controls.
- Add transparency controls.
- Add generated app icon.
- Add README build/run docs.

Exit criteria:

- User can open a PR in the browser.
- Failing/pending/ready PRs are visually obvious.
- Compact and minimal views are useful while coding.

## Phase 5: Packaging

- Add ad hoc signing.
- Add smoke-test script.
- Document `gh auth login` requirements.
- Document GitHub Enterprise fallback strategy.

Exit criteria:

- Fresh checkout can build the app.
- README explains required GitHub CLI access.
