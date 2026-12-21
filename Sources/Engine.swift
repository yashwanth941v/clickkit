import AppKit
import IOKit

/// Owns the touch monitor, the event tap, and all lifecycle handling:
/// Session-switch handling includes a workaround adapted from MiddleClick
/// (https://github.com/artginzburg/MiddleClick), GPL-3.0, modified for
/// ClickKit, 2026. See CREDITS.md and LICENSE.
/// wake from sleep, Magic Mouse reconnect, and fast user switching.
///
/// Every public method is called on the main thread.
final class Engine: @unchecked Sendable {
    let touchMonitor = TouchMonitor.shared
    let clickTap: ClickTap
    let dockQuitTap = DockQuitTap()

    private let debugLogging = ProcessInfo.processInfo.environment["CLICKKIT_DEBUG"] == "1"

    private var started = false
    private var sessionActive = true
    private var isAccessibilityGranted = false
    private var middleClickActionsEnabled = true

    private var restartTimer: Timer?
    private var activity: NSObjectProtocol?
    private var wakeToken: NSObjectProtocol?
    private var resignToken: NSObjectProtocol?
    private var activeToken: NSObjectProtocol?
    private var deviceNotifyPort: IONotificationPortRef?
    private var deviceIterator: io_iterator_t = 0

    init() {
        clickTap = ClickTap(touchMonitor: touchMonitor)
    }

    // MARK: - Lifecycle

    func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard !started else { return }
        started = true

        // Keep App Nap from throttling our run loop sources, while still
        // letting the Mac sleep normally.
        activity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "Process two-finger right clicks and three-finger middle clicks"
        )

        middleClickActionsEnabled = Config.shared.snapshot().dockQuitEnabled || Config.shared.snapshot().closeFinderWindowsOnMiddleClick
        observeWorkspace()
        observeDeviceAttach()
        touchMonitor.start()
    }

    func setAccessibility(_ granted: Bool) {
        dispatchPrecondition(condition: .onQueue(.main))
        isAccessibilityGranted = granted
        guard started, sessionActive else { return }

        if granted {
            clickTap.start()
            if middleClickActionsEnabled {
                dockQuitTap.start()
            }
        } else {
            clickTap.stop()
            dockQuitTap.stop()
        }
    }

    func setMiddleClickActionsEnabled(_ enabled: Bool) {
        dispatchPrecondition(condition: .onQueue(.main))
        middleClickActionsEnabled = enabled
        guard started, sessionActive, isAccessibilityGranted else { return }
        if enabled {
            dockQuitTap.start()
        } else {
            dockQuitTap.stop()
        }
    }

    func restartNow() {
        dispatchPrecondition(condition: .onQueue(.main))
        restartTimer?.invalidate()
        restartTimer = nil
        restartListeners()
    }

    // MARK: - Self-healing

    /// Called when macOS wakes the machine. The Magic Mouse often needs a
    /// moment to reconnect, and a late Bluetooth attach triggers another
    /// (debounced) restart through the IOKit notification below.
    private func systemDidWake() {
        scheduleRestart(after: 3.0, reason: "system woke from sleep")
    }

    /// Called by IOKit whenever an AppleMultitouchDevice appears (Magic Mouse
    /// reconnects, trackpad comes back after sleep, external device plugged in).
    fileprivate func multitouchDeviceAttached() {
        DispatchQueue.main.async { [weak self] in
            self?.scheduleRestart(after: 1.0, reason: "multitouch device attached")
        }
    }

    /// Re-registers touch callbacks and rebuilds the event tap. If several
    /// events arrive close together, only the last (shortest) timer survives.
    private func scheduleRestart(after delay: TimeInterval, reason: String) {
        guard sessionActive else { return }

        restartTimer?.invalidate()
        if debugLogging {
            log("restart scheduled in \(delay)s: \(reason)")
        }

        restartTimer = Timer.scheduledTimer(withTimeInterval: delay, repeats: false) { [weak self] _ in
            self?.restartTimer = nil
            self?.restartListeners()
        }
    }

    private func restartListeners() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard started, sessionActive else { return }

        if debugLogging {
            log("restarting listeners")
        }

        clickTap.stop()
        dockQuitTap.stop()
        touchMonitor.stop()
        touchMonitor.start()

        if isAccessibilityGranted {
            clickTap.start()
            if middleClickActionsEnabled {
                dockQuitTap.start()
            }
        }
    }

    // MARK: - Notifications

    private func observeWorkspace() {
        let center = NSWorkspace.shared.notificationCenter

        wakeToken = center.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.systemDidWake()
        }

        resignToken = center.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.sessionResignedActive()
        }

        activeToken = center.addObserver(
            forName: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.sessionBecameActive()
        }
    }

    /// Fast user switching: stop listening while this user's session is in the
    /// background. This mirrors the workaround in MiddleClick for a macOS bug
    /// where simultaneous multitouch registrations across sessions break
    /// frame delivery.
    private func sessionResignedActive() {
        sessionActive = false
        restartTimer?.invalidate()
        restartTimer = nil
        clickTap.stop()
        dockQuitTap.stop()
        touchMonitor.stop()
        if debugLogging {
            log("session resigned active, listeners stopped")
        }
    }

    private func sessionBecameActive() {
        sessionActive = true
        restartListeners()
    }

    private func observeDeviceAttach() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else {
            log("Could not create IOKit notification port")
            return
        }

        guard let source = IONotificationPortGetRunLoopSource(port)?.takeUnretainedValue() else {
            IONotificationPortDestroy(port)
            log("Could not create IOKit run loop source")
            return
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)

        var iterator: io_iterator_t = 0
        let result = IOServiceAddMatchingNotification(
            port,
            kIOFirstMatchNotification,
            IOServiceMatching("AppleMultitouchDevice"),
            { userInfo, iterator in
                drainIOIterator(iterator)
                guard let userInfo else { return }
                let engine = Unmanaged<Engine>.fromOpaque(userInfo).takeUnretainedValue()
                engine.multitouchDeviceAttached()
            },
            Unmanaged.passUnretained(self).toOpaque(),
            &iterator
        )

        guard result == KERN_SUCCESS else {
            IONotificationPortDestroy(port)
            log("Could not watch for multitouch devices (error \(result))")
            return
        }

        // Drain existing devices so the notification stays armed.
        drainIOIterator(iterator)
        deviceNotifyPort = port
        deviceIterator = iterator
    }
}

private func drainIOIterator(_ iterator: io_iterator_t) {
    while true {
        let object = IOIteratorNext(iterator)
        guard object != 0 else { return }
        IOObjectRelease(object)
    }
}
