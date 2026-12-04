# How aeroswipe works

Internals and the reasons behind them, for whoever touches the code next. Usage is in the [README](../README.md).

## Layout

| File | Job |
| ---- | --- |
| `Sources/AeroSwipe/Logic.swift` | The parts with rules, free of I/O: `Options` (command line), `Swipe` (gesture detection), `ListCache`, `Aerospace` (binary lookup, command arguments). All unit-tested. |
| `Sources/AeroSwipe/Config.swift` | `Settings` (keys, limits, validation, text round trip; unit-tested) and `Store`, the preferences. |
| `Sources/AeroSwipe/App.swift` | The I/O: the event tap, running `aerospace`, the `subscribe` child and its restarts, cache invalidation, signals, the permission. |
| `Sources/AeroSwipe/StatusBarController.swift` | The menu bar item: pause, settings, a warning while the permission is missing, quit. |
| `Sources/AeroSwipe/SettingsWindow.swift`, `GlassStyle.swift`, `SystemIconStyle.swift`, `MenuItemIcon.swift` | The settings window: SwiftUI in an `NSHostingController`, three tabs, in the style of music-router's (icon tiles that follow the macOS icon style, a glass window). The last three files are shared with music-router. |
| `Sources/AeroSwipe/main.swift` | Parses the command line, runs `settings` / `set` / `reset` and exits, or starts `App`. |
| `scripts/build-app.sh` | Builds `AeroSwipe.app` without Xcode and ad-hoc signs it. |

## Reading the trackpad

A listen-only `CGEventTap` on gesture events (`NSEvent.EventType.gesture`) and `NSEvent.allTouches()` give the position of every finger on the trackpad, normalised to 0…1. Only public API. Listening to input this way needs the Input Monitoring permission.

`Swipe.feed` gets the positions of the non-resting touches on every event (`NSTouch.isResting` filters out a palm or a thumb that is just lying there):

- Anything but exactly the configured number of fingers resets it. A swipe starts when the count reaches that number: the start is the average position of the fingers at that moment.
- It fires when the average has moved at least `travel` (default 12% of the pad width) horizontally, and more horizontally than vertically.
- Fast swipes fire sooner. The average speed is smoothed over the events (0.35 old + 0.65 new). At or above `fastSpeed` (default 6 pad widths per second; ordinary swipes peak at 2 to 3, fast ones around 9 to 10), in the direction of the movement, half the travel is enough (never less than 3% of the width). `--no-flick` or `aeroswipe set flick false` turns that off. `fastSpeed` is the one definition of "fast": the second thing it controls is skipping empty workspaces (below). `Swipe.peak` is the highest smoothed speed from touch until every finger lifts, not just the stretch before the swipe fired, and `Swipe.ended` hands it over on the lifting event. A swipe that fires early (half the travel when fast) would otherwise be measured over a few centimetres while the hand is still speeding up. "Set by swiping" (and `aeroswipe calibrate`) stores 85% of the peak of the next swipe, so that swipe counts as fast next time; the calibrating swipe doesn't switch workspace. With `empty` set to `fast`, a swipe already past `fastSpeed` when it steps skips at once, since the peak only grows. A slower one steps live, so slow swipes keep their immediate feedback; if it turns fast before the fingers lift, `FastSkip` makes one more skip in its last direction then. The numbers are first guesses from reading the code and a few swipes, not measurements: if fast swipes fire too eagerly or never, tune `fastSpeed` (and `flickTravel` in `Swipe`).
- With `continuous` off, it fires once per touch: after a swipe it stays quiet until every finger has lifted, so one long swipe is one workspace, not three. With it on (the default), each step restarts the measurement from where the fingers are, so a long swipe is one step per `travel` of movement (or per half of it for fast swipes), and moving back steps back. A finger count that flickers mid-swipe (a thumb brushing the pad) only restarts the travel measurement; it does not re-arm. Lift and swipe again to go further.

The average position is used, not each finger, so one finger lagging behind doesn't delay the swipe.

Without the permission the tap is either refused or created but never fed events, so the program asks `CGPreflightListenEventAccess()` instead of trusting the tap. If it is not granted it calls `CGRequestListenEventAccess()` (the system prompt) and polls every 2 seconds; macOS applies a new grant to a fresh process only, so on seeing it the program restarts itself (`execv`). Exiting instead would make launchd restart it in a loop. A rebuilt or upgraded copy has a new signature and can keep a dead grant, which is what Reset Permission and Relaunch (`tccutil reset ListenEvent`) clears.

## The window, the menu and the single instance

The menu keeps to what is needed at a glance; the rest is in the window. The app is one copy: a second launch (`open -n`, a second login item) finds the first through `NSRunningApplication`, asks it to show its settings window over a distributed notification, and exits. A plain `open` of the running app goes to `applicationShouldHandleReopen`, which shows the window too. That is the way back with the menu bar icon hidden. The first launch of all (no `welcomed` preference) opens the window, so the permission prompt and the settings are where you look.

Launch at login is `SMAppService.mainApp`, kept by macOS and not in the preferences; `aeroswipe login on|off` and the General tab both drive it.

## Settings

Fingers, distance, direction, wrap and pause are stored in the app's preferences (`dev.drumandbytes.aeroswipe`) through `CFPreferences`, with an explicit domain, so the app, `aeroswipe set` and `defaults write` agree no matter how the binary was started (a Homebrew symlink would otherwise change what `UserDefaults.standard` means). Values are validated when read: out of range or mistyped values fall back to the default or the nearest limit, so a bad `defaults write` can't break swiping.

Precedence: a command-line flag, then the stored value, then the default. A flag's value is never written back to the preferences: each control of the window stores only its own key, and the window greys out the controls a flag owns.

`aeroswipe set` writes the key and posts a distributed notification, which a running app answers by re-reading. A plain `defaults write` posts nothing; the app re-reads when its menu opens.

The tap callback reads the settings snapshot on the main thread and passes the snapshot to the switch, so a setting changed between the swipe and the switch can't mix two configurations.

## Switching workspaces

```text
aerospace list-workspaces --monitor focused      →  "1\n2\n3"
aerospace workspace --stdin next                 ←  that list on stdin (+ --wrap-around with --wrap)
```

`workspace next|prev` normally steps through all of AeroSpace's workspaces. With `--stdin` it steps through the names it reads on stdin instead, and `--wrap-around` (our `--wrap`) closes the loop. Without it, `next` at the end of the list exits with status 2 ("Reached the end of the supplied workspaces list"); that is an expected no-op and is not logged. Feeding it `list-workspaces --monitor focused` makes a swipe monitor-aware without any bookkeeping here. Empty workspaces are in that list unless you ask for `--empty no`, which is why they are not skipped. AeroSpace 0.20 made `--stdin` / `--no-stdin` mandatory for `next|prev`; older versions are not supported.

### Skipping empty workspaces

With `empty` set to `skip` (or `fast` and a fast swipe), `workspace next|prev` can't be used: it steps from the focused workspace through the list on stdin, and an empty focused workspace is not in a list filtered with `--empty no`. Instead the cache also holds the workspaces with windows (`list-workspaces --monitor focused --empty no`) and the focused workspace (`--focused`), fetched only while the setting needs them. `Aerospace.target` walks the full ordered list from the focused workspace in the swipe direction to the first name that has windows (wrapping only with `wrap`), and the program runs `workspace <name>`. Window events already invalidate the cache, so that list stays as fresh as the rest.

Each swipe runs on a serial queue (`App.q`), not in the tap callback: a slow callback makes macOS disable the tap.

## The cache

Asking AeroSpace for the list costs a process start and a round trip, about 13 ms. The program keeps the last list and an `aerospace subscribe --all` child open. `subscribe` prints one JSON line per event (`focused-workspace-changed`, `focused-monitor-changed`, `focus-changed`, `mode-changed`, `window-detected`, `binding-triggered`) and first prints the current state, which is what the program treats as "connected".

- Any event drops the cache and schedules a refresh 50 ms later (coalescing the 3 to 4 events one switch produces), so the next swipe finds a fresh list.
- A display reconfiguration (`CGDisplayRegisterReconfigurationCallback`) drops it too: plugging a monitor in or out changes which workspaces belong to the focused one, and AeroSpace sends no event for that.
- 60 seconds after the last refresh the cache is not trusted either. This is a safety net for changes no event announces, such as a script that moves a workspace to another monitor.
- While the child is down (AeroSpace quit or restarting) the cache is never used, and the program asks per swipe. The child is restarted with backoff, 1 s doubling to 30 s.

The cache only changes how often the list is fetched. A stale list could make a swipe cycle the wrong monitor's workspaces, so every rule above errs towards asking again.

`subscribe` is a child process, not a socket client: the AeroSpace socket protocol is public since 0.21 but changed in that release, and the command line is the more stable interface. The child's lifetime is the program's: SIGTERM and SIGINT stop it; after a SIGKILL its next write hits the closed pipe and it exits; under launchd the whole process group is stopped.

## Failure handling

A failed `aerospace` call (can't run, non-zero exit) logs one line to stderr with AeroSpace's message and the arguments. A future AeroSpace release that changes a flag shows up there instead of as a silent no-op.

## Dead ends and decisions

- The AeroSpace socket directly. A call takes about 2 to 13 ms against 13 ms for the CLI, because the server's main-thread hop dominates, not the process start. Not worth tying to a pre-1.0 protocol.
- A persistent cache without invalidation sources. AeroSpace has no event for monitor changes (see above).
- Per-finger velocity tracking, as in [acsandmann/aerospace-swipe](https://github.com/acsandmann/aerospace-swipe). The flick rule here uses one smoothed average speed instead, which stays small enough to unit-test.
- A bare binary instead of an app bundle. macOS lists permissions by app and a bundle can be a login item, which a bare binary can't. The other drumandbytes macOS tools ship as bundles too.
