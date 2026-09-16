# Product Spec

## Goal

Build a native macOS floating widget that shows the authenticated user's open pull requests, sorted by last activity, with approval and workflow/check status.

## Users

- Developers who keep multiple GitHub PRs open across repos.
- Review-heavy workflows where approval and CI state determine next action.
- Agent-assisted coding workflows where PR readiness should be visible without switching to a browser.

## Primary Use Cases

1. The user sees their open PRs ordered by `updatedAt` descending.
2. A PR with failing checks is visually marked before the user opens it.
3. A PR that needs review or has changes requested is easy to spot.
4. A PR with all checks passing and approval is marked ready.
5. The user opens a PR in the browser from the widget.
6. The user pins active PRs so they remain above the active sort order.
7. GitHub CLI auth or network failures produce readable widget states.

## Non-Goals

- Do not replace GitHub's web PR page.
- Do not submit reviews, merge, close, rebase, or mutate PRs in v1.
- Do not implement notifications in v1.
- Do not call GitHub APIs directly in v1 unless `gh` cannot expose required data.
- Do not store tokens or credentials; rely on `gh auth`.

## Display Modes

### Expanded

Default first-run mode.

- Shows active `gh` account/host when available.
- Shows a scrollable list of open PRs by last activity.
- Shows repository, PR number, title, updated time, approval status, and check summary.
- Shows workflow/check dots and status chips for each PR.

### Compact

For always-visible work tracking.

- Shows aggregate counts: open, failing, pending, needs review, ready.
- Shows a dense scrollable list of recently updated PR rows.
- Uses concise status chips/icons.

### Minimal

For low-distraction presence.

- Shows total open PR count and the most severe status.
- Example: `5 PRs · 1 failing`.

## Sorting

Default sort: last activity descending via GitHub search `--sort updated --order desc`.

Additional sort options can be local:

- Last activity
- Check status severity
- Approval status severity
- Repository/name

Pinned PRs are persisted locally by `repository#number` and displayed before unpinned PRs while preserving the active sort order within each group. Successful refreshes prune pins that are no longer present in the open PR snapshot.

## Approval UX

Normalize `reviewDecision` and review fields into:

- `approved`: approved and no changes requested
- `changesRequested`: at least one active changes-requested review
- `reviewRequired`: review required but not approved
- `reviewRequested`: explicit pending review requests
- `notRequired`: no review decision required
- `unknown`: missing data or inaccessible details

Suggested visual priority:

1. Changes requested
2. Failing checks
3. Pending checks
4. Review required/requested
5. Approved and passing

## Workflow UX

Normalize checks into:

- `passing`: all check buckets pass or skipping
- `failing`: any check bucket fail or cancel
- `pending`: any pending/running/queued check
- `missing`: no checks returned
- `unknown`: command failed or malformed output

Expanded mode should show at most 3 notable checks per PR: failures first, then pending, then skipped.

## Stale Behavior

- Poll PR search every 60 seconds.
- Hydrate visible PRs every 60 seconds.
- Manual refresh runs immediately.
- Mark data stale after 5 minutes without a successful refresh.
- Preserve last successful data dimmed behind auth/network errors.

## Acceptance Criteria

- The widget discovers open PRs across repositories for `@me`.
- PRs are sorted by last activity descending.
- Approval status is visible per PR.
- Workflow/check status is visible per PR.
- Double-click or context-menu action opens the PR URL in the browser.
- Left-row-rail click or context-menu action pins or unpins the selected PR.
- Missing `gh`, auth failure, rate limit, network errors, and malformed output do not crash the app.
- The panel supports expanded, compact, and minimal display modes.
- The panel can be dragged and remains within visible screen bounds.
- Expanded and compact modes support horizontal and vertical resizing.
- The implementation includes fixtures for parser and UI tests.
