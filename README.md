# GitHub Widget

Native macOS floating widget for open pull requests, approval status, and related workflow checks.

The widget is intended to show the authenticated user's open PRs across repositories, sorted by last activity, with review/approval state and related workflow checks visible without opening GitHub.

## Integration Summary

The widget should use GitHub CLI as the v1 integration boundary:

```sh
gh search prs --author @me --state open --archived=false --sort updated --order desc --json number,title,url,repository,author,isDraft,updatedAt,createdAt,labels
gh pr view <url> --json reviewDecision,latestReviews,reviewRequests,statusCheckRollup,mergeStateStatus,mergeable,updatedAt,url
```

The search command discovers open PRs across repositories. The per-PR view command hydrates approval and workflow/check rollup details for every returned row.

## Native App

Right-click the widget and enable **Standard Window** to use a titled, resizable macOS window with a Dock entry. This mode lets window managers manage its position and size. The selection persists across restarts. Disable **Standard Window** to return to the floating widget.

Use **Font Size** in the right-click menu to choose 80% through 200%. The setting persists across restarts and applies to both window modes. Row spacing and status chips scale with the text.

## Screenshots

Screenshots use bundled sample PRs.

### Expanded

![Expanded view with a pinned PR and workflow status dots](docs/screenshots/expanded.png)

### Compact

![Compact view with approval and check status](docs/screenshots/compact.png)

### Standard Window

![Standard macOS window with native title bar](docs/screenshots/standard-window.png)

## Widget Features

The repository includes a small AppKit accessory app:

- borderless always-on-top panel
- drag-to-position with screen-safe clamping
- expanded, compact, and minimal display modes
- horizontal and vertical resizing in expanded and compact modes
- scrollable PR lists when the list exceeds available vertical space
- cross-repo polling through `gh`
- approval and requested-review status
- persisted pinned PRs that stay above the active sort order, toggled from the left row rail
- related workflow/check status, including per-workflow dots in expanded rows
- double-click or menu action to open a PR in the browser

## Diagnostics Log

Runtime errors, `gh` command failures, JSON decode failures, app startup/shutdown, and best-effort crash call stacks are appended to:

```text
~/Library/Logs/GitHub Widget/github-widget.log
```

The context menu includes `Reveal Log File`, and `Reveal Diagnostics` shows the same path. The log rotates at 5 MiB to `github-widget.log.1`.

## Build and Run

Build the app:

```sh
macos/build-app.sh
```

Run with live GitHub CLI data:

```sh
macos/run-app.sh
```

Run with the bundled fixture data:

```sh
macos/run-app.sh --fixture
```

Run parser and normalizer smoke tests:

```sh
scripts/smoke-test.sh
```

Live mode requires GitHub CLI to be installed and authenticated:

```sh
gh auth login
```

When launched from Finder or Launchpad, the app discovers `gh` from standard Homebrew locations (`/opt/homebrew/bin/gh`, `/usr/local/bin/gh`) before falling back to the process `PATH`.

The app bundle is written to `build/GitHub Widget.app`.

## Specs

- [Product Spec](docs/product-spec.md)
- [Integration Spec](docs/integration-spec.md)
- [Native macOS Implementation Spec](docs/native-macos-implementation-spec.md)
- [Implementation Plan](docs/implementation-plan.md)

## Fixtures

Sample GitHub CLI output lives in [fixtures](fixtures/) and should be used for parser, normalizer, and UI tests.
