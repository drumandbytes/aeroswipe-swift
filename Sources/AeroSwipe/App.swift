import AppKit

func log(_ msg: String) { FileHandle.standardError.write(Data("aeroswipe: \(msg)\n".utf8)) }

// The tap callback is a C function pointer and can't capture, so it reaches the app through this global.
var app: App!

/// Threading: the tap, the settings and the UI live on the main thread. The workspace cache and the `aerospace`
/// processes live on `q`. A swipe uses the cached workspace list when AeroSpace's event stream is live and
/// nothing has invalidated it; otherwise it asks once, synchronously.
final class App {
    /// Posted when the fingers lift after a swipe (main thread), with its peak `speed`, whether it was `fast` and
    /// whether it set `fastSpeed` (`calibrated`).
    static let didSwipe = Notification.Name("dev.drumandbytes.aeroswipe.did-swipe")
    let aerospace: String
    let options: Options
    // Also keeps work off the tap callback: a slow callback gets the tap disabled.
    let q = DispatchQueue(label: "swipe")
    var cache = ListCache() // q
    var extrasOn = false // q: also cache the non-empty list and the focused workspace (the empty setting needs them)
    var live = false // q: the subscribe child is connected, so we'd hear about changes
    var child: Process? // q
    var pending: DispatchWorkItem? // q
    var signals: [DispatchSourceSignal] = []
    var swipe = Swipe()
    var calibrating = false // main thread; the next swipe sets fastSpeed
    var fastSkip = FastSkip()
    var lastSwipe: (speed: CGFloat, fast: Bool)?
    var palms = PalmFilter()
    var tap: CFMachPort?
    var settings = Settings()
    var overridden: Set<Settings.Key> { Set(options.overrides.keys) }
    var statusBar: StatusBarController?
    private let delegate = AppDelegate()
    private var permissionTimer: Timer?

    init(aerospace: String, options: Options) {
        self.aerospace = aerospace
        self.options = options
    }

    // MARK: aerospace

    func run(_ args: [String], input: Data = Data()) -> (out: Data, ok: Bool) {
        let p = Process(), out = Pipe(), err = Pipe(), inp = Pipe()
        p.executableURL = URL(fileURLWithPath: aerospace)
        p.arguments = args
        p.standardOutput = out
        p.standardError = err
        p.standardInput = inp
        guard (try? p.run()) != nil else { log("can't run \(aerospace)"); return (Data(), false) }
        // a hung AeroSpace must not block `q` for good (and with it every swipe and Quit)
        let killer = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 3, execute: killer)
        inp.fileHandleForWriting.write(input)
        try? inp.fileHandleForWriting.close()
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let msg = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        killer.cancel()
        // Without wrap, a swipe past the first/last workspace is an expected no-op that AeroSpace reports as an error.
        if p.terminationStatus != 0 && !msg.hasPrefix("Reached the") {
            log("\(args.joined(separator: " ")) failed: \(msg.trimmingCharacters(in: .whitespacesAndNewlines))")
        }
        return (data, p.terminationStatus == 0)
    }

    func refresh() {
        guard extrasOn else {
            let r = run(["list-workspaces", "--monitor", "focused"])
            if r.ok && !r.out.isEmpty { cache.set(r.out) } else { cache.invalidate() }
            return
        }
        // one call gives the order and the focused one; the second gives the ones with windows (no output = none)
        let r = run(["list-workspaces", "--monitor", "focused", "--format", Aerospace.focusedFormat])
        let ne = run(["list-workspaces", "--monitor", "focused", "--empty", "no"])
        let (names, focused) = Aerospace.parseFocused(r.out)
        guard r.ok && ne.ok && !names.isEmpty else { cache.invalidate(); return }
        cache.set(Data(names.joined(separator: "\n").utf8), nonEmpty: Aerospace.names(ne.out), focused: focused)
    }

    func scheduleRefresh() { // prefetch after a burst of events, so the next swipe is a cache hit
        pending?.cancel()
        let w = DispatchWorkItem { [self] in refresh() }
        pending = w
        q.asyncAfter(deadline: .now() + 0.05, execute: w)
    }

    func subscribe(backoff: Double = 1) {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: aerospace)
        p.arguments = ["subscribe", "--all"] // sends the current state first: that is our "connected"
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        var bo = backoff
        out.fileHandleForReading.readabilityHandler = { [self] h in
            if h.availableData.isEmpty { h.readabilityHandler = nil; return }
            q.async { [self] in live = true; bo = 1; cache.invalidate(); scheduleRefresh() }
        }
        p.terminationHandler = { [self] _ in // AeroSpace quit or restarted: stop trusting the cache, retry
            q.async { [self] in
                live = false; child = nil; cache.invalidate()
                q.asyncAfter(deadline: .now() + bo) { [self] in subscribe(backoff: min(bo * 2, 30)) }
            }
        }
        q.async { [self] in
            if (try? p.run()) != nil { child = p } else { q.asyncAfter(deadline: .now() + bo) { [self] in subscribe(backoff: min(bo * 2, 30)) } }
        }
    }

    func switchWorkspace(_ dir: Int, _ s: Settings, skip: Bool) {
        q.async { [self] in
            extrasOn = s.empty != .include
            // a skip swipe always asks: no event tells us a window closed on another workspace
            if !live || !cache.valid() || skip { refresh() }
            guard let list = cache.list else { return }
            if skip {
                guard let ne = cache.nonEmpty, let cur = cache.focused else { log("can't tell which workspaces have windows"); return }
                guard let to = Aerospace.target(all: Aerospace.names(list), nonEmpty: ne, current: cur, direction: dir, invert: s.invert, wrap: s.wrap) else { return }
                if options.debug { log("swipe \(dir > 0 ? "right" : "left"): skip to \(to) from \(cur), with windows: [\(ne.joined(separator: " "))]") }
                _ = run(["workspace", to])
                return
            }
            let args = Aerospace.switchArgs(direction: dir, invert: s.invert, wrap: s.wrap)
            if options.debug { log("swipe \(dir > 0 ? "right" : "left"): \(args.last ?? "") in [\(String(decoding: list, as: UTF8.self).replacingOccurrences(of: "\n", with: " "))]") }
            _ = run(args, input: list)
        }
    }

    // MARK: trackpad

    func makeTap() -> CFMachPort? {
        CGEvent.tapCreate(
            tap: .cghidEventTap, place: .headInsertEventTap, options: .listenOnly,
            eventsOfInterest: 1 << CGEventMask(NSEvent.EventType.gesture.rawValue),
            callback: { _, type, event, _ in
                if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                    if let tap = app.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                    return Unmanaged.passUnretained(event)
                }
                let s = app.settings
                if !s.enabled { app.fastSkip = FastSkip() } // or steps held when it was turned off fire on a later swipe
                if s.enabled, let ns = NSEvent(cgEvent: event) {
                    let touches = ns.allTouches().filter { !$0.isResting && $0.phase != .ended && $0.phase != .cancelled }
                        .map { (id: AnyHashable($0.identity as! NSObject), at: $0.normalizedPosition) }
                    let pts = app.palms.filter(touches, fingers: s.fingers, still: s.palmStill, moved: s.palmMoved)
                    app.swipe.configure(fingers: s.fingers, travel: s.travel, flick: s.flick, fastSpeed: s.fastSpeed, continuous: s.continuous)
                    if let dir = app.swipe.feed(pts, at: ns.timestamp) { app.stepped(dir, s) }
                    if let peak = app.swipe.ended { app.swipeEnded(peak, s) }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: nil)
    }

    func startTap() {
        guard let t = makeTap() else {
            log("can't create the event tap, retrying")
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [self] in startTap() }
            return
        }
        tap = t
        CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(nil, t, 0), .commonModes)
        if options.debug { log("listening") }
    }

    // MARK: permission

    var hasInputMonitoring: Bool { CGPreflightListenEventAccess() }

    /// macOS applies a new Input Monitoring grant to a fresh process only: start over instead of listening on a tap
    /// that stays deaf.
    func relaunch() -> Never {
        q.sync { child?.terminate() }
        // execv doesn't search PATH, and argv[0] is just "aeroswipe" when started by name
        execv(Bundle.main.executablePath ?? CommandLine.arguments[0], CommandLine.unsafeArgv)
        log("can't restart; quit and reopen AeroSwipe")
        exit(1)
    }

    /// Forgets AeroSwipe's grant (a rebuilt or upgraded app keeps a dead one) and starts over, which asks again.
    func resetPermissionAndRelaunch() -> Never {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", "ListenEvent", Bundle.main.bundleIdentifier ?? "dev.drumandbytes.aeroswipe"]
        try? p.run()
        p.waitUntilExit()
        relaunch()
    }

    func stepped(_ dir: Int, _ s: Settings) {
        if calibrating { return } // the calibrating swipe only measures
        guard s.empty == .fast else { return switchWorkspace(dir, s, skip: s.empty == .skip) }
        for m in fastSkip.step(dir, peak: swipe.peak, fastSpeed: s.fastSpeed) { switchWorkspace(m.dir, s, skip: m.skip) }
    }

    func swipeEnded(_ peak: CGFloat, _ s: Settings) {
        let held = fastSkip.end(peak: peak, fastSpeed: s.fastSpeed)
        let calibrated = calibrating
        if calibrated {
            calibrate(peak)
        } else if s.empty == .fast {
            for m in held { switchWorkspace(m.dir, s, skip: m.skip) }
        }
        let fast = calibrated || peak >= s.fastSpeed
        lastSwipe = (peak, fast)
        if options.debug { log(String(format: "swipe ended at %.2f/s", Double(peak)) + (fast ? " (fast)" : "")) }
        NotificationCenter.default.post(name: App.didSwipe, object: nil,
                                        userInfo: ["speed": Double(peak), "fast": fast, "calibrated": calibrated])
    }

    func calibrate(_ peak: CGFloat) {
        calibrating = false
        settings.fastSpeed = Settings.calibrated(Double(peak))
        Store.write(Settings.Key.fastSpeed.rawValue, settings.stored(.fastSpeed))
        Store.announce()
    }

    /// Questions from the `aeroswipe` command line (see `Store.ask`).
    func answer(_ question: Store.Question) {
        var reply: [String: Any] = [:]
        switch question {
        case .status:
            reply["inputMonitoring"] = hasInputMonitoring
            if let l = lastSwipe { reply["lastSpeed"] = Double(l.speed); reply["lastFast"] = l.fast }
        case .calibrate:
            calibrating = !overridden.contains(.fastSpeed)
            reply["calibrating"] = calibrating
        case .cancel: calibrating = false
        case .relaunch: relaunch()
        }
        DistributedNotificationCenter.default().postNotificationName(Store.answer, object: question.rawValue, userInfo: reply, deliverImmediately: true)
    }

    func reloadSettings() {
        settings = Settings(read: Store.read, overrides: options.overrides)
        let want = settings.empty != .include
        q.async { [self] in extrasOn = want }
        statusBar?.refresh()
    }

    // MARK: start

    func start() -> Never {
        // One copy only. Opening the app again (Finder, `open`, a second launch) shows the settings window of the
        // running one, which is how you reach it with the menu bar icon hidden.
        if let id = Bundle.main.bundleIdentifier,
           NSRunningApplication.runningApplications(withBundleIdentifier: id).contains(where: { $0.processIdentifier != getpid() }) {
            Store.announce(Store.showSettings)
            exit(0)
        }
        let nsapp = NSApplication.shared
        nsapp.setActivationPolicy(.accessory)
        nsapp.delegate = delegate
        settings = Settings(read: Store.read, overrides: options.overrides)
        // `aeroswipe set` posts this; a plain `defaults write` doesn't, so the menu re-reads when it opens
        DistributedNotificationCenter.default().addObserver(forName: Store.changed, object: nil, queue: .main) { [self] _ in reloadSettings() }
        DistributedNotificationCenter.default().addObserver(forName: Store.showSettings, object: nil, queue: .main) { [self] _ in statusBar?.showSettings() }
        DistributedNotificationCenter.default().addObserver(forName: Store.ask, object: nil, queue: .main) { [self] n in
            if let q = (n.object as? String).flatMap(Store.Question.init) { answer(q) }
        }
        // Monitors plugged in or out change which workspaces belong to the focused one; AeroSpace sends no event for that.
        CGDisplayRegisterReconfigurationCallback({ _, _, _ in app.q.async { app.cache.invalidate() } }, nil)
        subscribe()
        // The child dies with us: on SIGTERM/SIGINT stop it; after SIGKILL its next write hits a closed pipe.
        for sig in [SIGTERM, SIGINT] {
            signal(sig, SIG_IGN)
            let src = DispatchSource.makeSignalSource(signal: sig, queue: q)
            src.setEventHandler { [self] in child?.terminate(); exit(0) }
            src.resume()
            signals.append(src)
        }
        statusBar = StatusBarController(app: self)

        // Ask the system instead of trusting the tap: without Input Monitoring it is refused or created but never
        // fed events.
        if hasInputMonitoring {
            startTap()
        } else {
            log("Input Monitoring not granted: allow AeroSwipe in System Settings > Privacy & Security > Input Monitoring")
            _ = CGRequestListenEventAccess()
            permissionTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [self] _ in
                guard hasInputMonitoring else { return }
                log("Input Monitoring granted, restarting")
                relaunch()
            }
        }
        // first run: show the window so the permission and settings are in view
        // An upgraded copy has a new ad-hoc signature and can keep a dead Input Monitoring grant that nothing reports:
        // show the window once per version so the permission and its Reset button are in view.
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
        if Store.read("welcomed") == nil || Store.read("lastVersion") as? String != version {
            Store.write("welcomed", true)
            Store.write("lastVersion", version)
            DispatchQueue.main.async { [self] in statusBar?.showSettings() }
        }
        nsapp.run()
        exit(0)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    // Every "opened while running" (Finder, `open`) ends up here, also with the menu bar icon hidden.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        app.statusBar?.showSettings()
        return true
    }
}
