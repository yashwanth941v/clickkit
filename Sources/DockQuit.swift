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
/// Copyright (C) 2025-2026 LoopyDev, GPL-3.0 or later. Reimplemented for
/// ClickKit's panel and event taps and modified for ClickKit, 2026.
/// See CREDITS.md and LICENSE.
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

/// Stops a macOS 27 app that already quit its main process but is still kept
/// in the Dock as "Running in Background". LaunchServices retains such an app
/// until its coalition processes, child apps, or loaded jobs go away. The
/// private LaunchServices calls below are the same ones `lsappinfo` and Dock's
/// "Stop Running in Background" use. When an exited record is only a member of
/// a coalition whose leader is another helper (for example an XPC service),
/// `_LSKillApplication -coalition` cannot find the remaining processes, so the
/// related coalition PIDs are terminated directly. Dock's own "Stop Running in
/// Background" menu item remains the fallback when they still survive.
private enum LaunchServicesBackground {
    private typealias CopyMatchingApplications = @convention(c) (UInt32, CFDictionary) -> Unmanaged<CFArray>?
    private typealias CopyApplicationInformation = @convention(c) (UInt32, CFTypeRef, CFArray?) -> Unmanaged<CFDictionary>?
    private typealias CopyApplicationInformationItem = @convention(c) (UInt32, CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private typealias KillApplication = @convention(c) (UInt32, CFTypeRef, UInt32) -> Int32

    private struct Symbols {
        let copyMatchingApplications: CopyMatchingApplications
        let copyApplicationInformation: CopyApplicationInformation
        let copyApplicationInformationItem: CopyApplicationInformationItem
        let killApplication: KillApplication
    }

    /// kLSCurrentSessionID, the session Dock passes to _LSKillApplication.
    private static let session: UInt32 = 0xFFFF_FFFE
    private static let includeExitedKey =
        "LSApplicationCopyMatchingApplicationsIncludeExitedApplicationsKey" as CFString
    /// _LSKillApplication options: stop child apps (8) and processes in the
    /// app's coalition (16), like `lsappinfo kill -childapps -coalition`.
    private static let killOptions: UInt32 = 8 | 16
    private static let applicationNotFound: Int32 = -600
    /// LaunchServices keys listing processes still attached to an exited app's
    /// coalition(s). The first key is what Dock's force-quit path reads; it
    /// also covers member records whose coalition leader is another helper.
    private static let coalitionPIDKeys: [CFString] = [
        "LSApplicationAllRelatedApplicationCoalitionPIDsArrayKey" as CFString,
        "LSApplicationCoalitionPIDsKey" as CFString,
        "LSApplicationCoalitionNonApplicationPIDsKey" as CFString,
        "LSApplicationCoalitionNonForegroundApplicationPIDsKey" as CFString,
    ]
    private static let debugLogging = ProcessInfo.processInfo.environment["CLICKKIT_DEBUG"] == "1"

    private static let symbols: Symbols? = {
        guard let bundle = CFBundleGetBundleWithIdentifier("com.apple.CoreServices" as CFString),
              let copyMatchingPtr = CFBundleGetFunctionPointerForName(bundle, "_LSCopyMatchingApplications" as CFString),
              let copyInfoPtr = CFBundleGetFunctionPointerForName(bundle, "_LSCopyApplicationInformation" as CFString),
              let copyItemPtr = CFBundleGetFunctionPointerForName(bundle, "_LSCopyApplicationInformationItem" as CFString),
              let killPtr = CFBundleGetFunctionPointerForName(bundle, "_LSKillApplication" as CFString)
        else {
            if debugLogging { log("LaunchServices symbols unavailable") }
            return nil
        }
        return Symbols(
            copyMatchingApplications: unsafeBitCast(copyMatchingPtr, to: CopyMatchingApplications.self),
            copyApplicationInformation: unsafeBitCast(copyInfoPtr, to: CopyApplicationInformation.self),
            copyApplicationInformationItem: unsafeBitCast(copyItemPtr, to: CopyApplicationInformationItem.self),
            killApplication: unsafeBitCast(killPtr, to: KillApplication.self)
        )
    }()

    /// ASNs for exited records of this app, newest first. Running apps are
    /// returned by the same query but have no LSApplicationExitedTimeKey, so
    /// they are excluded and can never be targeted by the kill path.
    ///
    /// Matching is by resolved bundle path first and bundle identifier second,
    /// because updater-based apps such as Discord put a stub in /Applications
    /// while the running (or exited) bundle lives in a versioned folder under
    /// ~/Library/Application Support.
    static func exitedApplicationASNs(for bundleURL: URL, bundleIdentifier: String? = nil) -> [CFTypeRef] {
        guard let symbols else { return [] }
        let options = [includeExitedKey: kCFBooleanTrue] as CFDictionary
        guard let arrayRef = symbols.copyMatchingApplications(session, options) else {
            if debugLogging { log("LSCopyMatchingApplications returned nil") }
            return []
        }
        let array = arrayRef.takeRetainedValue() as [CFTypeRef]

        let target = bundleURL.standardizedFileURL.resolvingSymlinksInPath()
        let targetBundleID = bundleIdentifier ?? Bundle(url: bundleURL)?.bundleIdentifier
        var matches: [(asn: CFTypeRef, exited: Date)] = []
        for asn in array {
            guard let infoRef = symbols.copyApplicationInformation(session, asn, nil) else { continue }
            let info = infoRef.takeRetainedValue() as NSDictionary
            let pathMatches: Bool = {
                guard let path = info["LSBundlePath"] as? String, !path.isEmpty else { return false }
                let url = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
                return url == target
            }()
            let identifierMatches = targetBundleID.map { id in
                !id.isEmpty && (info["CFBundleIdentifier"] as? String) == id
            } ?? false
            guard pathMatches || identifierMatches else { continue }
            guard let exited = info["LSApplicationExitedTimeKey"] as? Date else { continue }
            matches.append((asn, exited))
        }
        if debugLogging {
            let name = targetBundleID ?? target.lastPathComponent
            log("exited ASNs for \(name): \(matches.count) of \(array.count)")
        }
        return matches.sorted { $0.exited > $1.exited }.map(\.asn)
    }

    /// Process IDs still attached to this exited record's coalition(s).
    private static func coalitionPIDs(for asn: CFTypeRef) -> [pid_t] {
        guard let symbols else { return [] }
        var pids: Set<pid_t> = []
        for key in coalitionPIDKeys {
            guard let value = symbols.copyApplicationInformationItem(session, asn, key)?.takeRetainedValue(),
                  let numbers = value as? [NSNumber] else { continue }
            for number in numbers {
                let pid = number.int32Value
                if pid > 1, pid != getpid() {
                    pids.insert(pid)
                }
            }
        }
        return Array(pids)
    }

    static func stop(_ asns: [CFTypeRef]) -> Bool {
        guard let symbols, !asns.isEmpty else { return false }
        var didWork = false
        for asn in asns {
            // Read the coalition PIDs before asking LaunchServices to kill, so
            // they are still present even if the record is torn down quickly.
            let pids = coalitionPIDs(for: asn)
            let status = symbols.killApplication(session, asn, killOptions)
            if debugLogging {
                log("LSKillApplication(\(asn), \(killOptions)) = \(status); coalition pids \(pids)")
            }
            if status == 0 || status == applicationNotFound {
                didWork = true
            }
            if !pids.isEmpty {
                didWork = true
                terminate(pids)
            }
        }
        return didWork
    }

    /// Sends SIGTERM first so background helpers can clean up, then SIGKILLs
    /// any that are still alive after a short grace period.
    private static func terminate(_ pids: [pid_t]) {
        for pid in pids {
            kill(pid, SIGTERM)
        }
        for _ in 0..<6 {
            if pids.allSatisfy({ kill($0, 0) != 0 }) {
                return
            }
            usleep(50_000)
        }
        for pid in pids where kill(pid, 0) == 0 {
            if debugLogging { log("force-killing coalition pid \(pid)") }
            kill(pid, SIGKILL)
        }
    }
}

/// Resolves a screen point over the Dock to the app whose Dock tile it is,
/// using Accessibility. Folders, minimized windows, the Trash, and Finder
/// itself are skipped because they are not ordinary quittable apps.
final class DockQuitter {
    private let systemWide = AXUIElementCreateSystemWide()
    private let debugLogging = ProcessInfo.processInfo.environment["CLICKKIT_DEBUG"] == "1"
    private let backgroundStopQueue = DispatchQueue(
        label: "com.yashwanth.clickkit.background-stop",
        qos: .userInitiated
    )

    private struct DockTile {
        let element: AXUIElement
        let url: URL
        let isApplicationRunning: Bool
    }

    /// Localized title of the macOS 27 Dock menu item that stops an app that
    /// is still running in the background after its main process quit.
    private static let stopInBackgroundTitles: Set<String> = {
        var titles: Set<String> = ["Stop Running in Background"]
        if let dockBundle = Bundle(path: "/System/Library/CoreServices/Dock.app") {
            let localized = dockBundle.localizedString(
                forKey: "STOP_RUNNING_IN_BACKGROUND",
                value: nil,
                table: "DockMenus"
            )
            if !localized.isEmpty, localized != "STOP_RUNNING_IN_BACKGROUND" {
                titles.insert(localized)
            }
        }
        return titles
    }()

    private var dockPID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first?.processIdentifier
    }

    /// True when the point resolves to Finder's own Dock tile. Finder cannot be
    /// quit normally, so a middle click there closes all Finder windows instead.
    func isFinderDockTile(at point: CGPoint) -> Bool {
        guard let tileURL = dockTile(at: point)?.url else { return false }
        if bundleIdentifier(forAppAt: tileURL) == FinderWindowController.bundleIdentifier {
            return true
        }
        guard let finderURL = NSRunningApplication
            .runningApplications(withBundleIdentifier: FinderWindowController.bundleIdentifier)
            .first?.bundleURL else { return false }
        return tileURL.standardizedFileURL.resolvingSymlinksInPath()
            == finderURL.standardizedFileURL.resolvingSymlinksInPath()
    }

    func runningAppPID(at point: CGPoint) -> pid_t? {
        guard let tile = dockTile(at: point) else { return nil }
        guard let pid = runningAppPID(forTileURL: tile.url) else { return nil }

        // Finder is always running and must never be quit from its Dock tile.
        // Ignoring it here lets the middle click pass through untouched.
        if NSRunningApplication(processIdentifier: pid)?.bundleIdentifier == FinderWindowController.bundleIdentifier {
            return nil
        }
        return pid
    }

    /// Stops a macOS 27 app whose main process has quit but whose Dock tile
    /// remains as "Running in Background". Returns false when the point is not
    /// such a tile, so the middle click passes through untouched.
    func stopBackgroundApp(at point: CGPoint) -> Bool {
        guard let tile = dockTile(at: point) else {
            if debugLogging { log("background stop: no Dock tile at \(point)") }
            return false
        }
        guard tile.isApplicationRunning else {
            if debugLogging { log("background stop: tile \(tile.url.lastPathComponent) is not running") }
            return false
        }
        let target = tile.url.standardizedFileURL.resolvingSymlinksInPath()
        let targetBundleID = bundleIdentifier(forAppAt: tile.url)
        let hasLiveProcess = NSWorkspace.shared.runningApplications.contains { app in
            guard !app.isTerminated else { return false }
            if app.bundleURL?.standardizedFileURL.resolvingSymlinksInPath() == target { return true }
            if let targetBundleID, app.bundleIdentifier == targetBundleID { return true }
            return false
        }
        guard !hasLiveProcess else {
            if debugLogging { log("background stop: \(target.lastPathComponent) still has a live process") }
            return false
        }
        if debugLogging {
            log("background stop: checking exited records for \(targetBundleID ?? target.lastPathComponent)")
        }

        // Look up and stop the exited record off the event-tap thread so the
        // middle click is swallowed immediately without delaying other input.
        backgroundStopQueue.async { [weak self] in
            guard let self else { return }
            let asns = LaunchServicesBackground.exitedApplicationASNs(
                for: tile.url,
                bundleIdentifier: targetBundleID
            )
            guard !asns.isEmpty else { return }
            let attempted = LaunchServicesBackground.stop(asns)
            if attempted {
                // Give LaunchServices a moment to drop the exited record and
                // let Dock remove the tile. If it is still there, fall through
                // to Dock's own stop item, which has Dock's private entitlements.
                for _ in 0..<12 {
                    usleep(100_000)
                    if LaunchServicesBackground.exitedApplicationASNs(
                        for: tile.url,
                        bundleIdentifier: targetBundleID
                    ).isEmpty {
                        if self.debugLogging {
                            log("background stop: cleared \(tile.url.lastPathComponent)")
                        }
                        return
                    }
                }
            }
            if self.debugLogging {
                log("background stop: LaunchServices left \(tile.url.lastPathComponent) running; trying Dock menu")
            }
            // Use the Dock's own localized "Stop Running in Background" menu
            // item as a fallback.
            self.stopBackgroundAppViaDockMenu(tile: tile.element)
        }
        return true
    }

    /// Opens the Dock tile's context menu with AXShowMenu, waits briefly for
    /// DockHelper to populate it, and presses the stop item if present.
    private func stopBackgroundAppViaDockMenu(tile: AXUIElement) {
        guard AXUIElementPerformAction(tile, kAXShowMenuAction as CFString) == .success else { return }

        // The menu is populated asynchronously by DockHelper (~65 ms observed).
        for _ in 0..<80 {
            if let item = findStopItem(in: tile) {
                AXUIElementPerformAction(item, kAXPressAction as CFString)
                return
            }
            usleep(2_000)
        }
        dismissMenu()
    }

    private func findStopItem(in tile: AXUIElement) -> AXUIElement? {
        guard let tileChildren = children(of: tile) else { return nil }
        for child in tileChildren {
            guard stringAttribute(child, kAXRoleAttribute as CFString) == "AXMenu",
                  let items = children(of: child) else { continue }
            for item in items where stringAttribute(item, kAXRoleAttribute as CFString) == "AXMenuItem" {
                let title = stringAttribute(item, kAXTitleAttribute as CFString) ?? ""
                let enabled = boolAttribute(item, kAXEnabledAttribute as CFString) ?? false
                if enabled, Self.stopInBackgroundTitles.contains(title) {
                    return item
                }
            }
        }
        return nil
    }

    private func dismissMenu() {
        let source = CGEventSource(stateID: .hidSystemState)
        for keyDown in [true, false] {
            CGEvent(keyboardEventSource: source, virtualKey: 53, keyDown: keyDown)?
                .post(tap: .cghidEventTap)
        }
    }

    private func dockTile(at point: CGPoint) -> DockTile? {
        guard let dockPID else { return nil }

        var elementRef: AXUIElement?
        let hitStatus = AXUIElementCopyElementAtPosition(
            systemWide,
            Float(point.x),
            Float(point.y),
            &elementRef
        )
        guard hitStatus == .success, let element = elementRef else {
            if debugLogging { log("dock hit test at \(point) failed: \(hitStatus.rawValue)") }
            return nil
        }

        var current: AXUIElement? = element
        var steps = 0
        while let el = current, steps < 12 {
            steps += 1
            var pid: pid_t = 0
            let pidStatus = AXUIElementGetPid(el, &pid)
            if pidStatus == .success, pid != dockPID {
                return nil
            }
            if let subrole = stringAttribute(el, kAXSubroleAttribute as CFString),
               subrole == (kAXApplicationDockItemSubrole as String) {
                guard let url = urlAttribute(el, kAXURLAttribute as CFString) else { return nil }
                let running = boolAttribute(el, kAXIsApplicationRunningAttribute as CFString) ?? false
                return DockTile(element: el, url: url, isApplicationRunning: running)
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

    /// Bundle identifier of the app bundle at a Dock tile URL (for example
    /// com.hnc.Discord for /Applications/Discord.app).
    private func bundleIdentifier(forAppAt url: URL) -> String? {
        Bundle(url: url)?.bundleIdentifier
    }

    /// Matches a Dock tile to its running app. Exact resolved bundle path wins;
    /// if the tile points at a stub or old copy (as updater-based apps such as
    /// Discord do), fall back to a unique running app with the same bundle ID.
    private func runningAppPID(forTileURL url: URL) -> pid_t? {
        let target = url.standardizedFileURL.resolvingSymlinksInPath()
        let running = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        let pathMatches = running.filter {
            $0.bundleURL?.standardizedFileURL.resolvingSymlinksInPath() == target
        }
        if pathMatches.count == 1, let pid = pathMatches.first?.processIdentifier {
            return pid
        }
        guard pathMatches.isEmpty,
              let bundleID = bundleIdentifier(forAppAt: url),
              !bundleID.isEmpty else { return nil }
        let bundleMatches = running.filter { $0.bundleIdentifier == bundleID }
        if bundleMatches.count == 1, let pid = bundleMatches.first?.processIdentifier {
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

    private func children(of element: AXUIElement) -> [AXUIElement]? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return nil }
        return value as? [AXUIElement]
    }

    private func stringAttribute(_ element: AXUIElement, _ attribute: CFString) -> String? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? String
    }

    private func boolAttribute(_ element: AXUIElement, _ attribute: CFString) -> Bool? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? Bool
    }

    private func urlAttribute(_ element: AXUIElement, _ attribute: CFString) -> URL? {
        var value: AnyObject?
        guard AXUIElementCopyAttributeValue(element, attribute, &value) == .success else { return nil }
        return value as? URL
    }
}

/// Closes every Finder window through Accessibility (no extra Automation
/// permission needed). Only invoked from Finder's Dock tile.
final class FinderWindowController {
    static let bundleIdentifier = "com.apple.finder"

    private var finderPID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleIdentifier).first?.processIdentifier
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

            // Plain middle click on Finder's own Dock tile closes all Finder
            // windows. Normal middle clicks inside Finder windows pass through.
            let hasModifiers = !event.flags.intersection(
                [.maskCommand, .maskAlternate, .maskControl, .maskShift]
            ).isEmpty
            if config.closeFinderWindowsOnMiddleClick, !hasModifiers,
               quitter.isFinderDockTile(at: point) {
                if debugLogging {
                    log("point over Finder Dock tile")
                }
                if finder.closeAllWindows() {
                    swallowNextUp = true
                    if debugLogging {
                        log("closed all Finder windows from Finder Dock tile")
                    }
                    return nil
                }
            }

            guard let action = DockQuitPolicy.action(for: event.flags, config: config) else {
                return Unmanaged.passUnretained(event)
            }

            if let pid = quitter.runningAppPID(at: point) {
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
            }

            // A tile can remain after its app quit when macOS 27 keeps it
            // "Running in Background". Stop its remaining work via the Dock.
            if config.stopBackgroundAppOnDockMiddleClick,
               quitter.stopBackgroundApp(at: point) {
                swallowNextUp = true
                if debugLogging {
                    log("stopped Dock app running in background at \(point)")
                }
                return nil
            }

            return Unmanaged.passUnretained(event)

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
