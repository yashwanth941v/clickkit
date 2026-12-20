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
        var threeFingerTapEnabled: Bool
        var edgeSafeAreaEnabled: Bool
        var autoHideMenuBarIcon: Bool
        var dockQuitEnabled: Bool
        var dockForceQuitEnabled: Bool
        var closeFinderWindowsOnMiddleClick: Bool
        var edgeMargin: Float
    }

    private enum Keys {
        static let rightClickEnabled = "rightClickEnabled"
        static let middleClickEnabled = "middleClickEnabled"
        static let threeFingerTapEnabled = "threeFingerTapEnabled"
        static let edgeSafeAreaEnabled = "edgeSafeAreaEnabled"
        static let autoHideMenuBarIcon = "autoHideMenuBarIcon"
        static let dockQuitEnabled = "dockQuitEnabled"
        static let dockForceQuitEnabled = "dockForceQuitEnabled"
        static let closeFinderWindowsOnMiddleClick = "closeFinderWindowsOnMiddleClick"
        static let edgeMargin = "edgeMargin"
    }

    /// Default outer band (fraction of the Magic Mouse surface on each side)
    /// ignored when counting fingers, so a finger resting on the curved edge
    /// does not turn a single-finger click into a two-finger right click.
    static let defaultEdgeMargin: Float = 0.05

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var state: Snapshot

    private init() {
        defaults = .standard

        let storedEdgeMargin = defaults.object(forKey: Keys.edgeMargin) != nil
            ? defaults.float(forKey: Keys.edgeMargin)
            : Self.defaultEdgeMargin

        state = Snapshot(
            rightClickEnabled: Self.storedBool(forKey: Keys.rightClickEnabled, default: true),
            middleClickEnabled: Self.storedBool(forKey: Keys.middleClickEnabled, default: true),
            threeFingerTapEnabled: Self.storedBool(forKey: Keys.threeFingerTapEnabled, default: false),
            edgeSafeAreaEnabled: Self.storedBool(forKey: Keys.edgeSafeAreaEnabled, default: true),
            autoHideMenuBarIcon: Self.storedBool(forKey: Keys.autoHideMenuBarIcon, default: false),
            dockQuitEnabled: Self.storedBool(forKey: Keys.dockQuitEnabled, default: true),
            dockForceQuitEnabled: Self.storedBool(forKey: Keys.dockForceQuitEnabled, default: true),
            closeFinderWindowsOnMiddleClick: Self.storedBool(forKey: Keys.closeFinderWindowsOnMiddleClick, default: false),
            edgeMargin: min(0.25, max(0.0, storedEdgeMargin))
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

    var threeFingerTapEnabled: Bool {
        get { snapshot().threeFingerTapEnabled }
        set {
            lock.lock()
            state.threeFingerTapEnabled = newValue
            lock.unlock()
            defaults.set(newValue, forKey: Keys.threeFingerTapEnabled)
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
}
