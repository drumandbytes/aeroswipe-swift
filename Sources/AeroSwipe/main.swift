import Foundation

let usage = """
    usage: aeroswipe [options]            run in the menu bar
           aeroswipe settings             show the stored settings
           aeroswipe set <key> <value>    change one; a running app follows at once
                                          keys: fingers, travel, flick, invert, wrap, enabled, icon, empty, fastSpeed, continuous,
                                          palmStill, palmMoved
           aeroswipe reset                forget all stored settings
           aeroswipe login [on|off]       launch at login: show or change
           aeroswipe calibrate            the next swipe sets what counts as fast (fastSpeed)
           aeroswipe permission [reset]   Input Monitoring: show, or forget it and ask again
    options (for this run; they win over the stored settings and grey out that control):
      --fingers N        fingers that make a swipe, 2 to 5 (default 3)
      --travel F         how far they must move, a share of the trackpad width, 0.04 to 0.4 (default 0.12)
      --flick / --no-flick  a fast swipe reacts after a shorter distance (default on)
      --invert           swipe right = previous workspace (default: right = next)
      --wrap             wrap around at the first/last workspace (default: stop there)
      --<key>=<value>    any setting, e.g. --enabled=false --icon=false --empty=fast --fastSpeed=1.5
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

var silence: String {
    Store.appIsRunning ? "the running AeroSwipe did not answer: an older version? Restart it" : "AeroSwipe is not running"
}

switch options.command {
case .show:
    let s = Settings(read: Store.read)
    for key in Settings.Key.allCases { print("\(key.rawValue) = \(s.text(key))") }
    print("login = \(LoginItem.text)")
    if let reply = Store.ask(.status, timeout: 1), let speed = reply["lastSpeed"] as? Double {
        print(String(format: "lastSwipe = %.2f/s", speed) + (reply["lastFast"] as? Bool == true ? " (fast)" : ""))
    }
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
    Store.resetAll()
    print("settings reset")
    exit(0)
case .permission(reset: false):
    // only the app's own process knows its grant: the command line runs under the terminal's
    guard let reply = Store.ask(.status) else { print("inputMonitoring = unknown (\(silence))"); exit(0) }
    print("inputMonitoring = \(reply["inputMonitoring"] as? Bool == true ? "granted" : "not granted")")
    exit(0)
case .permission(reset: true):
    let tcc = Process()
    tcc.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
    tcc.arguments = ["reset", "ListenEvent", Store.id as String]
    do { try tcc.run() } catch { log("can't run tccutil: \(error.localizedDescription)"); exit(1) }
    tcc.waitUntilExit()
    guard tcc.terminationStatus == 0 else { exit(1) }
    // macOS applies a new grant to a fresh process only
    if Store.appIsRunning {
        DistributedNotificationCenter.default().postNotificationName(Store.ask, object: Store.Question.relaunch.rawValue, userInfo: nil, deliverImmediately: true)
    }
    print("permission reset; AeroSwipe asks for Input Monitoring again when it starts")
    exit(0)
case .calibrate:
    guard let reply = Store.ask(.calibrate) else { log(silence); exit(1) }
    guard reply["calibrating"] as? Bool == true else { log("fastSpeed is set by a flag for this run"); exit(1) }
    signal(SIGINT, SIG_IGN)
    let stop = DispatchSource.makeSignalSource(signal: SIGINT, queue: .main)
    stop.setEventHandler { _ = Store.ask(.cancel, timeout: 0.5); exit(130) }
    stop.resume()
    print("Swipe the way you want a fast swipe to be, then lift your fingers. It won't switch workspace. (Ctrl-C cancels)")
    let before = Settings(read: Store.read).fastSpeed
    var done = false
    let token = DistributedNotificationCenter.default().addObserver(forName: Store.changed, object: nil, queue: .main) { _ in done = true }
    let end = Date().addingTimeInterval(60)
    while !done, Date() < end { RunLoop.main.run(mode: .default, before: min(end, Date().addingTimeInterval(0.1))) }
    DistributedNotificationCenter.default().removeObserver(token)
    guard done else { _ = Store.ask(.cancel, timeout: 0.5); log("no swipe within a minute"); exit(1) }
    let after = Settings(read: Store.read)
    print("fastSpeed = \(after.text(.fastSpeed)) (was \(String(format: "%g", Double(before))))")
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
