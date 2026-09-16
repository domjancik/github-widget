# Native macOS Implementation Spec

## Target

Build an AppKit accessory app named `GitHub Widget`.

Minimum target: macOS 13.

## Proposed File Layout

```text
    github-widget/
      README.md
      docs/
      fixtures/
      macos/
        GitHubWidget.swift
        GenerateAppIcon.swift
        build-app.sh
        run-app.sh
      scripts/
    ```

## App Architecture

### `AppDelegate`

Owns:

- app lifecycle
- panel creation
- display-mode preference
- sort/filter preference
- transparency preference
- screen-safe positioning
- context menu actions
- `GitHubPRPoller`
- browser-open action
- diagnostics log reveal action

### `GitHubPRPoller`

Responsibilities:

- run `gh` commands with timeout
- prevent overlapping refresh cycles
- search open PRs for `@me`
- hydrate visible PR approval status
- hydrate visible PR workflow/check status
- normalize command failures
- log command failures and decode failures without raw PR payloads
- publish updates on the main thread

Resolve `gh` to an absolute executable path before launching `Process`. Check `/opt/homebrew/bin/gh`, `/usr/local/bin/gh`, then any process `PATH` directories so Finder/Launchpad launches work without an interactive shell environment. Capture stdout and stderr separately.

### `GitHubPRView`

Custom `NSView` responsible for drawing:

- translucent panel background
- account/host or status badge
- aggregate counts
- PR rows
- approval chips
- workflow/check chips
- stale or partial-refresh indicators

### `GitHubPRNormalizer`

Pure Swift helper for:

- date parsing
- approval status mapping
- check bucket severity
- sorting
- stale detection
- text truncation
- aggregate counts

This helper should be testable without AppKit.

## Window Behavior

- Use `NSPanel` with `.borderless` and `.nonactivatingPanel`.
- Default level: `.statusBar`.
- Optional levels through env var:
  - `floating`
  - `statusBar`
  - `screenSaver`
- Collection behavior:
  - `.canJoinAllSpaces`
  - `.fullScreenAuxiliary`
  - `.stationary`
  - `.ignoresCycle`
- Dragging should be supported from the panel background.
- Persist position relative to the nearest visible-screen corner.
- Clamp dragging and restored positions to visible screen bounds.
- Re-clamp on `NSApplication.didChangeScreenParametersNotification`.

## Display Sizes

Initial sizes:

- expanded: `430 x 280`
- compact: `350 x 118`
- minimal: `148 x 38`

Expanded and compact modes support horizontal and vertical resizing through the bottom-edge handle. Width and height persist per mode. Height is constrained by the visible screen instead of a mode-specific maximum. Minimal mode remains fixed-size.

Expanded and compact modes should show as many rows as fit in the current height and allow scrolling for overflow. Minimal mode should show aggregate counts only.

## Interaction

Required:

- Double-click a PR row to open `url` in the browser.
- Context menu action `Open PR in Browser` for the selected/hovered PR.
- Context menu action `Pin PR` / `Unpin PR` for the selected/hovered PR.
- Single-click the left row rail to pin or unpin that PR.
- Manual `Refresh`.

Pinned PR IDs are persisted locally and pruned after successful `ready`, `partial`, or `empty` snapshots so closed/merged PRs do not accumulate in preferences. Failed snapshots must not prune pins.

Implementation detail: use `NSWorkspace.shared.open(url)` rather than shelling out for browser open.

## Context Menu

Required:

- `Refresh`
- `Expanded View`
- `Compact View`
- `Minimal View`
- `Sort by Last Activity`
- `Sort by Status Severity`
- `Transparency`
- `Pin PR` / `Unpin PR`
- `Open PR in Browser`
- `Reveal Diagnostics`
- `Reveal Log File`
- `Quit GitHub Widget`

Optional later:

- `Include Review Requests`
- `Filter Repositories...`
- `GitHub Host`
- `Launch at Login`

## Preferences

Use `UserDefaults` keys with a `githubWidget.` prefix:

- `githubWidget.displayMode`
- `githubWidget.sortMode`
- `githubWidget.backgroundOpacity`
- `githubWidget.positionCorner`
- `githubWidget.positionOffsetX`
- `githubWidget.positionOffsetY`
- `githubWidget.positionScreen`
- `githubWidget.pollIntervalSeconds`
- `githubWidget.commandTimeoutSeconds`
- `githubWidget.searchLimit`

## Diagnostics Logging

Append runtime diagnostics to:

```text
~/Library/Logs/GitHub Widget/github-widget.log
```

The log should include app startup/shutdown, `gh` command failures, JSON decode failures, fixture load failures, snapshot error states, uncaught Objective-C exceptions, and best-effort fatal-signal call stacks. Rotate the current log at 5 MiB to `github-widget.log.1`.

Do not dump PR titles, repository names, full URLs, raw JSON payloads, or GitHub tokens.

## Visual Direction

Quiet developer-tool style:

- graphite translucent panel
- compact PR rows
- repository/number as small metadata
- title as primary text
- approval chip
- checks chip
- restrained green/amber/red/slate colors
- no GitHub logo dependency in v1

Expanded row:

```text
acme/api #123                 12m ago
Add billing retry workflow    Approved · Checks passing
```

Compact row:

```text
api#123  Approved  Passing
```

Minimal:

```text
7 PRs · 1 failing
```

## Build and Packaging

Use a local build script:

```sh
/bin/zsh macos/build-app.sh
```

Build output:

```text
build/GitHub Widget.app
```

Bundle metadata:

- `CFBundleName`: `GitHub Widget`
- `CFBundleIdentifier`: `local.github-widget`
- `LSUIElement`: true
- include generated `.icns`

## Tests

Recommended focused tests:

- decode search fixture
- decode PR detail fixture
- decode PR checks fixture
- normalize approval statuses
- normalize check buckets
- sort by updated time
- sort by severity
- summarize command errors
- stale snapshot detection
- browser-open action receives correct URL

Manual checks:

- `gh` missing
- `gh` unauthenticated
- no open PRs
- multiple open PRs across repositories
- PR with failing checks
- PR with pending checks
- PR with changes requested
- screen layout changes
- all display modes fit without clipping
