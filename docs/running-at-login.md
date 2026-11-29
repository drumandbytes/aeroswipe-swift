# Running at login

AeroSwipe has to be running for swipes to work. Any option below starts it at login; pick one, not several.

## Settings (simplest)

1. Install: `brew install --cask drumandbytes/tap/aeroswipe`, then open AeroSwipe.
2. Settings → General → switch on Launch at login. Or from a terminal: `aeroswipe login on`.
3. macOS may ask you to approve it once in System Settings → General → Login Items & Extensions; the window has a button for that.
4. Allow Input Monitoring when asked.

AeroSwipe uses the stored settings (change them in the settings window or with `aeroswipe set`). To pass flags, use a launch agent.

## Launch agent (options, restart on crash)

Save as `~/Library/LaunchAgents/dev.drumandbytes.aeroswipe.plist`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>dev.drumandbytes.aeroswipe</string>
    <key>ProgramArguments</key>
    <array>
        <string>/Applications/AeroSwipe.app/Contents/MacOS/aeroswipe</string>
        <!-- options, one per element: -->
        <!-- <string>--invert</string> -->
        <!-- <string>--wrap</string> -->
        <!-- <string>--travel</string><string>0.2</string> -->
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>ProcessType</key>
    <string>Interactive</string>
    <key>StandardErrorPath</key>
    <string>/Users/YOU/Library/Logs/aeroswipe.log</string>
</dict>
</plist>
```

Replace `YOU` with your user name, then load it:

```sh
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/dev.drumandbytes.aeroswipe.plist
```

After editing the file, or after `brew upgrade`:

```sh
launchctl kickstart -k gui/$(id -u)/dev.drumandbytes.aeroswipe
```

To remove it: `launchctl bootout gui/$(id -u)/dev.drumandbytes.aeroswipe` and delete the plist.

Launchd stops the whole process group, so the `aerospace subscribe` the program keeps open stops with it.

The program waits for Input Monitoring by itself, so launchd does not restart it in a loop while you have not allowed it yet. Do not also switch on Launch at login: use one of the two.

## From AeroSpace's config

```toml
after-startup-command = ['exec-and-forget /Applications/AeroSwipe.app/Contents/MacOS/aeroswipe']
```

This works, but AeroSpace runs it again on every `reload-config`, which starts a second copy. A login item or a launch agent starts exactly one.
