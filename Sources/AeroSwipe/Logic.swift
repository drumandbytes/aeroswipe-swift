import CoreGraphics
import Foundation

/// Command line: run the app (flags override the settings for this run) or manage the stored settings.
struct Options: Equatable {
    enum Command: Equatable {
        case run
        case show
        case set(Settings.Key, String)
        case reset
        case login(Bool?) // nil = just show
        case permission(reset: Bool)
        case calibrate
    }

    var command = Command.run
    var overrides: [Settings.Key: String] = [:] // flags win over the stored settings for this run
    var aerospace: String?
    var debug = false
    var help = false
    var version = false

    struct Invalid: Error, Equatable { let message: String }

    static func parse(_ args: [String]) throws -> Options {
        var o = Options()
        var it = args.makeIterator()
        func value(_ flag: String) throws -> String {
            guard let v = it.next() else { throw Invalid(message: "\(flag) needs a value") }
            return v
        }
        func override(_ key: Settings.Key, _ text: String) throws {
            var scratch = Settings()
            do { try scratch.apply(key, text) } catch let e as Settings.Invalid { throw Invalid(message: "--\(key.rawValue): \(e.message)") }
            o.overrides[key] = text
        }
        while let a = it.next() {
            switch a {
            case "--fingers": try override(.fingers, try value(a))
            case "--travel": try override(.travel, try value(a))
            case "--invert": try override(.invert, "true")
            case "--wrap": try override(.wrap, "true")
            case "--flick": try override(.flick, "true")
            case "--no-flick": try override(.flick, "false")
            case "--aerospace": o.aerospace = try value(a)
            case "--debug": o.debug = true
            case "--help", "-h": o.help = true
            case "--version": o.version = true
            case "login":
                switch it.next() {
                case nil: o.command = .login(nil)
                case "on": o.command = .login(true)
                case "off": o.command = .login(false)
                default: throw Invalid(message: "login takes on or off")
                }
            case "settings": o.command = .show
            case "reset": o.command = .reset
            case "calibrate": o.command = .calibrate
            case "permission":
                switch it.next() {
                case nil: o.command = .permission(reset: false)
                case "reset": o.command = .permission(reset: true)
                default: throw Invalid(message: "permission takes nothing or reset")
                }
            case "set":
                guard let name = it.next(), let key = Settings.Key(rawValue: name) else {
                    throw Invalid(message: "set takes a key (\(Settings.Key.allCases.map(\.rawValue).joined(separator: ", "))) and a value")
                }
                let text = try value("set \(name)")
                var scratch = Settings()
                do { try scratch.apply(key, text) } catch let e as Settings.Invalid { throw Invalid(message: e.message) }
                o.command = .set(key, text)
            default:
                // --key=value for any setting
                let parts = a.dropFirst(2).split(separator: "=", maxSplits: 1).map(String.init)
                guard a.hasPrefix("--"), parts.count == 2, let key = Settings.Key(rawValue: parts[0]) else {
                    throw Invalid(message: "unknown option \(a)")
                }
                try override(key, parts[1])
            }
        }
        return o
    }
}

/// Fed the positions of the non-resting touches on every gesture event. Returns +1 / -1 once per swipe (fingers
/// moved right / left), then nothing until all fingers have lifted.
struct Swipe {
    /// A fast swipe (see `fastSpeed`) needs only `flickTravel` of the distance. First guesses, not measured on a real
    /// trackpad: tune them there.
    static let flickTravel: CGFloat = 0.5
    static let flickFloor: CGFloat = 0.03 // never react to less than this

    private(set) var fingers: Int
    private(set) var travel: CGFloat
    private(set) var flick: Bool
    /// Keep going while the fingers stay down: every further `travel` of movement is another step, in whichever
    /// direction the fingers move. Off: one step per touch, then quiet until all fingers lift.
    private(set) var continuous: Bool
    /// Trackpad widths per second. Decides both the shorter distance and skipping empty workspaces.
    private(set) var fastSpeed: CGFloat
    private var start: CGPoint?
    private var last: (x: CGFloat, t: TimeInterval)?
    private var speed: CGFloat = 0 // smoothed, signed
    /// Highest smoothed speed since the fingers came down, kept until they all lift: the whole swipe, not just the
    /// stretch before it fired.
    private(set) var peak: CGFloat = 0
    /// The swipe's `peak`, on the one event where all fingers lift after it stepped at least once; nil otherwise.
    private(set) var ended: CGFloat?
    private var fired = false
    private var stepped = false

    init(fingers: Int = 3, travel: CGFloat = 0.12, flick: Bool = true, fastSpeed: CGFloat = 1.0, continuous: Bool = false) {
        self.fingers = fingers
        self.travel = travel
        self.flick = flick
        self.fastSpeed = fastSpeed
        self.continuous = continuous
    }

    /// Applies new settings between events. A different finger count restarts the travel measurement.
    mutating func configure(fingers: Int, travel: CGFloat, flick: Bool, fastSpeed: CGFloat = 1.0, continuous: Bool = false) {
        if fingers != self.fingers { start = nil }
        self.fingers = fingers
        self.travel = travel
        self.flick = flick
        self.fastSpeed = fastSpeed
        self.continuous = continuous
    }

    mutating func feed(_ pts: [CGPoint], at time: TimeInterval = 0) -> Int? {
        // Without `continuous`, a finger count that flickers mid-swipe (a thumb brushing the pad) must not fire a
        // second time: only all fingers lifting re-arms. Another count just restarts the travel measurement.
        ended = nil
        guard pts.count == fingers else {
            start = nil
            last = nil
            if pts.isEmpty {
                if stepped { ended = peak }
                fired = false
                stepped = false
                peak = 0
            }
            return nil
        }
        let c = CGPoint(x: pts.map(\.x).reduce(0, +) / CGFloat(fingers),
                        y: pts.map(\.y).reduce(0, +) / CGFloat(fingers))
        defer { last = (c.x, time) }
        guard let s = start else { start = c; speed = 0; return nil }
        if let l = last, time > l.t { speed = 0.35 * speed + 0.65 * (c.x - l.x) / CGFloat(time - l.t); peak = max(peak, abs(speed)) }
        let dx = c.x - s.x, dy = c.y - s.y
        let isFlick = flick && abs(speed) >= fastSpeed && (speed > 0) == (dx > 0)
        let need = isFlick ? max(travel * Self.flickTravel, Self.flickFloor) : travel
        guard !fired, abs(dx) >= need, abs(dx) > abs(dy) else { return nil }
        if continuous {
            // the next step is measured from here, so a long swipe is one step per `travel`, not a burst
            start = c
        } else {
            fired = true
        }
        stepped = true
        return dx > 0 ? 1 : -1
    }
}

/// Holds the steps of a swipe while it is not yet fast, with `empty` set to `fast`: its speed is known only once all
/// fingers lift. A swipe already past `fastSpeed` when it steps is fast whatever comes next, so it skips at once.
struct FastSkip {
    private var held: [Int] = []

    /// The moves to make now for a step in `dir`; `peak` is the swipe's speed so far.
    mutating func step(_ dir: Int, peak: CGFloat, fastSpeed: CGFloat) -> [(dir: Int, skip: Bool)] {
        if peak >= fastSpeed {
            held = []
            return [(dir, true)]
        }
        held.append(dir)
        return []
    }

    /// The moves to make once all fingers lift: one skip in the last direction if the swipe turned out fast, else
    /// the held steps.
    mutating func end(peak: CGFloat, fastSpeed: CGFloat) -> [(dir: Int, skip: Bool)] {
        defer { held = [] }
        guard let last = held.last else { return [] }
        return peak >= fastSpeed ? [(last, true)] : held.map { ($0, false) }
    }
}

/// Drops palms resting on the trackpad, which macOS rarely flags as `isResting`. Only when there are more touches
/// than `fingers`: a touch that moves less than `still` while another moves `moved` from where it landed counts as a
/// palm until it lifts. A real four-finger swipe moves every finger, so it still counts as four.
struct PalmFilter {
    private var origins: [AnyHashable: CGPoint] = [:]
    private var palms: Set<AnyHashable> = []

    mutating func filter(_ touches: [(id: AnyHashable, at: CGPoint)], fingers: Int,
                         still: CGFloat = Settings.defaultPalmStill, moved: CGFloat = Settings.defaultPalmMoved) -> [CGPoint] {
        // a `still` above `moved` would count the moving fingers as palms too
        let still = min(still, moved)
        let ids = Set(touches.map(\.id))
        origins = origins.filter { ids.contains($0.key) }
        palms.formIntersection(ids)
        for t in touches where origins[t.id] == nil { origins[t.id] = t.at }
        func distance(_ t: (id: AnyHashable, at: CGPoint)) -> CGFloat {
            let o = origins[t.id]!
            return hypot(t.at.x - o.x, t.at.y - o.y)
        }
        let live = touches.filter { !palms.contains($0.id) }
        if live.count > fingers, live.contains(where: { distance($0) >= moved }) {
            for t in live where distance(t) < still { palms.insert(t.id) }
        }
        return touches.filter { !palms.contains($0.id) }.map(\.at)
    }
}

/// The focused monitor's workspace names exactly as AeroSpace printed them (fed back via --stdin).
struct ListCache {
    var list: Data?
    /// Filled only while the `empty` setting needs them: the focused monitor's workspaces that have windows, and the
    /// focused workspace.
    var nonEmpty: [String]?
    var focused: String?
    private var at = Date.distantPast
    static let maxAge: TimeInterval = 60 // safety net for changes no event announces

    var hasExtras: Bool { nonEmpty != nil && focused != nil }

    mutating func set(_ d: Data, nonEmpty: [String]? = nil, focused: String? = nil, now: Date = Date()) {
        list = d; self.nonEmpty = nonEmpty; self.focused = focused; at = now
    }
    mutating func invalidate() { list = nil; nonEmpty = nil; focused = nil }
    func valid(now: Date = Date()) -> Bool { list != nil && now.timeIntervalSince(at) < Self.maxAge }
}

enum Aerospace {
    static let candidates = ["/opt/homebrew/bin/aerospace", "/usr/local/bin/aerospace"]

    static func locate(override: String?, isExecutable: (String) -> Bool = FileManager.default.isExecutableFile) -> String? {
        (override.map { [$0] } ?? candidates).first(where: isExecutable)
    }

    /// `workspace next|prev` with the focused monitor's list on stdin. AeroSpace 0.20+ wants `--stdin` spelled out.
    /// Fingers moving right (direction > 0) go to the next workspace, unless inverted.
    static func switchArgs(direction: Int, invert: Bool, wrap: Bool) -> [String] {
        ["workspace", "--stdin"] + (wrap ? ["--wrap-around"] : []) + [(direction > 0) != invert ? "next" : "prev"]
    }

    static func names(_ data: Data) -> [String] {
        String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    static let focusedFormat = "%{workspace}|%{workspace-is-focused}"

    /// The names and the focused one from `list-workspaces --format focusedFormat`.
    static func parseFocused(_ data: Data) -> (names: [String], focused: String?) {
        var found: [String] = [], focused: String?
        for line in names(data) {
            let parts = line.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { continue }
            found.append(parts[0])
            if parts[1] == "true" { focused = parts[0] }
        }
        return (found, focused)
    }

    /// The nearest workspace with windows in the swipe direction, counted from `current` (which may be empty itself).
    /// `all` is the focused monitor's workspaces in order. Nil when there is none to go to; without `wrap` the end
    /// of the list stops the search.
    static func target(all: [String], nonEmpty: [String], current: String, direction: Int, invert: Bool, wrap: Bool) -> String? {
        guard let i = all.firstIndex(of: current), all.count > 1 else { return nil }
        let step = (direction > 0) != invert ? 1 : -1
        for k in 1..<all.count {
            let j = i + step * k
            if !wrap && !all.indices.contains(j) { return nil }
            let name = all[(j % all.count + all.count) % all.count]
            if nonEmpty.contains(name) { return name }
        }
        return nil
    }
}
