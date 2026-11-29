import Foundation

let usage = """
    usage: aeroswipe [options]            run in the menu bar
           aeroswipe settings             show the stored settings
           aeroswipe set <key> <value>    change one; a running app follows at once
                                          keys: fingers, travel, flick, invert, wrap, enabled, icon, empty, fastSpeed
           aeroswipe reset                forget all stored settings
           aeroswipe login [on|off]       launch at login: show or change
    options (for this run; they win over the stored settings and grey out that control):
      --fingers N        fingers that make a swipe, 2 to 5 (default 3)
      --travel F         how far they must move, a share of the trackpad width, 0.04 to 0.4 (default 0.12)
      --flick / --no-flick  a fast swipe reacts after a shorter distance (default on)
      --invert           swipe right = previous workspace (default: right = next)
      --fast-speed F     what counts as a fast swipe, in trackpad widths per second, 0.5 to 6 (default 1)
      --empty MODE       include (default), skip, or fast: skip empty workspaces, or only on a fast swipe
      --wrap             wrap around at the first/last workspace (default: stop there)
      --<key>=<value>    any setting, e.g. --enabled=false --icon=false
      --aerospace PATH   the aerospace binary (default: Homebrew's, Apple Silicon or Intel)
      --debug            log every swipe and the workspace list it used
      --version, --help
    """

let options: Options
do { options = try Options.parse(Array(CommandLine.arguments.dropFirst())) } catch let e as Options.Invalid {
    log(e.message)
    print(usage)
    exit(2)
}
if options.help { print(usage); exit(0) }
if options.version {
    print(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev")
    exit(0)
}

switch options.command {
case .show:
    let s = Settings(read: Store.read)
    for key in Settings.Key.allCases { print("\(key.rawValue) = \(s.text(key))") }
    print("login = \(LoginItem.text)")
    exit(0)
case .set(let key, let text):
    var s = Settings(read: Store.read)
    try? s.apply(key, text) // validated while parsing
    Store.write(key.rawValue, s.stored(key))
    Store.announce()
    print("\(key.rawValue) = \(s.text(key))")
    exit(0)
case .login(let on):
    if let on {
        do { try LoginItem.set(on) } catch { log("can't change the login item: \(error.localizedDescription)"); exit(1) }
    }
    print("login = \(LoginItem.text)")
    exit(0)
case .reset:
    for key in Settings.Key.allCases { Store.write(key.rawValue, nil) }
    Store.announce()
    print("settings reset")
    exit(0)
case .run:
    break
}

guard let aerospace = Aerospace.locate(override: options.aerospace) else {
    log("can't find the aerospace binary (is AeroSpace installed? --aerospace PATH)")
    exit(1)
}

app = App(aerospace: aerospace, options: options)
app.start()
