# Integration Spec

## Source Boundary

Use GitHub CLI as the v1 integration boundary. It already owns authentication, host selection, enterprise support, and token storage.

Default discovery command:

```sh
gh search prs --author @me --state open --archived=false --sort updated --order desc --limit 30 --json number,title,url,repository,author,isDraft,updatedAt,createdAt,labels
```

Per-PR hydration:

```sh
gh pr view <url> --json reviewDecision,latestReviews,reviewRequests,statusCheckRollup,mergeStateStatus,mergeable,updatedAt,url
```

Per-PR workflow/check detail:

```sh
gh pr checks <url> --json bucket,completedAt,description,event,link,name,startedAt,state,workflow
```

Open in browser:

```swift
NSWorkspace.shared.open(pr.url)
```

Using `NSWorkspace` is preferred over shelling out to `gh pr view --web` from the app.

## Why Not `gh pr list`

`gh pr list` is repository-scoped. This widget should show the authenticated user's open PRs across non-archived repositories, so `gh search prs --author @me --archived=false` is the discovery command. Repo-specific filtering can be added later.

## Command Cadence

- Search PRs every 60 seconds.
- Hydrate only visible PRs first, initially top 10.
- Hydrate remaining PRs opportunistically when the app is idle.
- Refresh checks for visible PRs every 60 seconds.
- Use a per-command timeout, initially 10 seconds.
- Prevent overlapping refresh cycles.
- Manual refresh cancels or supersedes stale pending work.

## Expected Search Payload

`gh search prs --json ...` returns a JSON array:

```json
[
  {
    "number": 123,
    "title": "Add billing retry workflow",
    "url": "https://github.com/acme/api/pull/123",
    "repository": {
      "name": "api",
      "nameWithOwner": "acme/api"
    },
    "author": {
      "login": "octocat"
    },
    "isDraft": false,
    "updatedAt": "2026-06-02T09:12:00Z",
    "createdAt": "2026-06-01T15:04:00Z",
    "labels": []
  }
]
```

## Expected PR Detail Payload

`gh pr view <url> --json ...` returns one JSON object:

```json
{
  "reviewDecision": "APPROVED",
  "latestReviews": [
    {
      "author": {"login": "reviewer"},
      "state": "APPROVED",
      "submittedAt": "2026-06-02T09:30:00Z"
    }
  ],
  "reviewRequests": [],
  "mergeStateStatus": "CLEAN",
  "mergeable": "MERGEABLE",
  "statusCheckRollup": [],
  "updatedAt": "2026-06-02T09:31:00Z",
  "url": "https://github.com/acme/api/pull/123"
}
```

Known `reviewDecision` values include `APPROVED`, `CHANGES_REQUESTED`, and `REVIEW_REQUIRED`; missing/null should map to `unknown` or `notRequired` depending on branch protection and available fields. Treat `reviewDecision` as the canonical aggregate status when it is present; stale `reviewRequests` should not override an `APPROVED` decision.

## Expected Checks Payload

`gh pr checks <url> --json ...` returns a JSON array:

```json
[
  {
    "bucket": "pass",
    "completedAt": "2026-06-02T09:28:00Z",
    "description": "Build passed",
    "event": "push",
    "link": "https://github.com/acme/api/actions/runs/1/job/2",
    "name": "build",
    "startedAt": "2026-06-02T09:25:00Z",
    "state": "SUCCESS",
    "workflow": "CI"
  }
]
```

The `bucket` field should drive UI severity:

- `fail` and `cancel`: failing
- `pending`: pending
- `pass` and `skipping`: passing
- unknown/missing: unknown

## Swift Models

Raw models should use optional properties for all external fields:

```swift
struct GitHubPRSearchRow: Decodable {
    let number: Int?
    let title: String?
    let url: URL?
    let repository: GitHubRepository?
    let author: GitHubUser?
    let isDraft: Bool?
    let updatedAt: Date?
    let createdAt: Date?
}

struct GitHubPRDetail: Decodable {
    let reviewDecision: String?
    let latestReviews: [GitHubReview]?
    let reviewRequests: [GitHubReviewRequest]?
    let mergeStateStatus: String?
    let mergeable: String?
    let updatedAt: Date?
    let url: URL?
}

struct GitHubCheckRow: Decodable {
    let bucket: String?
    let completedAt: Date?
    let description: String?
    let event: String?
    let link: URL?
    let name: String?
    let startedAt: Date?
    let state: String?
    let workflow: String?
}
```

Normalize into:

```swift
struct PullRequestSummary: Equatable {
    let stableID: String
    let repository: String
    let number: Int
    let title: String
    let url: URL
    let authorLogin: String?
    let isDraft: Bool
    let updatedAt: Date
    let approval: ApprovalStatus
    let checks: CheckSummary
    let notableChecks: [WorkflowCheck]
}
```

Use `repository#number` as `stableID`.

## App-Level States

| Condition | State |
| --- | --- |
| `gh` missing | `ghMissing` |
| not authenticated | `authRequired` |
| network unavailable | `networkUnavailable` |
| rate limited | `rateLimited` |
| no open PRs | `empty` |
| search succeeded | `ready` |
| detail/check hydration partially failed | `partial` |
| malformed output | `invalidOutput` |

## Error Parsing

Command stderr should be summarized into a single-line diagnostic:

- contains `not logged into`: `authRequired`
- contains `HTTP 401` or `Bad credentials`: `authRequired`
- contains `rate limit`: `rateLimited`
- contains `Could not resolve host`, `network`, or timeout: `networkUnavailable`
- anything else: `commandFailed`

## Security and Privacy

- Do not store GitHub tokens. Rely on `gh auth`.
- Do not send PR data outside the machine.
- Do not log PR titles, repository names, or URLs by default.
- Avoid mutating GitHub state in v1.

## Compatibility

GitHub Enterprise hosts should work if `gh` is authenticated for that host and `gh search prs` supports the needed query. If search is unavailable, the app may later support a configured repo list with `gh pr list -R owner/repo`.
