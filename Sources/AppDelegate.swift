import AppKit
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private static let dismissedConflictsKey = "dismissedConflictSignature"

    private let engine = Engine()
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var accessibilityMonitor: AccessibilityMonitor?
    private var activationObserver: NSObjectProtocol?

    private var isAccessibilityGranted = false
    private var conflictMenuItem: NSMenuItem!
    private var conflictSeparator: NSMenuItem!
    private var permissionMenuItem: NSMenuItem!
    private var permissionSeparator: NSMenuItem!
    private var rightClickMenuItem: NSMenuItem!
    private var middleClickMenuItem: NSMenuItem!
    private var threeFingerTapMenuItem: NSMenuItem!
    private var gestureSeparator: NSMenuItem!
    private var edgeSafeAreaMenuItem: NSMenuItem!
    private var launchAtLoginMenuItem: NSMenuItem!
    private var gestureItems: [NSMenuItem] = []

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

        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Refresh conflicts when the user returns from System Settings.
            self?.refreshMenu()
        }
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
                accessibilityDescription: "ClickKit"
            ) ?? NSImage(
                systemSymbolName: "computermouse",
                accessibilityDescription: "ClickKit"
            )
            symbol?.isTemplate = true
            if let symbol {
                button.image = symbol
            } else {
                button.title = "CK"
            }
            button.toolTip = "ClickKit"
        }

        let menu = NSMenu()
        menu.delegate = self

        // Conflicts section, shown only when macOS settings overlap with ClickKit.
        conflictMenuItem = NSMenuItem(
            title: "Resolve Conflicting Settings…",
            action: #selector(resolveConflicts),
            keyEquivalent: ""
        )
        conflictMenuItem.target = self
        menu.addItem(conflictMenuItem)

        conflictSeparator = NSMenuItem.separator()
        menu.addItem(conflictSeparator)

        // Permission section, shown only until Accessibility access is granted.
        permissionMenuItem = NSMenuItem(
            title: "Grant Accessibility Access…",
            action: #selector(openAccessibilitySettings),
            keyEquivalent: ""
        )
        permissionMenuItem.target = self
        menu.addItem(permissionMenuItem)

        permissionSeparator = NSMenuItem.separator()
        menu.addItem(permissionSeparator)

        // Gesture toggles: the main controls, each independent.
        rightClickMenuItem = makeToggle(
            title: "Two-finger right click",
            action: #selector(toggleRightClick)
        )
        menu.addItem(rightClickMenuItem)
        gestureItems.append(rightClickMenuItem)

        middleClickMenuItem = makeToggle(
            title: "Three-finger middle click",
            action: #selector(toggleMiddleClick)
        )
        menu.addItem(middleClickMenuItem)
        gestureItems.append(middleClickMenuItem)

        threeFingerTapMenuItem = makeToggle(
            title: "Three-finger tap",
            action: #selector(toggleThreeFingerTap)
        )
        menu.addItem(threeFingerTapMenuItem)
        gestureItems.append(threeFingerTapMenuItem)

        gestureSeparator = NSMenuItem.separator()
        menu.addItem(gestureSeparator)

        // Secondary options.
        edgeSafeAreaMenuItem = makeToggle(
            title: "Ignore Magic Mouse edge fingers",
            action: #selector(toggleEdgeSafeArea)
        )
        menu.addItem(edgeSafeAreaMenuItem)
        gestureItems.append(edgeSafeAreaMenuItem)

        launchAtLoginMenuItem = makeToggle(
            title: "Launch at login",
            action: #selector(toggleLaunchAtLogin)
        )
        menu.addItem(launchAtLoginMenuItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "Quit ClickKit",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        menu.addItem(quitItem)

        statusItem.menu = menu
        refreshMenu()
    }

    private func makeToggle(title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshMenu()
    }

    private func refreshMenu() {
        let config = Config.shared.snapshot()
        let granted = isAccessibilityGranted
        let report = ConflictDetector.currentReport(config: config)

        if report.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.dismissedConflictsKey)
        }

        // Without Accessibility access the gesture controls cannot do anything
        // yet, so show a single clear action instead of dead switches.
        permissionMenuItem.isHidden = granted
        permissionSeparator.isHidden = granted
        gestureSeparator.isHidden = !granted
        for item in gestureItems {
            item.isHidden = !granted
        }

        let showConflicts = granted && !report.isEmpty
        conflictMenuItem.isHidden = !showConflicts
        conflictSeparator.isHidden = !showConflicts

        rightClickMenuItem.state = config.rightClickEnabled ? .on : .off
        middleClickMenuItem.state = config.middleClickEnabled ? .on : .off
        threeFingerTapMenuItem.state = config.threeFingerTapEnabled ? .on : .off
        threeFingerTapMenuItem.isEnabled = config.middleClickEnabled
        edgeSafeAreaMenuItem.state = config.edgeSafeAreaEnabled ? .on : .off
        launchAtLoginMenuItem.state = launchAtLoginEnabled ? .on : .off

        let bothGesturesOff = !config.rightClickEnabled && !config.middleClickEnabled
        statusItem.button?.appearsDisabled = !granted || bothGesturesOff
    }

    private var launchAtLoginEnabled: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }

    // MARK: - Conflicts

    private func currentConflictReport() -> ConflictReport {
        ConflictDetector.currentReport(config: Config.shared.snapshot())
    }

    /// Shows the conflict alert once per new conflict combination. The menu
    /// item stays visible while conflicts remain, so it can always be reopened.
    private func promptForConflictsIfNeeded() {
        guard isAccessibilityGranted else { return }

        let report = currentConflictReport()
        let defaults = UserDefaults.standard
        guard !report.isEmpty else {
            defaults.removeObject(forKey: Self.dismissedConflictsKey)
            return
        }

        if defaults.string(forKey: Self.dismissedConflictsKey) == report.signature {
            return
        }
        presentConflictAlert(report)
    }

    private func presentConflictAlert(_ report: ConflictReport) {
        UserDefaults.standard.set(report.signature, forKey: Self.dismissedConflictsKey)

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "ClickKit found conflicting settings"
        let bullets = report.conflicts
            .map { "• \($0.title): \($0.detail)" }
            .joined(separator: "\n\n")
        alert.informativeText = """
            These macOS settings overlap with ClickKit's gestures. Turn them off in System Settings to avoid unexpected clicks.

            \(bullets)
            """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn, let url = report.conflicts.first?.settingsURL {
            NSWorkspace.shared.open(url)
        }
        refreshMenu()
    }

    // MARK: - Actions

    private func accessibilityChanged(_ trusted: Bool) {
        isAccessibilityGranted = trusted
        engine.setAccessibility(trusted)
        refreshMenu()
        if trusted {
            promptForConflictsIfNeeded()
        }
    }

    private func configurationChanged() {
        refreshMenu()
        promptForConflictsIfNeeded()
    }

    @objc private func openAccessibilitySettings() {
        SystemPermissions.openAccessibilitySettings()
    }

    @objc private func resolveConflicts() {
        let report = currentConflictReport()
        guard !report.isEmpty else {
            refreshMenu()
            return
        }
        presentConflictAlert(report)
    }

    @objc private func toggleRightClick() {
        Config.shared.rightClickEnabled.toggle()
        configurationChanged()
    }

    @objc private func toggleMiddleClick() {
        Config.shared.middleClickEnabled.toggle()
        configurationChanged()
    }

    @objc private func toggleThreeFingerTap() {
        Config.shared.threeFingerTapEnabled.toggle()
        configurationChanged()
    }

    @objc private func toggleEdgeSafeArea() {
        Config.shared.edgeSafeAreaEnabled.toggle()
        configurationChanged()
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
            alert.messageText = "Couldn't update launch at login"
            alert.informativeText = """
                \(error.localizedDescription)

                Make sure ClickKit.app is in /Applications and try again.
                """
            alert.runModal()
        }

        refreshMenu()
    }
}
