#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"

"$ROOT/macos/build-app.sh" >/dev/null
"$ROOT/build/GitHub Widget.app/Contents/MacOS/GitHubWidget" --smoke-test

LOG_DIR="$(mktemp -d "${TMPDIR:-/tmp}/github-widget-log.XXXXXX")"
trap 'rm -rf "$LOG_DIR"' EXIT

GITHUB_WIDGET_LOG_DIR="$LOG_DIR" "$ROOT/build/GitHub Widget.app/Contents/MacOS/GitHubWidget" --log-smoke-test >/dev/null

if [[ ! -s "$LOG_DIR/github-widget.log" ]]; then
  echo "Smoke test failed: diagnostics log was not created" >&2
  exit 1
fi

if ! grep -q "Log smoke test completed." "$LOG_DIR/github-widget.log"; then
  echo "Smoke test failed: diagnostics log entry was not written" >&2
  exit 1
fi
