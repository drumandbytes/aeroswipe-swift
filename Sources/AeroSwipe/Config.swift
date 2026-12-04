import AppKit
import CoreGraphics
import Foundation
import ServiceManagement

/// What the user tunes. Stored in the app's preferences (`dev.drumandbytes.aeroswipe`), so the settings window,
/// the `aeroswipe set` command and `defaults write` all edit the same values:
///
///   aeroswipe set fingers 4
///   defaults write dev.drumandbytes.aeroswipe travel -float 0.2
struct Settings: Equatable {
    static let fingerRange = 2...5
    static let travelRange: ClosedRange<CGFloat> = 0.04...0.40
    static let fastSpeedRange: ClosedRange<CGFloat> = 0.5...15.0 // trackpad widths per second
    static let palmStillRange: ClosedRange<CGFloat> = 0.002...0.05
    static let palmMovedRange: ClosedRange<CGFloat> = 0.02...0.20

    /// What a swipe does with workspaces that have no windows.
    enum EmptyMode: String, CaseIterable {
        case include // step through every workspace
        case skip // go to the next one with windows
        case fast // step through every workspace, but a fast swipe goes to the next one with windows
    }

    enum Key: String, CaseIterable {
        case fingers, travel, flick, invert, wrap, enabled, icon, empty, fastSpeed, continuous, palmStill, palmMoved
    }

    struct Invalid: Error, Equatable { let message: String }

    var fingers = 3
    var travel: CGFloat = 0.12
    var continuous = true // keep swiping to go further, one workspace per `travel` of movement
    var flick = true // a fast swipe reacts after a shorter distance
    var invert = false // swipe right = previous instead of next
    var wrap = false
    var enabled = true
    var icon = true
    var empty = EmptyMode.include
    static let defaultFastSpeed: CGFloat = 6.0 // between ordinary swipes (2 to 3) and fast ones (9 to 10), measured on one trackpad
    var fastSpeed = Settings.defaultFastSpeed
    /// An extra touch that moves less than `palmStill` while another moves `palmMoved` is a palm (shares of the
    /// trackpad width). First guesses, not measured on a trackpad.
    static let defaultPalmStill: CGFloat = 0.01
    static let defaultPalmMoved: CGFloat = 0.05
    var palmStill = Settings.defaultPalmStill
    var palmMoved = Settings.defaultPalmMoved

    /// A little under the calibrating swipe's peak speed, so the same swipe counts as fast next time.
    static func calibrated(_ peak: Double) -> CGFloat {
        min(max(CGFloat(peak * 0.85), fastSpeedRange.lowerBound), fastSpeedRange.upperBound)
    }

    init() {}

    /// `read` gives the stored value of a key. Out-of-range or mistyped values (a hand-written `defaults write`) fall back
    /// to the default or the nearest limit. `overrides` (command-line flags) win over what is stored.
    init(read: (String) -> Any?, overrides: [Key: String] = [:]) {
        if let f = read("fingers") as? Int, Self.fingerRange.contains(f) { fingers = f }
        if let t = read("travel") as? Double {
            travel = min(max(CGFloat(t), Self.travelRange.lowerBound), Self.travelRange.upperBound)
        }
        if let v = read("flick") as? Bool { flick = v }
        if let v = read("continuous") as? Bool { continuous = v }
        if let v = read("invert") as? Bool { invert = v }
        if let v = read("wrap") as? Bool { wrap = v }
        if let v = read("enabled") as? Bool { enabled = v }
        if let v = read("icon") as? Bool { icon = v }
        if let v = (read("empty") as? String).flatMap(EmptyMode.init) { empty = v }
        if let v = read("fastSpeed") as? Double {
            fastSpeed = min(max(CGFloat(v), Self.fastSpeedRange.lowerBound), Self.fastSpeedRange.upperBound)
        }
        if let v = read("palmStill") as? Double {
            palmStill = min(max(CGFloat(v), Self.palmStillRange.lowerBound), Self.palmStillRange.upperBound)
        }
        if let v = read("palmMoved") as? Double {
            palmMoved = min(max(CGFloat(v), Self.palmMovedRange.lowerBound), Self.palmMovedRange.upperBound)
        }
        // `defaults write … fingers 4` without -int stores a string
        for key in Key.allCases { if let text = read(key.rawValue) as? String { try? apply(key, text) } }
        for (key, text) in overrides { try? apply(key, text) }
    }

    /// Sets one key from text, the way the command line and `aeroswipe set` give it.
    mutating func apply(_ key: Key, _ text: String) throws {
        switch key {
        case .fingers:
            guard let n = Int(text), Self.fingerRange.contains(n) else {
                throw Invalid(message: "fingers takes \(Self.fingerRange.lowerBound) to \(Self.fingerRange.upperBound)")
            }
            fingers = n
        case .travel:
            guard let t = Double(text), Self.travelRange.contains(CGFloat(t)) else {
                throw Invalid(message: "travel takes \(Self.travelRange.lowerBound) to \(Self.travelRange.upperBound) (a share of the trackpad width)")
            }
            travel = CGFloat(t)
        case .empty:
            guard let m = EmptyMode(rawValue: text) else {
                throw Invalid(message: "empty takes \(EmptyMode.allCases.map(\.rawValue).joined(separator: ", "))")
            }
            empty = m
        case .fastSpeed:
            guard let v = Double(text), Self.fastSpeedRange.contains(CGFloat(v)) else {
                throw Invalid(message: "fastSpeed takes \(Self.fastSpeedRange.lowerBound) to \(Self.fastSpeedRange.upperBound) (trackpad widths per second)")
            }
            fastSpeed = CGFloat(v)
        case .palmStill:
            guard let v = Double(text), Self.palmStillRange.contains(CGFloat(v)) else {
                throw Invalid(message: "palmStill takes \(Self.palmStillRange.lowerBound) to \(Self.palmStillRange.upperBound) (a share of the trackpad width)")
            }
            palmStill = CGFloat(v)
        case .palmMoved:
            guard let v = Double(text), Self.palmMovedRange.contains(CGFloat(v)) else {
                throw Invalid(message: "palmMoved takes \(Self.palmMovedRange.lowerBound) to \(Self.palmMovedRange.upperBound) (a share of the trackpad width)")
            }
            palmMoved = CGFloat(v)
        case .flick, .invert, .wrap, .enabled, .icon, .continuous:
            guard let b = Bool(text) else { throw Invalid(message: "\(key.rawValue) takes true or false") }
            switch key {
            case .flick: flick = b
            case .continuous: continuous = b
            case .invert: invert = b
            case .wrap: wrap = b
            case .icon: icon = b
            default: enabled = b
            }
        }
    }

    func stored(_ key: Key) -> Any {
        switch key {
        case .fingers: return fingers
        case .travel: return Double(travel)
        case .flick: return flick
        case .continuous: return continuous
        case .invert: return invert
        case .wrap: return wrap
        case .enabled: return enabled
        case .icon: return icon
        case .empty: return empty.rawValue
        case .fastSpeed: return Double(fastSpeed)
        case .palmStill: return Double(palmStill)
        case .palmMoved: return Double(palmMoved)
        }
    }

    func text(_ key: Key) -> String {
        if let d = stored(key) as? Double { return String(format: "%g", d) }
        return "\(stored(key))"
    }
}

enum Store {
    static let id = "dev.drumandbytes.aeroswipe" as CFString
    static let changed = Notification.Name("dev.drumandbytes.aeroswipe.settings-changed")
    static let showSettings = Notification.Name("dev.drumandbytes.aeroswipe.show-settings")
    static let ask = Notification.Name("dev.drumandbytes.aeroswipe.ask")
    static let answer = Notification.Name("dev.drumandbytes.aeroswipe.answer")

    enum Question: String {
        case status // answers inputMonitoring, and lastSpeed and lastFast after a swipe
        case calibrate // the next swipe sets fastSpeed; answers calibrating, false when a flag locks it
        case cancel // stop calibrating
        case relaunch // after the permission was reset
    }

    static func read(_ key: String) -> Any? { CFPreferencesCopyAppValue(key as CFString, id) }

    static func write(_ key: String, _ value: Any?) {
        CFPreferencesSetAppValue(key as CFString, value as CFPropertyList?, id)
        CFPreferencesAppSynchronize(id)
    }

    static func resetAll() {
        for key in Settings.Key.allCases { write(key.rawValue, nil) }
        announce()
    }

    static var appIsRunning: Bool {
        NSRunningApplication.runningApplications(withBundleIdentifier: id as String).contains { $0.processIdentifier != getpid() }
    }

    /// Asks the running AeroSwipe and waits for its answer. Nil when none runs or it doesn't answer in time.
    static func ask(_ question: Question, timeout: TimeInterval = 2) -> [AnyHashable: Any]? {
        guard appIsRunning else { return nil }
        var reply: [AnyHashable: Any]?
        let center = DistributedNotificationCenter.default()
        let token = center.addObserver(forName: answer, object: question.rawValue, queue: .main) { reply = $0.userInfo ?? [:] }
        defer { center.removeObserver(token) }
        center.postNotificationName(ask, object: question.rawValue, userInfo: nil, deliverImmediately: true)
        let end = Date().addingTimeInterval(timeout)
        while reply == nil, Date() < end { RunLoop.main.run(mode: .default, before: min(end, Date().addingTimeInterval(0.1))) }
        return reply
    }

    /// Tells a running AeroSwipe to re-read, so `aeroswipe set` takes effect at once.
    static func announce(_ name: Notification.Name = changed) {
        DistributedNotificationCenter.default().postNotificationName(name, object: nil, userInfo: nil, deliverImmediately: true)
    }
}

/// Launch at login, kept by macOS itself (not in the preferences).
enum LoginItem {
    static var status: SMAppService.Status { SMAppService.mainApp.status }

    static func set(_ on: Bool) throws {
        if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
    }

    static var text: String {
        switch status {
        case .enabled: return "on"
        case .requiresApproval: return "needs approval in System Settings > General > Login Items"
        default: return "off"
        }
    }
}
