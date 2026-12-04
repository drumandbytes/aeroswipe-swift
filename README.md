# aeroswipe

Swipe between [AeroSpace](https://github.com/nikitabobko/AeroSpace) workspaces with three fingers on the trackpad. A swipe steps through the workspaces of the monitor you are on, so with three workspaces per monitor it moves through those three and nothing else. Empty workspaces are not skipped.
Part of [Drumandbytes Projects](https://drumandbytes.com/projects/?ref=aeroswipe-swift-readme).

```sh
brew install --cask drumandbytes/tap/aeroswipe
```

Then open AeroSwipe. The first run opens its settings and asks for Input Monitoring. Switch on Launch at login in the General tab (see [Running at login](docs/running-at-login.md) for other ways).

## Use

Swipe left or right with three fingers.

| Swipe | Goes to |
| ----- | ------- |
| right | the next workspace on this monitor |
| left | the previous workspace on this monitor |

At the first and last workspace a swipe does nothing (`--wrap` makes it wrap around instead). Keep the fingers moving to go further, one workspace per Distance (or turn "Keep swiping to go further" off: then one swipe is one workspace and you lift and swipe again). `--invert` flips the direction, to macOS's own (the content follows your fingers).

Which workspaces belong to a monitor is AeroSpace's decision. Pin them with
[`workspace-to-monitor-force-assignment`](https://nikitabobko.github.io/AeroSpace/guide#assign-workspaces-to-monitors) in `aerospace.toml`; without it AeroSpace moves a workspace to whichever monitor you focus it on, and the swipe follows that.

## Settings

AeroSwipe lives in the menu bar (the hand icon). The menu has only what you need at a glance: pause and resume swiping, Settings…, a warning while Input Monitoring is missing, and Quit. Everything else is in the settings window, which has three tabs:

| Tab | |
| --- | - |
| Gesture | Fingers (2 to 5). Distance: how far the fingers must move, as a share of the trackpad width (default 12%; smaller reacts sooner). Fast swipes need less distance: a fast swipe only has to cover half of it (on by default). What counts as fast: a slider, or press "Set by swiping" and swipe the way you want a fast swipe to be (that swipe doesn't switch workspace). A swipe's speed is its peak from touch to lift, and the window shows it for each swipe. |
| Workspaces | Keep swiping to go further (on by default): with the fingers still down, every further stretch of movement (the Distance setting) is another workspace, and moving back goes back; off, one swipe is one workspace. Reverse direction: swipe right goes to the previous workspace instead of the next. Wrap around at the first and last workspace (off by default). Empty workspaces: include them (default), skip them, or skip them only on a fast swipe, so a slow swipe steps through every workspace and a fast one jumps to the next one with windows. With that last one, a swipe that is fast when it fires skips at once; a slower one steps right away, and if it speeds up before your fingers lift, it skips once more then. |
| General | Launch at login. Show the menu bar icon. The Input Monitoring permission, with a button that resets it and relaunches. |
| About | Version, help, source, and the Drumandbytes project page. |

Changes apply at once, with no restart. Opening AeroSwipe again (Finder, `open`, Spotlight) opens the settings window of the running copy, so it stays reachable with the menu bar icon hidden. The very first launch opens the window too.

### From the command line

You can set the same things from a terminal or a script, whether the app is running or not:

```sh
aeroswipe settings                 # show the stored settings, and the last swipe's speed
aeroswipe set fingers 4            # fingers, travel, flick, fastSpeed, continuous, invert, wrap, empty, enabled, icon, palmStill, palmMoved
aeroswipe set travel 0.2
aeroswipe set wrap true
aeroswipe set empty fast           # include, skip or fast
aeroswipe set fastSpeed 1.5        # what counts as fast, in trackpad widths per second (0.5 to 15, default 1)
aeroswipe set palmStill 0.02       # a palm moves less than this while the fingers move palmMoved (default 0.01 and 0.05)
aeroswipe calibrate                # the next swipe sets what counts as fast, like "Set by swiping"
aeroswipe login on                 # launch at login (on, off, or just show)
aeroswipe permission               # Input Monitoring: granted or not (asks the running app)
aeroswipe permission reset         # forget the grant and ask again, like "Reset Permission and Relaunch"
aeroswipe reset                    # back to the defaults, like Settings → General → Reset All Settings
```

A running AeroSwipe follows `aeroswipe set` at once. The settings are ordinary preferences, so `defaults read|write dev.drumandbytes.aeroswipe` works too (a running app picks up a `defaults write` the next time you open its menu or the window).

Flags set things for one run. They win over the stored settings, and the matching control in the window is greyed out:

```sh
aeroswipe [--fingers 2-5] [--travel 0.04-0.4] [--flick|--no-flick] [--invert] [--wrap] [--<key>=<value>] [--aerospace PATH] [--debug]
```

| Flag | |
| ---- | - |
| `--fingers N`, `--travel F`, `--flick`, `--no-flick`, `--invert`, `--wrap` | The settings above, for this run only. |
| `--<key>=<value>` | Any setting by name, for example `--enabled=false` or `--icon=false`. |
| `--aerospace PATH` | The `aerospace` binary. Found automatically under `/opt/homebrew/bin` and `/usr/local/bin`. |
| `--debug` | Log every swipe and the workspace list it used (to stderr). |

Flags go in the launch agent's arguments or wherever you start the program from; see [Running at login](docs/running-at-login.md).

## Permissions

Input Monitoring: the program listens for trackpad gestures, which macOS gates behind Input Monitoring. The first run asks for it (System Settings → Privacy & Security → Input Monitoring). The menu (while it is missing) and the General tab show whether it is allowed. macOS applies a new grant to a fresh process only, so AeroSwipe restarts itself once you allow it. If it is listed but does nothing (a new or upgraded copy can keep a dead grant), use Reset Permission and Relaunch in Settings → General, or `aeroswipe permission reset`.

System Settings → Trackpad → More Gestures: macOS uses three-finger swipes for Mission Control and for switching full-screen apps. Set those to four fingers or turn them off, or both react to the same swipe.

## How it behaves

- It asks AeroSpace for the workspaces on the focused monitor and runs `aerospace workspace --stdin next|prev` with that list. Everything goes through the `aerospace` command line, nothing private.
- It keeps one `aerospace subscribe` open and caches the list between swipes. The cache is dropped on any AeroSpace event, when a display is plugged in or out, and after 60 seconds. If AeroSpace quits, the cache is not trusted until it is back, and the subscription restarts by itself.
- A failed `aerospace` call is written to stderr (one line, with AeroSpace's message), so a changed flag in a future AeroSpace release shows up in the log.

How it works, in more detail: [docs/internals.md](docs/internals.md).

## Requirements

Apple Silicon, macOS 13 or later, and AeroSpace 0.20 or later (the `workspace --stdin` form).

The gesture logic, option parsing and cache rules have unit tests. Reading the trackpad needs a real trackpad and the Input Monitoring permission, so that part has no automated test. If a swipe does nothing or goes the wrong way, please [open an issue](https://github.com/drumandbytes/aeroswipe-swift/issues) with your macOS version, AeroSpace version, and what the log says.

## Troubleshooting

| Symptom | Check |
| ------- | ----- |
| Nothing happens | Swiping is not paused (menu) and Settings → General says Input Monitoring is granted. If not, reset the permission there. A new release has a new signature, so macOS may ask again or keep a dead grant after an upgrade; the settings window opens once after each new version so you can check, and Reset Permission and Relaunch fixes a dead one. |
| Mission Control or a full-screen app switches too | Trackpad → More Gestures: set three-finger swipes to four fingers or off. |
| It goes the wrong way | Settings → "Swipe right goes to the previous workspace" (or `aeroswipe set invert true`). |
| Jumps over several workspaces at once | Run with `--debug` and open an issue with the log. With "Keep swiping to go further" off, one swipe fires once, until all fingers lift; with it on, you get one workspace per Distance of movement, so a smaller Distance goes faster. |
| Too twitchy or too stiff | Settings → Gesture → Distance (or `aeroswipe set travel 0.2` for more movement, `0.08` for less), or turn "Fast swipes need less distance" off. |
| A palm on the trackpad stops swipes, or a swipe misses a finger | Settings → Gesture → Palms. Raise "Palm may drift" if your palm moves a little; raise "Fingers must move" if a slow finger gets dropped. Same as `aeroswipe set palmStill 0.02` / `palmMoved 0.08`. |
| It switches the wrong monitor's workspaces | The focused monitor is the one with the mouse pointer or the focused window. Check `aerospace list-workspaces --monitor focused`. |
| `aerospace` is not found | `--aerospace /path/to/aerospace`. |

## Signing

AeroSwipe is ad-hoc signed and not notarized, which would need a paid Apple Developer Program membership. A Homebrew cask install goes through Gatekeeper's normal one-time approval. The signature changes with every release, so macOS can ask for Input Monitoring again after an upgrade.

## Build from source

```sh
swift build && scripts/test.sh
scripts/build-app.sh [version]   # build/AeroSwipe.app, ad-hoc signed
```

## Credits

The idea, and the use of `aerospace list-workspaces --monitor focused` to keep a swipe on one monitor, come from [acsandmann/aerospace-swipe](https://github.com/acsandmann/aerospace-swipe) (C and Objective-C, MIT). This is a separate implementation in Swift. It adds an AeroSpace event cache, a settings window and the options above.

MIT licensed.
