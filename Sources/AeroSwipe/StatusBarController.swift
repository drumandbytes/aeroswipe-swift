import AppKit

enum Links {
    static let repo = URL(string: "https://github.com/drumandbytes/aeroswipe-swift")!
    static let help = URL(string: "https://github.com/drumandbytes/aeroswipe-swift#readme")!
    static let projects = URL(string: "https://drumandbytes.com/projects/?ref=aeroswipe-swift-app")!
    static let inputMonitoringPane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!
}

/// The menu bar item. Only what is needed at a glance: pause, settings, a warning while the permission is
/// missing, quit. Everything else is in the settings window, which also opens when the app is opened again
/// (with the icon hidden that is the way back).
final class StatusBarController: NSObject, NSMenuDelegate {
    private unowned let app: App
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let enabledItem = NSMenuItem(title: "Swipe between workspaces", action: #selector(toggleEnabled), keyEquivalent: "")
    private let permissionItem = NSMenuItem(title: "Input Monitoring needed…", action: #selector(openPane), keyEquivalent: "")
    private var settingsWindow: SettingsWindowController?

    init(app: App) {
        self.app = app
        super.init()
        let menu = NSMenu()
        menu.delegate = self
        let settings = NSMenuItem(title: "Settings…", action: #selector(openSettings), keyEquivalent: ",")
        let quit = NSMenuItem(title: "Quit AeroSwipe", action: #selector(quit), keyEquivalent: "q")
        for i in [enabledItem, settings, permissionItem, quit] { i.target = self }
        enabledItem.setIcon(Self.symbol("power"))
        settings.setIcon(Self.symbol("gearshape"))
        permissionItem.setIcon(Self.symbol("exclamationmark.triangle.fill"))
        quit.setIcon(Self.symbol("xmark.circle"))
        [enabledItem, .separator(), settings, permissionItem, .separator(), quit].forEach(menu.addItem)
        item.menu = menu
        item.button?.image = NSImage(systemSymbolName: "hand.draw", accessibilityDescription: "AeroSwipe")
        item.button?.image?.isTemplate = true
        refresh()
    }

    private static func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: 13, weight: .regular))
    }

    /// Updates the menu and the icon from the current settings and permission.
    func refresh() {
        item.isVisible = app.settings.icon
        enabledItem.state = app.settings.enabled ? .on : .off
        item.button?.appearsDisabled = !app.settings.enabled
        permissionItem.isHidden = app.hasInputMonitoring
        settingsWindow?.model.refresh()
    }

    func menuWillOpen(_ menu: NSMenu) { app.reloadSettings() }

    @objc private func openSettings() { showSettings() }

    func showSettings() {
        if settingsWindow == nil { settingsWindow = SettingsWindowController(app: app) }
        settingsWindow?.show()
    }

    @objc private func toggleEnabled() {
        app.settings.enabled.toggle()
        Store.write(Settings.Key.enabled.rawValue, app.settings.enabled)
        refresh()
    }

    @objc private func openPane() { NSWorkspace.shared.open(Links.inputMonitoringPane) }

    @objc private func quit() {
        app.q.sync { app.child?.terminate() }
        NSApp.terminate(nil)
    }
}
