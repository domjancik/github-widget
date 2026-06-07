#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="$ROOT/build/GitHub Widget.app"
BINARY="$APP/Contents/MacOS/GitHubWidget"

"$ROOT/macos/build-app.sh"

case "${1:-}" in
  --fixture)
    GITHUB_WIDGET_FIXTURE=1 "$BINARY" &
    ;;
  --smoke-test)
    "$BINARY" --smoke-test
    ;;
  *)
    open "$APP"
    ;;
esac
