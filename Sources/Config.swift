import Foundation

/// App preferences, persisted in this app's own defaults domain.
///
/// Read from the event tap and the MultitouchSupport frame callback threads,
/// so every access goes through `lock`; write methods update both the cached
/// snapshot and UserDefaults.
final class Config: @unchecked Sendable {
    static let shared = Config()

    struct Snapshot {
        var middleClickFingers: Int
        var allowMoreFingers: Bool
        var tapToClick: Bool
        var maxDistanceDelta: Float
        var maxTimeDelta: TimeInterval
        var ignoredAppBundles: Set<String>
        var focusedBundleID: String?
        var isPaused: Bool
        var edgeSafeAreaEnabled: Bool
        var edgeMargin: Float
    }

    private enum Keys {
        static let middleClickFingers = "middleClickFingers"
        static let allowMoreFingers = "allowMoreFingers"
        static let tapToClick = "tapToClick"
        static let maxDistanceDelta = "maxDistanceDelta"
        static let maxTimeDelta = "maxTimeDelta"
        static let ignoredAppBundles = "ignoredAppBundles"
        static let edgeSafeAreaEnabled = "edgeSafeAreaEnabled"
        static let edgeMargin = "edgeMargin"
    }

    /// Default outer band (fraction of the surface on each side) ignored when
    /// counting fingers, so a finger resting on the curved edge does not turn
    /// a single-finger click into a two-finger right click.
    static let defaultEdgeMargin: Float = 0.05

    /// Two fingers are always reserved for the right click, so the middle
    /// click can be configured for three, four, or five fingers.
    static let fingerRange = 3...5

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var state: Snapshot

    private init() {
        defaults = .standard

        let storedFingers = defaults.object(forKey: Keys.middleClickFingers) as? Int ?? 3
        let fingers = min(Self.fingerRange.upperBound, max(Self.fingerRange.lowerBound, storedFingers))

        let tapToClick: Bool
        if defaults.object(forKey: Keys.tapToClick) != nil {
            tapToClick = defaults.bool(forKey: Keys.tapToClick)
        } else {
            // Same default as MiddleClick: follow the system tap-to-click setting.
            tapToClick = SystemPermissions.isSystemTapToClickEnabled()
        }

        let maxDistanceDelta = defaults.object(forKey: Keys.maxDistanceDelta) != nil
            ? defaults.float(forKey: Keys.maxDistanceDelta)
            : 0.05
        let maxTimeMilliseconds = defaults.object(forKey: Keys.maxTimeDelta) != nil
            ? defaults.double(forKey: Keys.maxTimeDelta)
            : 300.0

        let edgeSafeAreaEnabled = defaults.object(forKey: Keys.edgeSafeAreaEnabled) != nil
            ? defaults.bool(forKey: Keys.edgeSafeAreaEnabled)
            : true
        let storedEdgeMargin = defaults.object(forKey: Keys.edgeMargin) != nil
            ? defaults.float(forKey: Keys.edgeMargin)
            : Self.defaultEdgeMargin
        let edgeMargin = min(0.25, max(0.0, storedEdgeMargin))

        state = Snapshot(
            middleClickFingers: fingers,
            allowMoreFingers: defaults.bool(forKey: Keys.allowMoreFingers),
            tapToClick: tapToClick,
            maxDistanceDelta: maxDistanceDelta,
            maxTimeDelta: maxTimeMilliseconds / 1000.0,
            ignoredAppBundles: Set(defaults.stringArray(forKey: Keys.ignoredAppBundles) ?? []),
            focusedBundleID: nil,
            isPaused: false,
            edgeSafeAreaEnabled: edgeSafeAreaEnabled,
            edgeMargin: edgeMargin
        )
    }

    func snapshot() -> Snapshot {
        lock.lock()
        defer { lock.unlock() }
        return state
    }

    // MARK: - Setters

    var middleClickFingers: Int {
        get { snapshot().middleClickFingers }
        set {
            let clamped = min(Self.fingerRange.upperBound, max(Self.fingerRange.lowerBound, newValue))
            lock.lock()
            state.middleClickFingers = clamped
            lock.unlock()
            defaults.set(clamped, forKey: Keys.middleClickFingers)
        }
    }

    var allowMoreFingers: Bool {
        get { snapshot().allowMoreFingers }
        set {
            lock.lock()
            state.allowMoreFingers = newValue
            lock.unlock()
            defaults.set(newValue, forKey: Keys.allowMoreFingers)
        }
    }

    var tapToClick: Bool {
        get { snapshot().tapToClick }
        set {
            lock.lock()
            state.tapToClick = newValue
            lock.unlock()
            defaults.set(newValue, forKey: Keys.tapToClick)
        }
    }

    var isPaused: Bool {
        get { snapshot().isPaused }
        set {
            lock.lock()
            state.isPaused = newValue
            lock.unlock()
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

    /// Runtime-only; updated as the frontmost app changes.
    var focusedBundleID: String? {
        get { snapshot().focusedBundleID }
        set {
            lock.lock()
            state.focusedBundleID = newValue
            lock.unlock()
        }
    }

    func toggleIgnoredApp(_ bundleID: String) {
        lock.lock()
        if state.ignoredAppBundles.contains(bundleID) {
            state.ignoredAppBundles.remove(bundleID)
        } else {
            state.ignoredAppBundles.insert(bundleID)
        }
        let updated = state.ignoredAppBundles.sorted()
        lock.unlock()
        defaults.set(updated, forKey: Keys.ignoredAppBundles)
    }
}
