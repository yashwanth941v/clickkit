import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let engine = Engine()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var accessibilityMonitor: AccessibilityMonitor?

    private var isAccessibilityGranted = false
    private var statusMenuItem: NSMenuItem!
    private var permissionMenuItem: NSMenuItem!
    private var pauseMenuItem: NSMenuItem!
    private var launchAtLoginMenuItem: NSMenuItem!

    // MARK: - NSApplicationDelegate

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        engine.start()

        let monitor = AccessibilityMonitor { [weak self] trusted in
            self?.accessibilityChanged(trusted)
        }
        accessibilityMonitor = monitor
        monitor.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // Re-opening the app from Finder / Spotlight shows the menu.
        statusItem.button?.performClick(nil)
        return true
    }

    // MARK: - Menu bar

    private func setupStatusItem() {
        if let button = statusItem.button {
            let symbol = NSImage(
                systemSymbolName: "computermouse.fill",
                accessibilityDescription: "Two-finger right click"
            ) ?? NSImage(
                systemSymbolName: "computermouse",
                accessibilityDescription: "Two-finger right click"
            )
            symbol?.isTemplate = true
            if let symbol {
                button.image = symbol
            } else {
                button.title = "2R"
            }
            button.toolTip = "TwoFingerRightClick"
        }

        let menu = NSMenu()
        menu.delegate = self

        statusMenuItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        menu.addItem(statusMenuItem)

        permissionMenuItem = NSMenuItem(
            title: "Grant Accessibility Permission…",
            action: #selector(openAccessibilitySettings),
            keyEquivalent: ""
        )
        permissionMenuItem.target = self
        menu.addItem(permissionMenuItem)

        menu.addItem(.separator())

        pauseMenuItem = NSMenuItem(
            title: "Pause",
            action: #selector(togglePause),
            keyEquivalent: ""
        )
        pauseMenuItem.target = self
        menu.addItem(pauseMenuItem)

        launchAtLoginMenuItem = NSMenuItem(
            title: "Launch at Login",
            action: #selector(toggleLaunchAtLogin),
            keyEquivalent: ""
        )
        launchAtLoginMenuItem.target = self
        menu.addItem(launchAtLoginMenuItem)

        let restartItem = NSMenuItem(
            title: "Restart Listeners",
            action: #selector(restartListeners),
            keyEquivalent: ""
        )
        restartItem.target = self
        menu.addItem(restartItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit TwoFingerRightClick",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(quitItem)

        statusItem.menu = menu
        refreshMenu()
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshMenu()
    }

    private func refreshMenu() {
        if isAccessibilityGranted {
            statusMenuItem.title = engine.eventTap.isPaused
                ? "Paused: two-finger click acts as left click"
                : "Two-finger click = right click"
            permissionMenuItem.isHidden = true
            statusItem.button?.appearsDisabled = engine.eventTap.isPaused
        } else {
            statusMenuItem.title = "Accessibility permission needed"
            permissionMenuItem.isHidden = false
            statusItem.button?.appearsDisabled = true
        }

        pauseMenuItem.title = engine.eventTap.isPaused ? "Resume" : "Pause"
        launchAtLoginMenuItem.state = launchAtLoginEnabled ? .on : .off
    }

    private var launchAtLoginEnabled: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    // MARK: - Actions

    private func accessibilityChanged(_ trusted: Bool) {
        isAccessibilityGranted = trusted
        engine.setAccessibility(trusted)
        refreshMenu()
    }

    @objc private func openAccessibilitySettings() {
        SystemPermissions.openAccessibilitySettings()
    }

    @objc private func togglePause() {
        engine.eventTap.isPaused.toggle()
        refreshMenu()
    }

    @objc private func restartListeners() {
        engine.restartNow()
    }

    @objc private func toggleLaunchAtLogin() {
        guard #available(macOS 13.0, *) else { return }

        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            log("Launch at login change failed: \(error)")
            let alert = NSAlert()
            alert.messageText = "Couldn't update Launch at Login"
            alert.informativeText = """
                \(error.localizedDescription)

                Make sure TwoFingerRightClick.app is in /Applications and try again.
                """
            alert.runModal()
        }

        refreshMenu()
    }
}
