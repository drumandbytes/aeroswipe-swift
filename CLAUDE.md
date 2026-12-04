# CLAUDE.md

## Project Overview

aeroswipe is a small macOS background program (Swift, SPM only, no Xcode project) that turns a three-finger trackpad swipe into a workspace switch on the focused monitor (`aerospace workspace next|prev`, or `workspace <name>` when skipping empty workspaces). It ships as an *app bundle* (`AeroSwipe.app`, executable `aeroswipe`) like the other drumandbytes macOS tools: macOS lists Input Monitoring per app, and a bundle can be a login item. The cask links the executable into the PATH.

## Build & Test

```bash
swift build && scripts/test.sh    # swift test; Logic.swift (gestures, options, cache rules) is unit-tested
scripts/build-app.sh [version]    # build/AeroSwipe.app, ad-hoc signed
```

## Conventions

- Commits: Conventional Commits (`feat:`, `fix:`, `docs:`, `chore(deps):`); release-please reads them for the version bump and `CHANGELOG.md`.
- Branches and PRs: branch, PR, squash-merge. release-please's own bump PRs auto-merge on patch only.
- The command-line options and the swipe direction are a contract with people's launch agents: change them only with a major version.
- Keep new rules in `Logic.swift` and `Config.swift` (pure, tested); `App.swift` and the two UI files are the I/O and stay thin.
- Every setting works three ways: the window, `aeroswipe set <key> <value>`, and a launch flag (a per-run override; `--<key>=<value>` works for any key). Add a key to `Settings.Key`, `Settings.apply`, the window, the usage text and the README together.
- The menu stays minimal (pause, settings, a permission warning, quit); new things go in a tab of the window.

## Non-obvious pitfalls

Read `docs/internals.md` before touching the cache or the subscribe child.

- Use `scripts/test.sh`, not bare `swift test`. With only the Command Line Tools, the explicit-module build often leaves the swift-testing macro plugin out of the test compile (`plugin for module 'TestingMacros' not found`); the script loads it by hand.
- SwiftUI's `@State` is a macro in the new SDK and needs Xcode's SwiftUI plugin, which the Command Line Tools lack: keep view state in the `SettingsModel` (`@Published`) so the app builds with either.
- The trackpad path can't be tested in CI (needs a trackpad and Input Monitoring). Test on a real Mac after changing `Swipe` or the tap.
- The tap callback is a C function pointer: it can't capture, so it goes through the global `app`. Don't move that state into closures.
- Nothing slow in the tap callback: macOS disables the tap, and `tapDisabledByTimeout` is handled but costs swipes.
- Never trust the workspace cache without a live `subscribe`; every invalidation rule errs towards asking AeroSpace again. A skip swipe never uses the cache: no event announces a window closing on another workspace.
- `aerospace workspace next|prev` needs `--stdin` or `--no-stdin` spelled out since AeroSpace 0.20.
- Release flow: tag push → `release.yml` builds, ad-hoc signs, zips, attaches to the release release-please created, then bumps `Casks/aeroswipe.rb` in `drumandbytes/homebrew-tap` as `dnb-robot`. The cask must already exist in the tap (start from `docs/cask-aeroswipe.rb`).
