import Foundation

/// App preferences, persisted in this app's own defaults domain.
///
/// Read from the event tap and the MultitouchSupport frame callback threads,
/// so every access goes through `lock`; write methods update both the cached
/// snapshot and UserDefaults.
final class Config: @unchecked Sendable {
    static let shared = Config()

    struct Snapshot {
        var rightClickEnabled: Bool
        var middleClickEnabled: Bool
        var edgeSafeAreaEnabled: Bool
        var autoHideMenuBarIcon: Bool
        var dockQuitEnabled: Bool
        var dockForceQuitEnabled: Bool
        var closeFinderWindowsOnMiddleClick: Bool
        var stopBackgroundAppOnDockMiddleClick: Bool
        var edgeMargin: Float
        var palmMargin: Float
    }

    private enum Keys {
        static let rightClickEnabled = "rightClickEnabled"
        static let middleClickEnabled = "middleClickEnabled"
        static let edgeSafeAreaEnabled = "edgeSafeAreaEnabled"
        static let autoHideMenuBarIcon = "autoHideMenuBarIcon"
        static let dockQuitEnabled = "dockQuitEnabled"
        static let dockForceQuitEnabled = "dockForceQuitEnabled"
        static let closeFinderWindowsOnMiddleClick = "closeFinderWindowsOnMiddleClick"
        static let stopBackgroundAppOnDockMiddleClick = "stopBackgroundAppOnDockMiddleClick"
        static let edgeMargin = "edgeMargin"
        static let palmMargin = "palmMargin"
    }

    /// Default outer band (fraction of the Magic Mouse surface on each side)
    /// ignored when counting fingers, so a finger resting on the curved edge
    /// does not turn a single-finger click into a two-finger right click.
    static let defaultEdgeMargin: Float = 0.05

    /// Default rear band (fraction of the Magic Mouse surface nearest the
    /// wrist) ignored so a palm resting on the back of the mouse does not
    /// register as an extra finger. Normalized y grows away from the wrist.
    static let defaultPalmMargin: Float = 0.45

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var state: Snapshot

    private init() {
        defaults = .standard

        let storedEdgeMargin = defaults.object(forKey: Keys.edgeMargin) != nil
            ? defaults.float(forKey: Keys.edgeMargin)
            : Self.defaultEdgeMargin
        let storedPalmMargin = defaults.object(forKey: Keys.palmMargin) != nil
            ? defaults.float(forKey: Keys.palmMargin)
            : Self.defaultPalmMargin

        state = Snapshot(
            rightClickEnabled: Self.storedBool(forKey: Keys.rightClickEnabled, default: true),
            middleClickEnabled: Self.storedBool(forKey: Keys.middleClickEnabled, default: true),
            edgeSafeAreaEnabled: Self.storedBool(forKey: Keys.edgeSafeAreaEnabled, default: true),
            autoHideMenuBarIcon: Self.storedBool(forKey: Keys.autoHideMenuBarIcon, default: false),
            dockQuitEnabled: Self.storedBool(forKey: Keys.dockQuitEnabled, default: true),
            dockForceQuitEnabled: Self.storedBool(forKey: Keys.dockForceQuitEnabled, default: true),
            closeFinderWindowsOnMiddleClick: Self.storedBool(forKey: Keys.closeFinderWindowsOnMiddleClick, default: true),
            stopBackgroundAppOnDockMiddleClick: Self.storedBool(forKey: Keys.stopBackgroundAppOnDockMiddleClick, default: true),
            edgeMargin: min(0.25, max(0.0, storedEdgeMargin)),
            palmMargin: min(0.6, max(0.0, storedPalmMargin))
        )
    }

    private static func storedBool(forKey key: String, default defaultValue: Bool) -> Bool {
        let defaults = UserDefaults.standard
        return defaults.object(forKey: key) != nil ? defaults.bool(forKey: key) : defaultValue
    }

    func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    var rightClickEnabled: Bool {
        get { snapshot().rightClickEnabled }
        set {
            lock.lock()
            state.rightClickEnabled = newValue
            lock.unlock()
            defaults.set(newValue, forKey: Keys.rightClickEnabled)
        }
    }

    var middleClickEnabled: Bool {
        get { snapshot().middleClickEnabled }
        set {
            lock.lock()
            state.middleClickEnabled = newValue
            lock.unlock()
            defaults.set(newValue, forKey: Keys.middleClickEnabled)
        }
    }

    var edgeSafeAreaEnabled: Bool {
        get { snapshot().edgeSafeAreaEnabled }
        set {
            lock.lock()
            state.edgeSafeAreaEnabled = newValue
            lock.unlock()
            defaults.set(newValue, forKey: Keys.edgeSafeAreaEnabled)
        }
    }

    var autoHideMenuBarIcon: Bool {
        get { snapshot().autoHideMenuBarIcon }
        set {
            lock.lock()
            state.autoHideMenuBarIcon = newValue
            lock.unlock()
            defaults.set(newValue, forKey: Keys.autoHideMenuBarIcon)
        }
    }

    var dockQuitEnabled: Bool {
        get { snapshot().dockQuitEnabled }
        set {
            lock.lock()
            state.dockQuitEnabled = newValue
            lock.unlock()
            defaults.set(newValue, forKey: Keys.dockQuitEnabled)
        }
    }

    var dockForceQuitEnabled: Bool {
        get { snapshot().dockForceQuitEnabled }
        set {
            lock.lock()
            state.dockForceQuitEnabled = newValue
            lock.unlock()
            defaults.set(newValue, forKey: Keys.dockForceQuitEnabled)
        }
    }

    var closeFinderWindowsOnMiddleClick: Bool {
        get { snapshot().closeFinderWindowsOnMiddleClick }
        set {
            lock.lock()
            state.closeFinderWindowsOnMiddleClick = newValue
            lock.unlock()
            defaults.set(newValue, forKey: Keys.closeFinderWindowsOnMiddleClick)
        }
    }

    var stopBackgroundAppOnDockMiddleClick: Bool {
        get { snapshot().stopBackgroundAppOnDockMiddleClick }
        set {
            lock.lock()
            state.stopBackgroundAppOnDockMiddleClick = newValue
            lock.unlock()
            defaults.set(newValue, forKey: Keys.stopBackgroundAppOnDockMiddleClick)
        }
    }
}
