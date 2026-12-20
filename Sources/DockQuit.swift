import AppKit
import ApplicationServices
import CoreGraphics
import Darwin

enum DockQuitAction {
    case quit
    case forceQuit
}

/// Modifier → Dock action mapping.
///
/// Dock middle-click quit behavior and the conservative Dock-tile lookup are
/// modeled after MiddleQuit (https://github.com/LoopyDev/MiddleQuit),
/// Copyright (C) 2025-2026 LoopyDev, GPL-3.0. Reimplemented for ClickKit's
/// panel and event taps.
enum DockQuitPolicy {
    static func action(for flags: CGEventFlags, config: Config.Snapshot) -> DockQuitAction? {
        guard config.dockQuitEnabled else { return nil }
        if flags.contains(.maskAlternate) {
            return config.dockForceQuitEnabled ? .forceQuit : nil
        }
        if flags.contains(.maskCommand) || flags.contains(.maskControl) || flags.contains(.maskShift) {
            return nil
        }
        return .quit
    }
}

/// Resolves a screen point over the Dock to the one running app whose Dock tile
/// it is, using Accessibility. Folders, minimized windows, the Trash, and
/// Finder itself are skipped because they are not ordinary quittable apps.
final class DockQuitter {
    private let systemWide = AXUIElementCreateSystemWide()

    private var dockPID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
    }

    /// True when the point resolves to Finder's own Dock tile. Finder cannot be
    /// quit normally, so a middle click there closes all Finder windows instead.
    func isFinderDockTile(at point: CGPoint) -> Bool {
        guard let tileURL = dockTileURL(at: point),
              let finderURL = NSRunningApplication
                  .runningApplications(withBundleIdentifier: FinderWindowController.bundleIdentifier)
                  .first?.bundleURL else { return false }
        return tileURL.standardizedFileURL.resolvingSymlinksInPath()
            == finderURL.standardizedFileURL.resolvingSymlinksInPath()
    }

    func runningAppPID(at point: CGPoint) -> pid_t? {
        guard let tileURL = dockTileURL(at: point) else { return nil }
        guard let pid = runningAppPID(matchingBundleURL: tileURL) else { return nil }

        // Finder is always running and must never be quit from its Dock tile.
        // Ignoring it here lets the middle click pass through untouched.
        if NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == FinderWindowController.bundleIdentifier {
            return nil
        }
        return pid
    }

    private func dockTileURL(at point: CGPoint) -> URL? {
        guard let dockPID else { return nil }

        var elementRef: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &elementRef) == .success,
              let element = elementRef else { return nil }

        var current: AXUIElement? = element
        var steps = 0
        while let el = current, steps < 12 {
            steps += 1
            var pid: pid_t = 0
            if AXUIElementGetPid(el, &pid) == .success, pid != dockPID {
                return nil
            }
            if let subrole = stringAttribute(el, kAXSubroleAttribute as CFString),
               subrole == (kAXApplicationDockItemSubrole as String) {
                return urlAttribute(el, kAXURLAttribute as CFString)
            }
            current = parent(of: el)
        }
        return nil
    }

    func quit(pid: pid_t, force: Bool) {
        guard let app = NSRunningApplication(processIdentifier: pid),
              app.bundleIdentifier != FinderWindowController.bundleIdentifier else { return }
        if force {
            if !app.forceTerminate() {
                kill(pid, SIGKILL)
            }
        } else {
            app.terminate()
        }
    }

    private func runningAppPID(matchingBundleURL url: URL) -> pid_t? {
        let target = url.standardizedFileURL.resolvingSymlinksInPath()
        let matches = NSWorkspace.shared.runningApplications.filter {
            $0.bundleURL?.standardizedFileURL.resolvingSymlinksInPath() == target
        }
        if matches.count == 1, let pid = matches.first?.processIdentifier {
            return pid
        }
        return nil
    }

    private func parent(of element: AXUIElement) -> AXUIElement? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &value) == .success,
              let value else { return nil }
        return (value as! AXUIElement)
    }

    private func stringAttribute(_ element: AXUIElement, _ attribute: CFString) -> String? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? String
    }

    private func urlAttribute(_ element: AXUIElement, _ attribute: CFString) -> URL? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? URL
    }
}

/// Detects when the pointer is over a Finder window and closes every Finder
/// window through Accessibility (no extra Automation permission needed).
final class FinderWindowController {
    static let bundleIdentifier = "com.apple.finder"

    private let systemWide = AXUIElementCreateSystemWide()

    private var finderPID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleIdentifier).first?.processIdentifier
    }

    /// True only when the element under the pointer belongs to a Finder window
    /// (not the desktop, menu bar, or another app).
    func isPointOverFinderWindow(_ point: CGPoint) -> Bool {
        guard let finderPID else { return false }

        var elementRef: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(point.x), Float(point.y), &elementRef) == .success,
              let element = elementRef else { return false }

        var pid: pid_t = 0
        guard AXUIElementGetPid(element, &pid) == .success, pid == finderPID else { return false }

        var current: AXUIElement? = element
        var steps = 0
        while let el = current, steps < 24 {
            steps += 1
            if let role = stringAttribute(el, kAXRoleAttribute as CFString) {
                if role == (kAXWindowRole as String) {
                    return true
                }
                if role == (kAXApplicationRole as String) {
                    return false
                }
            }
            current = parent(of: el)
        }
        return false
    }

    /// Closes every real Finder window through its Accessibility close button.
    /// Returns true when at least one window was closed; only then does it
    /// activate Finder so it stays visibly running in the Dock.
    @discardableResult
    func closeAllWindows() -> Bool {
        guard let finderPID else { return false }
        let finder = AXUIElementCreateApplication(finderPID)
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(finder, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return false }

        var closedAny = false
        for window in windows {
            var closeRef: AnyObject?
            guard AXUIElementCopyAttributeValue(window, kAXCloseButtonAttribute as CFString, &closeRef) == .success,
                  let closeRef else { continue }
            let closeButton = closeRef as! AXUIElement
            if AXUIElementPerformAction(closeButton, kAXPressAction as CFString) == .success {
                closedAny = true
            }
        }

        // Keep Finder as the active app after its last window closes, so it
        // still reads as open/running in the Dock instead of appearing to quit.
        if closedAny, let finderApp = NSRunningApplication(processIdentifier: finderPID) {
            DispatchQueue.main.async {
                finderApp.activate(options: [])
            }
        }
        return closedAny
    }

    private func parent(of element: AXUIElement) -> AXUIElement? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXParentAttribute as CFString, &value) == .success,
              let value else { return nil }
        return (value as! AXUIElement)
    }

    private func stringAttribute(_ element: AXUIElement, _ attribute: CFString) -> String? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? String
    }
}

enum SyntheticClick {
    /// Posts a middle click at the pointer through the HID tap so it flows
    /// through DockQuitTap like any other middle click.
    static func postMiddleClick(at point: CGPoint) {
        let source = CGEventSource(stateID: .hidSystemState)
        for type in [CGEventType.otherMouseDown, .otherMouseUp] {
            let click = CGEvent(
                mouseEventSource: source,
                mouseType: type,
                mouseCursorPosition: point,
                mouseButton: .center
            )
            click?.flags = CGEventSource.flagsState(.combinedSessionState)
            click?.post(tap: .cghidEventTap)
        }
    }
}

/// Watches middle-button clicks anywhere and turns a middle click on a running
/// app's Dock tile into a quit/force quit, swallowing the click so the Dock
/// never sees it.
final class DockQuitTap {
    private let quitter = DockQuitter()
    private let finder = FinderWindowController()
    private let debugLogging = ProcessInfo.processInfo.environment["CLICKKIT_DEBUG"] == "1"

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var swallowNextUp = false
    private var lastQuit: (pid: pid_t, time: Date)?

    private(set) var isRunning = false

    private static let eventMask: CGEventMask = {
        (CGEventMask(1) << CGEventMask(CGEventType.otherMouseDown.rawValue))
            | (CGEventMask(1) << CGEventMask(CGEventType.otherMouseUp.rawValue))
    }()

    /// Must be called on the main thread.
    @discardableResult
    func start() -> Bool {
        dispatchPrecondition(condition: .onQueue(.main))
        if eventTap != nil { return true }

        guard let tap = createTap(location: .cgSessionEventTap) ?? createTap(location: .cghidEventTap) else {
            log("Could not create Dock quit event tap (Accessibility permission missing?)")
            return false
        }
        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }

        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source
        isRunning = true
        swallowNextUp = false
        if debugLogging {
            log("dock quit tap started")
        }
        return true
    }

    private func createTap(location: CGEventTapLocation) -> CFMachPort? {
        CGEvent.tapCreate(
            tap: location,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.eventMask,
            callback: { _, type, event, userInfo in
                guard let userInfo else { return Unmanaged.passUnretained(event) }
                let tap = Unmanaged<DockQuitTap>.fromOpaque(userInfo).takeUnretainedValue()
                return tap.handle(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )
    }

    /// Must be called on the main thread.
    func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard let tap = eventTap else { return }

        CGEvent.tapEnable(tap: tap, enable: false)
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        CFMachPortInvalidate(tap)
        eventTap = nil
        runLoopSource = nil
        isRunning = false
        swallowNextUp = false
        if debugLogging {
            log("dock quit tap stopped")
        }
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            swallowNextUp = false
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            if debugLogging {
                log("dock quit tap was disabled by the system, re-enabled")
            }
            return Unmanaged.passUnretained(event)
        }

        switch type {
        case .otherMouseDown:
            swallowNextUp = false
            let button = event.getIntegerValueField(.mouseEventButtonNumber)
            guard button == Int64(CGMouseButton.center.rawValue) else {
                return Unmanaged.passUnretained(event)
            }

            let config = Config.shared.snapshot()
            let point = event.location
            if debugLogging {
                log("dock tap saw middle click at \(point) flags \(event.flags.rawValue)")
            }

            // Plain middle click over a Finder window or Finder's own Dock tile
            // closes all Finder windows.
            let hasModifiers = !event.flags.intersection(
                [.maskCommand, .maskAlternate, .maskControl, .maskShift]
            ).isEmpty
            if config.closeFinderWindowsOnMiddleClick, !hasModifiers {
                let overFinderWindow = finder.isPointOverFinderWindow(point)
                let overFinderDockTile = !overFinderWindow && quitter.isFinderDockTile(at: point)
                if debugLogging {
                    log("point over Finder window: \(overFinderWindow), Finder Dock tile: \(overFinderDockTile)")
                }
                if overFinderWindow {
                    finder.closeAllWindows()
                    swallowNextUp = true
                    if debugLogging {
                        log("closed all Finder windows")
                    }
                    return nil
                }
                if overFinderDockTile, finder.closeAllWindows() {
                    swallowNextUp = true
                    if debugLogging {
                        log("closed all Finder windows from Finder Dock tile")
                    }
                    return nil
                }
            }

            guard let action = DockQuitPolicy.action(for: event.flags, config: config),
                  let pid = quitter.runningAppPID(at: point) else {
                return Unmanaged.passUnretained(event)
            }

            let now = Date()
            if let lastQuit, lastQuit.pid == pid, now.timeIntervalSince(lastQuit.time) < 0.6 {
                swallowNextUp = true
                return nil
            }
            lastQuit = (pid, now)
            quitter.quit(pid: pid, force: action == .forceQuit)
            swallowNextUp = true
            if debugLogging {
                log("\(action == .forceQuit ? "force quit" : "quit") Dock app pid \(pid)")
            }
            return nil

        case .otherMouseUp:
            if swallowNextUp {
                swallowNextUp = false
                return nil
            }
            return Unmanaged.passUnretained(event)

        default:
            return Unmanaged.passUnretained(event)
        }
    }
}
