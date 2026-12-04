import CoreGraphics
import Foundation
import Testing
@testable import AeroSwipe

private func pts(_ x: CGFloat, _ y: CGFloat = 0.5, n: Int = 3) -> [CGPoint] {
    Array(repeating: CGPoint(x: x, y: y), count: n)
}

@Suite struct SwipeTests {
    @Test func rightSwipeFiresOnceUntilFingersLift() {
        var s = Swipe()
        #expect(s.feed(pts(0.5)) == nil)
        #expect(s.feed(pts(0.55)) == nil) // below the travel threshold
        #expect(s.feed(pts(0.7)) == 1)
        #expect(s.feed(pts(0.9)) == nil) // once per touch
        #expect(s.feed([]) == nil) // lift resets
        #expect(s.feed(pts(0.5)) == nil)
        #expect(s.feed(pts(0.3)) == -1)
    }

    @Test func verticalMovementDoesNotFire() {
        var s = Swipe()
        #expect(s.feed(pts(0.5, 0.5)) == nil)
        #expect(s.feed(pts(0.55, 0.9)) == nil)
    }

    @Test func aCountThatFlickersAfterFiringDoesNotFireAgain() {
        var s = Swipe()
        #expect(s.feed(pts(0.5)) == nil)
        #expect(s.feed(pts(0.7)) == 1)
        #expect(s.feed(pts(0.7, n: 4)) == nil) // a fourth contact appears...
        #expect(s.feed(pts(0.7)) == nil) // ...and goes: the start is new, nothing fires yet
        #expect(s.feed(pts(0.95)) == nil) // far enough, but still the same touch
        #expect(s.feed([]) == nil) // everything lifts: re-armed
        #expect(s.feed(pts(0.5)) == nil)
        #expect(s.feed(pts(0.7)) == 1)
    }

    @Test func otherFingerCountsAreIgnoredAndRestartTheSwipe() {
        var s = Swipe()
        #expect(s.feed(pts(0.5)) == nil)
        #expect(s.feed(pts(0.5, n: 2)) == nil) // a finger lifted: reset
        #expect(s.feed(pts(0.9)) == nil) // new start here, no jump from 0.5
        #expect(s.feed(pts(0.5)) == -1)
    }

    @Test func aFastSwipeReactsAfterAShorterDistance() {
        // 0.07 of the width in 40 ms is 1.75 widths/s: a flick, so half of the 0.12 distance is enough
        var s = Swipe()
        #expect(s.feed(pts(0.50), at: 0.00) == nil)
        #expect(s.feed(pts(0.54), at: 0.02) == nil)
        #expect(s.feed(pts(0.57), at: 0.04) == 1)
        // the same distance slowly (0.07 over 0.7 s) is not enough
        var slow = Swipe()
        #expect(slow.feed(pts(0.50), at: 0.0) == nil)
        for i in 1...7 { #expect(slow.feed(pts(0.50 + 0.01 * CGFloat(i)), at: 0.1 * Double(i)) == nil) }
    }

    @Test func flickCanBeTurnedOffAndNeverReactsToTinyMoves() {
        var off = Swipe(fingers: 3, travel: 0.12, flick: false)
        #expect(off.feed(pts(0.50), at: 0.00) == nil)
        #expect(off.feed(pts(0.57), at: 0.04) == nil) // fast, but flick is off
        var tiny = Swipe(fingers: 3, travel: 0.04, flick: true)
        #expect(tiny.feed(pts(0.50), at: 0.00) == nil)
        #expect(tiny.feed(pts(0.515), at: 0.005) == nil) // very fast, 0.015 < the 0.03 floor
    }

    @Test func aFlickMustGoTheWayTheFingersMove() {
        var s = Swipe()
        #expect(s.feed(pts(0.50), at: 0.00) == nil)
        #expect(s.feed(pts(0.58), at: 0.04) == 1) // fast right...
        var back = Swipe()
        #expect(back.feed(pts(0.50), at: 0.00) == nil)
        #expect(back.feed(pts(0.47), at: 0.02) == nil) // a quick jitter left, 0.03: at the floor but not past it
        #expect(back.feed(pts(0.52), at: 0.30) == nil) // now slow and to the right of the start: no flick credit
    }

    @Test func fingerCountAndTravelAreConfigurable() {
        var s = Swipe(fingers: 4, travel: 0.3)
        #expect(s.feed(pts(0.5, n: 3)) == nil)
        #expect(s.feed(pts(0.5, n: 4)) == nil)
        #expect(s.feed(pts(0.7, n: 4)) == nil) // 0.2 < 0.3
        #expect(s.feed(pts(0.85, n: 4)) == 1)
    }
}

@Suite struct ListCacheTests {
    @Test func validityFollowsSetInvalidateAndAge() {
        var c = ListCache()
        #expect(!c.valid())
        let t0 = Date()
        c.set(Data("1\n2".utf8), now: t0)
        #expect(c.valid(now: t0.addingTimeInterval(ListCache.maxAge - 1)))
        #expect(!c.valid(now: t0.addingTimeInterval(ListCache.maxAge + 1)))
        c.invalidate()
        #expect(!c.valid(now: t0))
        #expect(c.list == nil)
    }
}

@Suite struct OptionsTests {
    @Test func defaultsRunWithoutOverrides() throws {
        #expect(try Options.parse([]) == Options())
    }

    @Test func flagsBecomeOverrides() throws {
        let o = try Options.parse(["--fingers", "4", "--travel", "0.2", "--invert", "--wrap", "--debug", "--aerospace", "/x/aerospace"])
        #expect(o.overrides == [.fingers: "4", .travel: "0.2", .invert: "true", .wrap: "true"])
        #expect(o.debug)
        #expect(o.aerospace == "/x/aerospace")
        #expect(o.command == .run)
    }

    @Test func everySettingTakesAFlagForm() throws {
        #expect(try Options.parse(["--no-flick"]).overrides == [.flick: "false"])
        #expect(try Options.parse(["--flick"]).overrides == [.flick: "true"])
        #expect(try Options.parse(["--enabled=false", "--icon=false", "--travel=0.3"]).overrides
            == [.enabled: "false", .icon: "false", .travel: "0.3"])
    }

    @Test func subcommands() throws {
        #expect(try Options.parse(["login"]).command == .login(nil))
        #expect(try Options.parse(["login", "on"]).command == .login(true))
        #expect(try Options.parse(["login", "off"]).command == .login(false))
        #expect(try Options.parse(["settings"]).command == .show)
        #expect(try Options.parse(["reset"]).command == .reset)
        #expect(try Options.parse(["set", "fingers", "4"]).command == .set(.fingers, "4"))
        #expect(try Options.parse(["set", "enabled", "false"]).command == .set(.enabled, "false"))
    }

    @Test(arguments: [["--fingers", "9"], ["--fingers"], ["--travel", "0"], ["--travel", "2"], ["--nope"],
                      ["set"], ["set", "speed", "1"], ["set", "fingers"], ["set", "fingers", "1"], ["set", "wrap", "maybe"],
                      ["login", "maybe"], ["--icon=maybe"], ["--speed=1"], ["--fingers=9"], ["--travel="]])
    func badInputIsRejected(args: [String]) {
        #expect(throws: Options.Invalid.self) { try Options.parse(args) }
    }
}

@Suite struct SettingsTests {
    private func read(_ values: [String: Any]) -> (String) -> Any? { { values[$0] } }

    @Test func nothingStoredGivesTheDefaults() {
        #expect(Settings(read: { _ in nil }) == Settings())
    }

    @Test func storedValuesAreUsedAndBadOnesFallBack() {
        let s = Settings(read: read(["fingers": 4, "travel": 0.2, "invert": true, "wrap": true, "enabled": false, "flick": false, "icon": false]))
        #expect(s.fingers == 4 && s.invert && s.wrap && !s.enabled && !s.flick && !s.icon)
        #expect(abs(s.travel - 0.2) < 1e-9)
        let bad = Settings(read: read(["fingers": 9, "travel": 5.0, "invert": "yes"]))
        #expect(bad.fingers == 3) // out of range: the default
        #expect(bad.travel == Settings.travelRange.upperBound) // clamped
        #expect(!bad.invert) // wrong type: the default
        #expect(Settings(read: read(["travel": 0.001])).travel == Settings.travelRange.lowerBound)
    }

    @Test func stringsFromAnUntypedDefaultsWriteAreAccepted() {
        let s = Settings(read: read(["fingers": "4", "travel": "0.2", "wrap": "true", "icon": "nope"]))
        #expect(s.fingers == 4 && s.wrap)
        #expect(abs(s.travel - 0.2) < 1e-9)
        #expect(s.icon) // a string that isn't a valid value changes nothing
    }

    @Test func overridesWinOverStoredValues() {
        let s = Settings(read: read(["fingers": 4, "wrap": true]), overrides: [.fingers: "5"])
        #expect(s.fingers == 5)
        #expect(s.wrap) // not overridden: stays as stored
    }

    @Test func applyValidatesAndRoundTripsThroughText() throws {
        var s = Settings()
        try s.apply(.fingers, "4")
        try s.apply(.travel, "0.25")
        try s.apply(.wrap, "true")
        #expect(s.fingers == 4 && s.wrap)
        try s.apply(.flick, "false")
        try s.apply(.icon, "false")
        #expect(!s.flick && !s.icon)
        #expect(s.text(.fingers) == "4" && s.text(.travel) == "0.25" && s.text(.wrap) == "true")
        #expect(throws: Settings.Invalid.self) { try s.apply(.fingers, "x") }
        #expect(throws: Settings.Invalid.self) { try s.apply(.travel, "1") }
        #expect(throws: Settings.Invalid.self) { try s.apply(.enabled, "1") }
        #expect(s.fingers == 4) // a rejected value changes nothing
    }

    @Test func storedValuesReadBackAsTheSameSettings() {
        var s = Settings()
        s.fingers = 5; s.travel = 0.3; s.invert = true; s.wrap = true; s.enabled = false; s.flick = false; s.icon = false
        let values = Dictionary(uniqueKeysWithValues: Settings.Key.allCases.map { ($0.rawValue, s.stored($0)) })
        #expect(Settings(read: read(values)) == s)
    }
}

@Suite struct AerospaceTests {
    @Test func swipeRightIsNextUnlessInverted() {
        #expect(Aerospace.switchArgs(direction: 1, invert: false, wrap: false) == ["workspace", "--stdin", "next"])
        #expect(Aerospace.switchArgs(direction: -1, invert: false, wrap: false).last == "prev")
        #expect(Aerospace.switchArgs(direction: 1, invert: true, wrap: false).last == "prev")
        #expect(Aerospace.switchArgs(direction: -1, invert: true, wrap: false).last == "next")
    }

    @Test func wrapAddsTheWrapAroundFlag() {
        #expect(Aerospace.switchArgs(direction: 1, invert: false, wrap: true) == ["workspace", "--stdin", "--wrap-around", "next"])
    }

    @Test func locatePrefersTheOverrideAndOtherwiseTheFirstInstalled() {
        #expect(Aerospace.locate(override: "/o/aerospace", isExecutable: { _ in true }) == "/o/aerospace")
        #expect(Aerospace.locate(override: "/o/aerospace", isExecutable: { $0 != "/o/aerospace" }) == nil)
        #expect(Aerospace.locate(override: nil, isExecutable: { $0 == "/usr/local/bin/aerospace" }) == "/usr/local/bin/aerospace")
        #expect(Aerospace.locate(override: nil, isExecutable: { _ in false }) == nil)
    }
}

@Suite struct EmptyWorkspaceTests {
    let all = ["1", "2", "3", "4", "5"]

    @Test func skipsEmptyOnesInTheDirection() {
        #expect(Aerospace.target(all: all, nonEmpty: ["1", "4"], current: "1", direction: 1, invert: false, wrap: false) == "4")
        #expect(Aerospace.target(all: all, nonEmpty: ["1", "4"], current: "4", direction: -1, invert: false, wrap: false) == "1")
        #expect(Aerospace.target(all: all, nonEmpty: ["1", "4"], current: "1", direction: -1, invert: true, wrap: false) == "4") // inverted
    }

    @Test func startsFromAnEmptyWorkspace() {
        #expect(Aerospace.target(all: all, nonEmpty: ["1", "5"], current: "3", direction: 1, invert: false, wrap: false) == "5")
        #expect(Aerospace.target(all: all, nonEmpty: ["1", "5"], current: "3", direction: -1, invert: false, wrap: false) == "1")
    }

    @Test func stopsAtTheEndWithoutWrapAndLoopsWithIt() {
        #expect(Aerospace.target(all: all, nonEmpty: ["1", "2"], current: "2", direction: 1, invert: false, wrap: false) == nil)
        #expect(Aerospace.target(all: all, nonEmpty: ["1", "2"], current: "2", direction: 1, invert: false, wrap: true) == "1")
        #expect(Aerospace.target(all: all, nonEmpty: ["1", "2"], current: "1", direction: -1, invert: false, wrap: true) == "2")
    }

    @Test func nothingToGoToIsNil() {
        #expect(Aerospace.target(all: all, nonEmpty: [], current: "3", direction: 1, invert: false, wrap: true) == nil)
        #expect(Aerospace.target(all: all, nonEmpty: ["3"], current: "3", direction: 1, invert: false, wrap: true) == nil) // only itself
        #expect(Aerospace.target(all: ["1"], nonEmpty: ["1"], current: "1", direction: 1, invert: false, wrap: true) == nil)
        #expect(Aerospace.target(all: all, nonEmpty: all, current: "x", direction: 1, invert: false, wrap: true) == nil) // unknown current
    }

    @Test func focusedFormatIsParsed() {
        let r = Aerospace.parseFocused(Data("1|false\n2|true\n3|false\nbad\n".utf8))
        #expect(r.names == ["1", "2", "3"] && r.focused == "2")
        #expect(Aerospace.parseFocused(Data()).names == [])
        #expect(Aerospace.parseFocused(Data("1|false\n".utf8)).focused == nil)
    }

    @Test func namesSplitLines() {
        #expect(Aerospace.names(Data("1\n2\n\n3 \n".utf8)) == ["1", "2", "3"])
        #expect(Aerospace.names(Data()) == [])
    }

    @Test func cacheKeepsExtrasUntilInvalidated() {
        var c = ListCache()
        c.set(Data("1\n2".utf8))
        #expect(!c.hasExtras)
        c.set(Data("1\n2".utf8), nonEmpty: ["1"], focused: "2")
        #expect(c.hasExtras)
        c.invalidate()
        #expect(!c.hasExtras)
    }

    @Test func settingsRoundTripAndValidate() throws {
        var s = Settings()
        #expect(s.continuous)
        try s.apply(.continuous, "false")
        #expect(!s.continuous)
        s = Settings()
        #expect(s.empty == .include)
        try s.apply(.empty, "fast")
        try s.apply(.fastSpeed, "3.5")
        #expect(s.empty == .fast && s.fastSpeed == 3.5)
        #expect(s.text(.empty) == "fast" && s.text(.fastSpeed) == "3.5")
        #expect(throws: Settings.Invalid.self) { try s.apply(.empty, "sometimes") }
        #expect(throws: Settings.Invalid.self) { try s.apply(.fastSpeed, "9") }
        // stored values: a typed number, or a string from an untyped `defaults write`; bad ones fall back
        let r = Settings(read: { ["empty": "skip", "fastSpeed": 99.0][$0] })
        #expect(r.empty == .skip && r.fastSpeed == Settings.fastSpeedRange.upperBound)
        #expect(Settings(read: { ["empty": "nope"][$0] }).empty == .include)
    }

    @Test func calibrationSetsFastSpeedJustUnderTheSwipe() {
        #expect(abs(Settings.calibrated(2.0) - 1.7) < 1e-9)
        #expect(Settings.calibrated(0.1) == Settings.fastSpeedRange.lowerBound)
        #expect(Settings.calibrated(50) == Settings.fastSpeedRange.upperBound)
    }

    @Test func calibrateAndPermissionCommandsParse() throws {
        #expect(try Options.parse(["calibrate"]).command == .calibrate)
        #expect(try Options.parse(["permission"]).command == .permission(reset: false))
        #expect(try Options.parse(["permission", "reset"]).command == .permission(reset: true))
        #expect(throws: Options.Invalid.self) { try Options.parse(["permission", "grant"]) }
    }

    @Test func palmThresholds() throws {
        var s = Settings()
        #expect(s.palmStill == Settings.defaultPalmStill && s.palmMoved == Settings.defaultPalmMoved)
        try s.apply(.palmStill, "0.02")
        try s.apply(.palmMoved, "0.1")
        #expect(s.text(.palmStill) == "0.02" && s.text(.palmMoved) == "0.1")
        #expect(throws: Settings.Invalid.self) { try s.apply(.palmStill, "0.5") }
        #expect(throws: Settings.Invalid.self) { try s.apply(.palmMoved, "x") }
        let r = Settings(read: { ["palmStill": 9.0, "palmMoved": "0.08"][$0] })
        #expect(r.palmStill == Settings.palmStillRange.upperBound && abs(r.palmMoved - 0.08) < 1e-9)
        #expect(try Options.parse(["--palmStill=0.03"]).overrides == [.palmStill: "0.03"])
    }

    @Test func flagsParse() throws {
        let o = try Options.parse(["--empty=skip", "--fastSpeed=3"])
        #expect(o.overrides == [.empty: "skip", .fastSpeed: "3"])
        #expect(throws: Options.Invalid.self) { try Options.parse(["--empty=never"]) }
    }

    @Test func continuousSwipeStepsOncePerTravelAndCanReverse() {
        var s = Swipe(fingers: 3, travel: 0.1, flick: false, continuous: true)
        let p = { (x: CGFloat) in [CGPoint](repeating: CGPoint(x: x, y: 0.5), count: 3) }
        #expect(s.feed(p(0.2), at: 0) == nil)
        #expect(s.feed(p(0.31), at: 1) == 1)
        #expect(s.feed(p(0.35), at: 2) == nil) // 0.04 since the last step
        #expect(s.feed(p(0.42), at: 3) == 1) // 0.11 since the last step
        #expect(s.feed(p(0.30), at: 4) == -1) // reversing goes back
        #expect(s.feed([], at: 5) == nil)
        #expect(s.feed(p(0.2), at: 6) == nil) // a new touch starts over
        var once = Swipe(fingers: 3, travel: 0.1, flick: false)
        _ = once.feed(p(0.2), at: 0)
        #expect(once.feed(p(0.31), at: 1) == 1)
        #expect(once.feed(p(0.5), at: 2) == nil) // one step per touch
    }

    @Test func peakSpeedStaysAfterTheFingersSlowDown() {
        var s = Swipe(fingers: 3, travel: 0.3, flick: false, fastSpeed: 1.0)
        let p = { (x: CGFloat) in [CGPoint](repeating: CGPoint(x: x, y: 0.5), count: 3) }
        #expect(s.feed(p(0.2), at: 0) == nil)
        #expect(s.feed(p(0.4), at: 0.1) == nil) // 2 widths/s, smoothed to 1.3
        #expect(s.feed(p(0.6), at: 0.2) == 1) // fires at 0.4 travel
        #expect(s.peak > 1.5) // reached fast
        #expect(s.feed(p(0.61), at: 0.5) == nil) // slows right down
        #expect(s.peak > 1.5) // still remembered until the fingers lift
        #expect(s.feed([], at: 0.6) == nil)
        #expect(s.ended! > 1.5) // handed over on the lift
        #expect(s.peak == 0)
        #expect(s.feed([], at: 0.7) == nil)
        #expect(s.ended == nil) // once
    }

    @Test func peakCoversTheWholeSwipeNotJustUntilItFired() {
        var s = Swipe(fingers: 3, travel: 0.1, flick: false, continuous: true)
        let p = { (x: CGFloat) in [CGPoint](repeating: CGPoint(x: x, y: 0.5), count: 3) }
        _ = s.feed(p(0.2), at: 0)
        #expect(s.feed(p(0.31), at: 1) == 1) // slow: 0.1/s
        _ = s.feed(p(0.61), at: 1.1) // speeds up after firing
        _ = s.feed([], at: 1.2)
        #expect(s.ended! > 1.5)
    }

    @Test func aSwipeThatNeverSteppedEndsWithoutASpeed() {
        var s = Swipe()
        _ = s.feed(pts(0.5), at: 0)
        _ = s.feed(pts(0.52), at: 0.1)
        _ = s.feed([], at: 0.2)
        #expect(s.ended == nil)
    }

    @Test func oneFastSpeedDecidesTheShorterDistance() {
        // 0.07 in 40 ms is 1.75 widths/s raw, 1.14 smoothed on the first sample: fast at 1, not at 2
        let p = { (x: CGFloat) in [CGPoint](repeating: CGPoint(x: x, y: 0.5), count: 3) }
        var quick = Swipe(fingers: 3, travel: 0.12, flick: true, fastSpeed: 1.0)
        _ = quick.feed(p(0.5), at: 0)
        #expect(quick.feed(p(0.57), at: 0.04) == 1)
        var strict = Swipe(fingers: 3, travel: 0.12, flick: true, fastSpeed: 2.0)
        _ = strict.feed(p(0.5), at: 0)
        #expect(strict.feed(p(0.57), at: 0.04) == nil)
    }
}

@Suite struct FastSkipTests {
    private func moves(_ m: [(dir: Int, skip: Bool)]) -> [String] { m.map { "\($0.skip ? "skip" : "step")\($0.dir)" } }

    @Test func aSlowSwipeStepsOnceTheFingersLift() {
        var f = FastSkip()
        #expect(f.step(1, peak: 0.5, fastSpeed: 1).isEmpty)
        #expect(f.step(1, peak: 0.6, fastSpeed: 1).isEmpty)
        #expect(moves(f.end(peak: 0.7, fastSpeed: 1)) == ["step1", "step1"])
        #expect(f.end(peak: 0.7, fastSpeed: 1).isEmpty) // nothing left over
    }

    @Test func aSwipeThatSpeedsUpLaterSkipsOnceTheFingersLift() {
        var f = FastSkip()
        #expect(f.step(-1, peak: 0.5, fastSpeed: 1).isEmpty)
        #expect(moves(f.end(peak: 1.4, fastSpeed: 1)) == ["skip-1"])
    }

    @Test func anAlreadyFastSwipeSkipsAtOnce() {
        var f = FastSkip()
        #expect(f.step(1, peak: 0.5, fastSpeed: 1).isEmpty)
        #expect(moves(f.step(1, peak: 1.2, fastSpeed: 1)) == ["skip1"]) // the held slow step folds into the skip
        #expect(f.end(peak: 1.2, fastSpeed: 1).isEmpty)
    }
}

@Suite struct PalmFilterTests {
    private func touches(_ fingersX: CGFloat, palm: Bool = true, n: Int = 3) -> [(id: AnyHashable, at: CGPoint)] {
        (0..<n).map { (id: AnyHashable($0), at: CGPoint(x: fingersX + CGFloat($0) * 0.05, y: 0.6)) }
            + (palm ? [(id: AnyHashable("palm"), at: CGPoint(x: 0.1, y: 0.05))] : [])
    }

    @Test func aStillPalmIsDroppedOnceTheFingersMove() {
        var f = PalmFilter()
        #expect(f.filter(touches(0.4), fingers: 3).count == 4) // nothing has moved yet
        #expect(f.filter(touches(0.5), fingers: 3).count == 3)
        #expect(f.filter(touches(0.6), fingers: 3).count == 3)
    }

    @Test func thePalmStaysDroppedAfterTheFingersLift() {
        var f = PalmFilter()
        _ = f.filter(touches(0.4), fingers: 3)
        _ = f.filter(touches(0.5), fingers: 3)
        #expect(f.filter(touches(0, n: 0), fingers: 3).isEmpty) // lets the swipe re-arm
        #expect(f.filter(touches(0.4), fingers: 3).count == 3)
    }

    @Test func fourMovingFingersStayFour() {
        var f = PalmFilter()
        _ = f.filter(touches(0.3, palm: false, n: 4), fingers: 3)
        #expect(f.filter(touches(0.5, palm: false, n: 4), fingers: 3).count == 4)
    }

    @Test func aDriftingPalmNeedsAHigherStillThreshold() {
        func drifting(_ x: CGFloat, palmX: CGFloat) -> [(id: AnyHashable, at: CGPoint)] {
            touches(x, palm: false) + [(id: AnyHashable("palm"), at: CGPoint(x: palmX, y: 0.05))]
        }
        var strict = PalmFilter()
        _ = strict.filter(drifting(0.4, palmX: 0.1), fingers: 3)
        #expect(strict.filter(drifting(0.5, palmX: 0.12), fingers: 3).count == 4)
        var loose = PalmFilter()
        _ = loose.filter(drifting(0.4, palmX: 0.1), fingers: 3, still: 0.03, moved: 0.05)
        #expect(loose.filter(drifting(0.5, palmX: 0.12), fingers: 3, still: 0.03, moved: 0.05).count == 3)
    }

    @Test func aStillAboveMovedDoesNotDropMovingFingers() {
        var f = PalmFilter()
        _ = f.filter(touches(0.4), fingers: 3, still: 0.2, moved: 0.05)
        #expect(f.filter(touches(0.5), fingers: 3, still: 0.2, moved: 0.05).count == 3)
    }

    @Test func swipesThroughAPalm() {
        var f = PalmFilter(), s = Swipe()
        var fired: [Int] = []
        for x in stride(from: 0.3, through: 0.6, by: 0.05) {
            if let d = s.feed(f.filter(touches(x), fingers: 3)) { fired.append(d) }
        }
        #expect(fired == [1])
    }
}
