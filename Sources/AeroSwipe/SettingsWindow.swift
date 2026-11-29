import AppKit
import CoreGraphics
import ServiceManagement
import SwiftUI

/// Mirrors `App.settings`, the permission and the login item. The window writes straight through: each change is
/// applied at once and stores just its own key.
final class SettingsModel: ObservableObject {
    @Published var settings = Settings()
    @Published var inputMonitoring = false
    @Published var loginStatus = LoginItem.status
    @Published var loginError: String?
    @Published var confirmReset = false // in the model, not @State: that macro needs Xcode's SwiftUI plugin
    @Published var iconStyle = SystemIconStyle.current
    @Published var lastSpeed: Double? // of the latest swipe, to calibrate the skip speed against
    private unowned let app: App

    init(app: App) {
        self.app = app
        NotificationCenter.default.addObserver(forName: App.didSwipe, object: nil, queue: .main) { [weak self] n in
            self?.lastSpeed = n.userInfo?["speed"] as? Double
        }
        refresh()
    }

    func refresh() {
        // a `defaults write` posts nothing: read the stored values again each time the window looks
        app.settings = Settings(read: Store.read, overrides: app.options.overrides)
        settings = app.settings
        inputMonitoring = app.hasInputMonitoring
        loginStatus = LoginItem.status
        iconStyle = SystemIconStyle.current
    }

    func update(_ key: Settings.Key, _ change: (inout Settings) -> Void) {
        change(&app.settings)
        settings = app.settings
        Store.write(key.rawValue, app.settings.stored(key))
        app.statusBar?.refresh()
    }

    func setLogin(_ on: Bool) {
        do { try LoginItem.set(on); loginError = nil } catch { loginError = error.localizedDescription }
        loginStatus = LoginItem.status
    }

    var locked: Set<Settings.Key> { app.overridden }
    func resetPermission() { app.resetPermissionAndRelaunch() }
}

struct SettingsView: View {
    @ObservedObject var model: SettingsModel

    private func bind<T>(_ key: Settings.Key, _ path: WritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(get: { model.settings[keyPath: path] }, set: { v in model.update(key) { $0[keyPath: path] = v } })
    }

    private var travel: Binding<Double> {
        Binding(get: { Double(model.settings.travel) }, set: { v in model.update(.travel) { $0.travel = CGFloat(v) } })
    }

    private var skipSpeed: Binding<Double> {
        Binding(get: { Double(model.settings.skipSpeed) }, set: { v in model.update(.skipSpeed) { $0.skipSpeed = CGFloat(v) } })
    }

    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String

    var body: some View {
        TabView {
            gesture.tabItem { Label("Gesture", systemImage: "hand.draw") }
            workspaces.tabItem { Label("Workspaces", systemImage: "square.grid.2x2") }
            general.tabItem { Label("General", systemImage: "gearshape") }
            about.tabItem { Label("About", systemImage: "info.circle") }
        }
        .frame(width: 460, height: 440)
        .environment(\.systemIconStyle, model.iconStyle)
        .windowGlass()
        .confirmationDialog("Reset the Input Monitoring permission?", isPresented: $model.confirmReset) {
            Button("Reset and Relaunch", role: .destructive) { model.resetPermission() }
        } message: {
            Text("AeroSwipe forgets its permission and restarts, then asks again.")
        }
    }

    private var lockedNote: some View {
        Group {
            if !model.locked.isEmpty {
                Section {
                    Text("Set on the command line for this run: " + model.locked.map { "--\($0.rawValue)" }.sorted().joined(separator: ", "))
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var gesture: some View {
        Form {
            lockedNote
            Section {
                Toggle(isOn: bind(.enabled, \.enabled)) { Tile("Swipe between workspaces", "power", .green) }
                    .disabled(model.locked.contains(.enabled))
            }
            Section {
                Picker(selection: bind(.fingers, \.fingers)) {
                    ForEach(Settings.fingerRange, id: \.self) { Text("\($0)").tag($0) }
                } label: { Tile("Fingers", "hand.raised.fingers.spread", .blue) }
                .pickerStyle(.segmented)
                .disabled(model.locked.contains(.fingers))

                LabeledContent {
                    HStack {
                        Slider(value: travel, in: Double(Settings.travelRange.lowerBound)...Double(Settings.travelRange.upperBound))
                            .frame(width: 140)
                        Text("\(Int((model.settings.travel * 100).rounded()))%")
                            .monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                    }
                } label: { Tile("Distance", "arrow.left.and.right", .indigo) }
                .disabled(model.locked.contains(.travel))
                .help("How far the fingers must move, as a share of the trackpad width. Smaller reacts sooner.")

                Toggle(isOn: bind(.flick, \.flick)) { Tile("Fast swipes react sooner", "hare", .orange) }
                    .disabled(model.locked.contains(.flick))
                    .help("A quick flick needs only half the distance.")
            } footer: {
                Text("macOS also uses three- and four-finger swipes (System Settings → Trackpad → More Gestures). Turn those off or move them, or both react.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    /// Speeds are shown as the time to cross the whole trackpad: shorter means faster.
    private var speedHint: String {
        let limit = Double(model.settings.skipSpeed)
        guard let v = model.lastSpeed else {
            return "Swipe once, as fast as you want a fast swipe to be: the time it took shows here, and you can use it as the limit."
        }
        return String(format: "Your last swipe would cross the pad in %.2f s. %@", 1 / v, v >= limit ? "That skips empty workspaces." : "That stops at every workspace.")
    }

    private var workspaces: some View {
        Form {
            lockedNote
            Section {
                Toggle(isOn: bind(.invert, \.invert)) { Tile("Swipe right goes to the previous workspace", "arrow.left.arrow.right", .purple) }
                    .disabled(model.locked.contains(.invert))
                Toggle(isOn: bind(.wrap, \.wrap)) { Tile("Wrap around at the first and last workspace", "repeat", .teal) }
                    .disabled(model.locked.contains(.wrap))
            }
            Section {
                Picker(selection: bind(.empty, \.empty)) {
                    Text("Include them").tag(Settings.EmptyMode.include)
                    Text("Skip them").tag(Settings.EmptyMode.skip)
                    Text("Skip on a fast swipe").tag(Settings.EmptyMode.fast)
                } label: { Tile("Empty workspaces", "square.dashed", .pink) }
                .disabled(model.locked.contains(.empty))
                if model.settings.empty == .fast {
                    LabeledContent {
                        HStack {
                            Slider(value: skipSpeed, in: Double(Settings.skipSpeedRange.lowerBound)...Double(Settings.skipSpeedRange.upperBound))
                                .frame(width: 140)
                            Text(String(format: "%.2f s", 1 / Double(model.settings.skipSpeed)))
                                .monospacedDigit().foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
                        }
                    } label: { Tile("A fast swipe crosses the pad in under", "gauge.with.dots.needle.67percent", .red) }
                    .disabled(model.locked.contains(.skipSpeed))
                    if let v = model.lastSpeed {
                        Button("Use my last swipe (\(String(format: "%.2f", 1 / v)) s)") {
                            model.update(.skipSpeed) { $0.skipSpeed = min(max(CGFloat(v), Settings.skipSpeedRange.lowerBound), Settings.skipSpeedRange.upperBound) }
                        }
                        .disabled(model.locked.contains(.skipSpeed))
                    }
                }
            } footer: {
                if model.settings.empty == .fast {
                    Text(speedHint)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    private var general: some View {
        Form {
            Section {
                Toggle(isOn: Binding(get: { model.loginStatus == .enabled }, set: { model.setLogin($0) })) {
                    Tile("Launch at login", "sunrise", .orange)
                }
                if model.loginStatus == .requiresApproval {
                    Button("Allow in Login Items…") { SMAppService.openSystemSettingsLoginItems() }
                }
                if let error = model.loginError { Text(error).font(.footnote).foregroundStyle(.red) }
                Toggle(isOn: bind(.icon, \.icon)) { Tile("Show menu bar icon", "menubar.rectangle", .indigo) }
                    .disabled(model.locked.contains(.icon))
            } footer: {
                if !model.settings.icon { Text("Open AeroSwipe again to bring this window back.") }
            }

            Section {
                LabeledContent {
                    HStack(spacing: 6) {
                        Image(systemName: model.inputMonitoring ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(model.inputMonitoring ? .green : .red)
                        Text(model.inputMonitoring ? "Granted" : "Not granted").foregroundStyle(.secondary)
                    }
                } label: { Tile("Input Monitoring", "keyboard.badge.eye", .blue) }
                Button { NSWorkspace.shared.open(Links.inputMonitoringPane) } label: {
                    Label("Open Input Monitoring…", systemImage: "arrow.up.forward.app")
                }
                Button { model.confirmReset = true } label: { Label("Reset Permission and Relaunch…", systemImage: "lock.rotation") }
            } header: { Text("Permission") } footer: {
                Text("Reading the trackpad needs Input Monitoring. A new or upgraded copy of AeroSwipe can keep a dead grant: resetting asks again.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    private var about: some View {
        Form {
            Section {
                VStack(spacing: 6) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                    VStack(spacing: 2) {
                        Text("AeroSwipe").font(.title2.bold())
                        Text(version.map { "Version \($0)" } ?? "Development build").foregroundStyle(.secondary)
                    }
                    Text("Swipe between AeroSpace workspaces with the trackpad, per monitor.")
                        .multilineTextAlignment(.center).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity)
            }
            Section {
                link("Help", "questionmark.circle", Links.help, .blue)
                link("Source on GitHub", "chevron.left.forwardslash.chevron.right", Links.repo, .gray)
                Link(destination: Links.projects) {
                    Label { Text("Part of Drumandbytes") } icon: { orgIcon }
                }.buttonStyle(.plain)
            } footer: {
                Text("MIT licensed. The idea comes from acsandmann/aerospace-swipe.")
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }

    /// The organisation's logo from the bundle, or a plain tile when running outside the app bundle.
    @ViewBuilder private var orgIcon: some View {
        if let logo = Bundle.main.image(forResource: "drumandbytes") {
            Image(nsImage: logo).resizable().frame(width: 24, height: 24)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        } else {
            IconTile(symbol: "square.grid.2x2", color: .orange, size: 24)
        }
    }

    private func link(_ title: String, _ symbol: String, _ url: URL, _ color: Color) -> some View {
        Link(destination: url) { Tile(title, symbol, color) }.buttonStyle(.plain)
    }
}

/// Row label: an `IconTile` plus the title, in the style of System Settings.
private struct Tile: View {
    let title: String
    let symbol: String
    let color: Color

    init(_ title: String, _ symbol: String, _ color: Color) {
        self.title = title
        self.symbol = symbol
        self.color = color
    }

    var body: some View {
        Label { Text(title) } icon: { IconTile(symbol: symbol, color: color, size: 24) }
    }
}

final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    let model: SettingsModel
    private var timer: Timer?

    init(app: App) {
        model = SettingsModel(app: app)
        let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(model: model)))
        window.title = "AeroSwipe Settings"
        window.styleMask = [.titled, .closable, .miniaturizable]
        window.applyGlassChrome()
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show() {
        model.refresh()
        // accessory app: activate or the window opens behind
        NSApp.activate(ignoringOtherApps: true)
        // center() runs before the hosted content has sized the window and can push the top under the menu bar;
        // place it by hand inside the visible area instead
        if let window, let area = (window.screen ?? NSScreen.main)?.visibleFrame {
            window.layoutIfNeeded()
            let size = window.frame.size
            window.setFrameOrigin(NSPoint(x: area.midX - size.width / 2, y: max(area.minY, area.midY - size.height / 2)))
        }
        window?.makeKeyAndOrderFront(nil)
        // the permission and `aeroswipe set` change while the window is open
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.model.refresh() }
    }

    func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
    }
}
