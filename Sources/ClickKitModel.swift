import AppKit
import Observation
import ServiceManagement

/// Owns the background engine and everything the SwiftUI panel and menu bar
/// label display. Main-actor only; touch callbacks communicate through
/// TouchMonitor and Config, which are thread-safe.
@Observable
@MainActor
final class ClickKitModel {
    /// Icon disappears ten seconds after the panel closes or the app is
    /// revealed from a reopen, while the engine keeps running in the background.
    static let autoHideDelay: Duration = .seconds(10)
    private static let dismissedConflictsKey = "dismissedConflictSignature"

    // MARK: - Settings mirrored for SwiftUI bindings

    var rightClickEnabled: Bool {
        didSet {
            guard rightClickEnabled != oldValue else { return }
            Config.shared.rightClickEnabled = rightClickEnabled
            settingsChanged()
        }
    }

    var middleClickEnabled: Bool {
        didSet {
            guard middleClickEnabled != oldValue else { return }
            Config.shared.middleClickEnabled = middleClickEnabled
            settingsChanged()
        }
    }

    var edgeSafeAreaEnabled: Bool {
        didSet {
            guard edgeSafeAreaEnabled != oldValue else { return }
            Config.shared.edgeSafeAreaEnabled = edgeSafeAreaEnabled
            settingsChanged()
        }
    }

    var autoHideMenuBarIcon: Bool {
        didSet {
            guard autoHideMenuBarIcon != oldValue else { return }
            Config.shared.autoHideMenuBarIcon = autoHideMenuBarIcon
            if autoHideMenuBarIcon {
                if !isPanelOpen {
                    scheduleAutoHide()
                }
            } else {
                cancelAutoHide()
                if !isIconVisible {
                    isIconVisible = true
                }
            }
            writeStatus()
        }
    }

    var dockQuitEnabled: Bool {
        didSet {
            guard dockQuitEnabled != oldValue else { return }
            Config.shared.dockQuitEnabled = dockQuitEnabled
            updateMiddleClickActionsTap()
            writeStatus()
        }
    }

    var dockForceQuitEnabled: Bool {
        didSet {
            guard dockForceQuitEnabled != oldValue else { return }
            Config.shared.dockForceQuitEnabled = dockForceQuitEnabled
            writeStatus()
        }
    }

    var closeFinderWindowsOnMiddleClick: Bool {
        didSet {
            guard closeFinderWindowsOnMiddleClick != oldValue else { return }
            Config.shared.closeFinderWindowsOnMiddleClick = closeFinderWindowsOnMiddleClick
            updateMiddleClickActionsTap()
            writeStatus()
        }
    }

    // MARK: - Observable state

    private(set) var isAccessibilityGranted = false
    private(set) var conflicts: [Conflict] = []
    private(set) var isIconVisible = true {
        didSet { if oldValue != isIconVisible { writeStatus() } }
    }
    private(set) var launchAtLogin = false
    /// Mirrors macOS's trackpad "Tap to click" preference; three-finger tap
    /// to middle click is active on the trackpad only while this is on.
    private(set) var threeFingerTapEnabled = false

    /// Manual update checker shown in the panel footer.
    let updates = UpdateController()

    var appVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var updateButtonTitle: String {
        updates.buttonTitle
    }

    var isUpdating: Bool {
        updates.isBusy
    }

    func checkForUpdates() {
        updates.checkForUpdates()
    }

    // MARK: - Private state

    private let engine = Engine()
    private var accessibilityMonitor: AccessibilityMonitor?
    private var trackpadTapMonitor: TrackpadTapMonitor?
    private var hideTask: Task<Void, Never>?
    private var isPanelOpen = false
    private var started = false

    init() {
        let config = Config.shared.snapshot()
        rightClickEnabled = config.rightClickEnabled
        middleClickEnabled = config.middleClickEnabled
        edgeSafeAreaEnabled = config.edgeSafeAreaEnabled
        autoHideMenuBarIcon = config.autoHideMenuBarIcon
        dockQuitEnabled = config.dockQuitEnabled
        dockForceQuitEnabled = config.dockForceQuitEnabled
        closeFinderWindowsOnMiddleClick = config.closeFinderWindowsOnMiddleClick
        launchAtLogin = Self.launchAtLoginEnabled
    }

    // MARK: - Derived display state

    var bothGesturesOff: Bool {
        !rightClickEnabled && !middleClickEnabled
    }

    var iconDimmed: Bool {
        !isAccessibilityGranted || bothGesturesOff
    }

    var statusSubhead: String {
        if !isAccessibilityGranted {
            return "Accessibility permission needed"
        }
        if bothGesturesOff {
            return "All gestures are off"
        }
        switch (rightClickEnabled, middleClickEnabled) {
        case (true, true):
            return "Right-click and middle-click are on"
        case (true, false):
            return "Right-click is on"
        case (false, true):
            return "Middle-click is on"
        case (false, false):
            return "All gestures are off"
        }
    }

    var conflictSummary: String {
        conflicts.map { $0.title + "." }.joined(separator: " ")
    }

    // MARK: - Lifecycle

    func start() {
        guard !started else { return }
        started = true

        TouchMonitor.shared.setThreeFingerTapHandler { [weak self] in
            Task { @MainActor in
                self?.handleThreeFingerTap()
            }
        }
        engine.start()
        refreshConflicts()
        launchAtLogin = Self.launchAtLoginEnabled

        let monitor = AccessibilityMonitor { [weak self] trusted in
            Task { @MainActor in
                self?.accessibilityChanged(trusted)
            }
        }
        accessibilityMonitor = monitor
        monitor.start()

        let tapMonitor = TrackpadTapMonitor { [weak self] enabled in
            Task { @MainActor in
                self?.trackpadTapToClickChanged(enabled)
            }
        }
        trackpadTapMonitor = tapMonitor
        tapMonitor.start()

        if autoHideMenuBarIcon {
            scheduleAutoHide()
        }
        writeStatus()
    }

    // MARK: - Panel and icon visibility

    func panelOpened() {
        isPanelOpen = true
        cancelAutoHide()
        if !isIconVisible {
            isIconVisible = true
        }

        // Refresh immediately so returning from System Settings is instant.
        let trusted = SystemPermissions.isAccessibilityTrusted(prompt: false)
        if trusted != isAccessibilityGranted {
            accessibilityChanged(trusted)
        } else {
            refreshConflicts()
        }
        trackpadTapMonitor?.refresh()
        let login = Self.launchAtLoginEnabled
        if login != launchAtLogin {
            launchAtLogin = login
            writeStatus()
        }
    }

    func panelClosed() {
        isPanelOpen = false
        if autoHideMenuBarIcon {
            scheduleAutoHide()
        }
    }

    /// Reopening the app while the icon is hidden is the way back.
    func revealIcon() {
        cancelAutoHide()
        isIconVisible = true
        if autoHideMenuBarIcon, !isPanelOpen {
            scheduleAutoHide()
        }
    }

    private func scheduleAutoHide() {
        cancelAutoHide()
        guard autoHideMenuBarIcon, !isPanelOpen else { return }

        hideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: ClickKitModel.autoHideDelay)
            guard !Task.isCancelled else { return }
            guard let self, self.autoHideMenuBarIcon, !self.isPanelOpen else { return }
            self.isIconVisible = false
            self.hideTask = nil
        }
    }

    private func cancelAutoHide() {
        hideTask?.cancel()
        hideTask = nil
    }

    private func updateMiddleClickActionsTap() {
        let snapshot = Config.shared.snapshot()
        engine.setMiddleClickActionsEnabled(snapshot.dockQuitEnabled || snapshot.closeFinderWindowsOnMiddleClick)
    }

    /// Called on the main thread when the system trackpad "Tap to click"
    /// preference changes. Three-finger tap is trackpad-only and follows that
    /// system switch, so Magic Mouse taps never become middle clicks.
    private func trackpadTapToClickChanged(_ enabled: Bool) {
        TouchMonitor.shared.setTrackpadTapToClickEnabled(enabled)
        if threeFingerTapEnabled != enabled {
            threeFingerTapEnabled = enabled
        }
        settingsChanged()
        writeStatus()
    }

    /// Called on the main thread when a three-finger tap finishes. The tap is
    /// only tracked on trackpads while the system "Tap to click" preference
    /// and Three-finger middle click are both enabled. The synthetic middle
    /// click then flows through DockQuitTap for Dock/Finder actions or passes
    /// through as a normal middle click.
    private func handleThreeFingerTap() {
        let config = Config.shared.snapshot()
        guard isAccessibilityGranted, config.middleClickEnabled, threeFingerTapEnabled,
              let point = CGEvent(source: nil)?.location else { return }
        SyntheticClick.postMiddleClick(at: point)
    }

    // MARK: - Accessibility and conflicts

    private func accessibilityChanged(_ trusted: Bool) {
        isAccessibilityGranted = trusted
        engine.setAccessibility(trusted)
        refreshConflicts()
        if trusted {
            promptForConflictsIfNeeded()
        }
    }

    func openAccessibilitySettings() {
        SystemPermissions.openAccessibilitySettings()
    }

    private func currentConflictReport() -> ConflictReport {
        ConflictDetector.currentReport(
            config: Config.shared.snapshot(),
            threeFingerTapEnabled: threeFingerTapEnabled
        )
    }

    private func refreshConflicts() {
        let report = currentConflictReport()
        conflicts = report.conflicts
        if report.isEmpty {
            UserDefaults.standard.removeObject(forKey: Self.dismissedConflictsKey)
        }
        writeStatus()
    }

    /// Small machine-readable status file for `verify.sh` and agents.
    /// Written only when state changes, never polled.
    private func writeStatus() {
        let bundle = Bundle.main
        let info = bundle.infoDictionary ?? [:]
        var payload: [String: Any] = [
            "bundleIdentifier": bundle.bundleIdentifier ?? "com.yashwanth.clickkit",
            "version": info["CFBundleShortVersionString"] as? String ?? "",
            "build": info["CFBundleVersion"] as? String ?? "",
            "pid": ProcessInfo.processInfo.processIdentifier,
            "accessibilityGranted": isAccessibilityGranted,
            "rightClickEnabled": rightClickEnabled,
            "middleClickEnabled": middleClickEnabled,
            "threeFingerTapEnabled": threeFingerTapEnabled,
            "edgeSafeAreaEnabled": edgeSafeAreaEnabled,
            "autoHideMenuBarIcon": autoHideMenuBarIcon,
            "dockQuitEnabled": dockQuitEnabled,
            "dockForceQuitEnabled": dockForceQuitEnabled,
            "closeFinderWindowsOnMiddleClick": closeFinderWindowsOnMiddleClick,
            "launchAtLogin": launchAtLogin,
            "conflicts": conflicts.map(\.rawValue),
            "updatedAt": ISO8601DateFormatter().string(from: Date())
        ]
        payload["iconVisible"] = isIconVisible

        guard let support = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first else { return }
        let directory = support.appendingPathComponent("ClickKit", isDirectory: true)
        let file = directory.appendingPathComponent("status.json")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let data = try JSONSerialization.data(withJSONObject: payload, options: [.prettyPrinted, .sortedKeys])
            try data.write(to: file, options: .atomic)
        } catch {
            // Non-fatal: status file is only a convenience for verification.
        }
    }

    private func settingsChanged() {
        refreshConflicts()
        promptForConflictsIfNeeded()
    }

    func showConflicts() {
        refreshConflicts()
        let report = currentConflictReport()
        guard !report.isEmpty else { return }
        presentConflictAlert(report)
    }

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
            These macOS settings can cause unexpected clicks. Change them in System Settings, or turn off the matching ClickKit gesture.

            \(bullets)
            """
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")

        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn, let url = report.conflicts.first?.settingsURL {
            NSWorkspace.shared.open(url)
        }
        refreshConflicts()
    }

    // MARK: - Launch at login

    func setLaunchAtLogin(_ enabled: Bool) {
        guard #available(macOS 13.0, *) else { return }

        do {
            if SMAppService.mainApp.status == .enabled {
                if !enabled {
                    try SMAppService.mainApp.unregister()
                }
            } else if enabled {
                try SMAppService.mainApp.register()
            }
        } catch {
            log("Launch at login change failed: \(error)")
            let alert = NSAlert()
            alert.messageText = "Couldn't change Launch at login"
            alert.informativeText = """
                \(error.localizedDescription)

                Make sure ClickKit is in Applications and try again.
                """
            alert.runModal()
        }

        launchAtLogin = Self.launchAtLoginEnabled
        writeStatus()
    }

    private static var launchAtLoginEnabled: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        }
        return false
    }
}
