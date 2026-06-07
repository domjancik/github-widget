# macOS App

Native AppKit implementation for GitHub Widget.

Files:

- `GitHubWidget.swift`: app entry point, panel, GitHub poller, normalizer, browser-open action, and drawing code.
- `GenerateAppIcon.swift`: procedural icon generator. It is opt-in through `GITHUB_WIDGET_GENERATE_ICON=1`.
- `build-app.sh`: `swiftc` build script that produces `build/GitHub Widget.app`.
- `run-app.sh`: helper that builds if needed and opens the app.

Commands:

```sh
macos/build-app.sh
macos/run-app.sh
macos/run-app.sh --fixture
macos/run-app.sh --smoke-test
```

Diagnostics are written to `~/Library/Logs/GitHub Widget/github-widget.log` and can be revealed from the widget context menu.

See `../docs/native-macos-implementation-spec.md` for the implementation contract.
