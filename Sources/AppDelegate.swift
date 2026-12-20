import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let engine = Engine()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var accessibilityMonitor: AccessibilityMonitor?

    private var isAccessibilityGranted = false
    private var statusMenuItem: NSMenuItem!
    private var permissionMenuItem: NSMenuItem!
    private var fingerItems: [NSMenuItem] = []
    private var allowMoreFingersMenuItem: NSMenuItem!
    private var tapToClickMenuItem: NSMenuItem!
    private var edgeSafeAreaMenuItem: NSMenuItem!
    private var ignoreAppMenuItem: NSMenuItem!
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
                accessibilityDescription: "TwoFingerRightClick"
            ) ?? NSImage(
                systemSymbolName: "computermouse",
                accessibilityDescription: "TwoFingerRightClick"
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

        // Middle-click options, mirroring MiddleClick's settings.
        let middleClickItem = NSMenuItem(title: "Middle Click", action: nil, keyEquivalent: "")
        let middleClickMenu = NSMenu()
        for fingerCount in Config.fingerRange {
            let item = NSMenuItem(
                title: "\(fingerCount) Fingers",
                action: #selector(selectMiddleClickFingers(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.tag = fingerCount
            middleClickMenu.addItem(item)
            fingerItems.append(item)
        }
        middleClickMenu.addItem(.separator())

        allowMoreFingersMenuItem = NSMenuItem(
            title: "Allow More Fingers",
            action: #selector(toggleAllowMoreFingers),
            keyEquivalent: ""
        )
        allowMoreFingersMenuItem.target = self
        middleClickMenu.addItem(allowMoreFingersMenuItem)
        middleClickItem.submenu = middleClickMenu
        menu.addItem(middleClickItem)

        tapToClickMenuItem = NSMenuItem(
            title: "Tap to Click",
            action: #selector(toggleTapToClick),
            keyEquivalent: ""
        )
        tapToClickMenuItem.target = self
        menu.addItem(tapToClickMenuItem)

        edgeSafeAreaMenuItem = NSMenuItem(
            title: "Ignore Edge Fingers",
            action: #selector(toggleEdgeSafeArea),
            keyEquivalent: ""
        )
        edgeSafeAreaMenuItem.target = self
        menu.addItem(edgeSafeAreaMenuItem)

        ignoreAppMenuItem = NSMenuItem(
            title: "Ignore Focused App",
            action: #selector(toggleIgnoredApp),
            keyEquivalent: ""
        )
        ignoreAppMenuItem.target = self
        menu.addItem(ignoreAppMenuItem)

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
        let config = Config.shared.snapshot()

        if isAccessibilityGranted {
            if config.isPaused {
                statusMenuItem.title = "Paused: clicks act normally"
                statusItem.button?.appearsDisabled = true
            } else {
                statusMenuItem.title = statusTitle(for: config)
                statusItem.button?.appearsDisabled = false
            }
            permissionMenuItem.isHidden = true
        } else {
            statusMenuItem.title = "Accessibility permission needed"
            permissionMenuItem.isHidden = false
            statusItem.button?.appearsDisabled = true
        }

        for item in fingerItems {
            item.state = item.tag == config.middleClickFingers ? .on : .off
        }
        allowMoreFingersMenuItem.state = config.allowMoreFingers ? .on : .off
        tapToClickMenuItem.state = config.tapToClick ? .on : .off
        let fingerLabel = "\(config.middleClickFingers)\(config.allowMoreFingers ? "+" : "")"
        tapToClickMenuItem.title = "Tap to Click (\(fingerLabel) Fingers)"
        edgeSafeAreaMenuItem.state = config.edgeSafeAreaEnabled ? .on : .off

        pauseMenuItem.title = config.isPaused ? "Resume" : "Pause"
        launchAtLoginMenuItem.state = launchAtLoginEnabled ? .on : .off

        let focused = NSWorkspace.shared.frontmostApplication
        let focusedName = focused?.localizedName ?? "Focused App"
        ignoreAppMenuItem.title = "Ignore \(focusedName)"
        if let bundleID = focused?.bundleIdentifier {
            ignoreAppMenuItem.isEnabled = true
            ignoreAppMenuItem.state = config.ignoredAppBundles.contains(bundleID) ? .on : .off
        } else {
            ignoreAppMenuItem.isEnabled = false
            ignoreAppMenuItem.state = .off
        }
    }

    private func statusTitle(for config: Config.Snapshot) -> String {
        let fingers = "\(config.middleClickFingers)\(config.allowMoreFingers ? "+" : "")"
        return "2 fingers = right click · \(fingers) fingers = middle click"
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

    @objc private func selectMiddleClickFingers(_ sender: NSMenuItem) {
        Config.shared.middleClickFingers = sender.tag
        refreshMenu()
    }

    @objc private func toggleAllowMoreFingers() {
        Config.shared.allowMoreFingers.toggle()
        refreshMenu()
    }

    @objc private func toggleTapToClick() {
        Config.shared.tapToClick.toggle()
        refreshMenu()
    }

    @objc private func toggleEdgeSafeArea() {
        Config.shared.edgeSafeAreaEnabled.toggle()
        refreshMenu()
    }

    @objc private func toggleIgnoredApp() {
        guard let bundleID = NSWorkspace.shared.frontmostApplication?.bundleIdentifier else { return }
        Config.shared.toggleIgnoredApp(bundleID)
        refreshMenu()
    }

    @objc private func togglePause() {
        Config.shared.isPaused.toggle()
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
