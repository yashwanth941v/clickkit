import Foundation
import CoreFoundation

/// Tracks how many fingers rest in the active area of the Magic Mouse /
/// trackpad surface.
///
/// The private framework delivers a frame callback on a background thread
/// whenever fingers touch or move. The event tap reads the latest active count
/// on the main thread, so all state here is lock-protected.
///
/// The touch-frame pipeline and middle-click recognition are adapted from
/// MiddleClick (https://github.com/artginzburg/MiddleClick), GPL-3.0.
/// Only the finger count and normalized touch positions (to ignore fingers
/// resting in the outer edge band) are inspected in memory. Nothing is stored,
/// logged, or sent anywhere.
final class TouchMonitor: @unchecked Sendable {
    static let shared = TouchMonitor()

    private let lock = NSLock()
    private var latestFingerCount: Int32 = 0
    private var latestActiveFingerCount: Int32 = 0
    private let debugLogging = ProcessInfo.processInfo.environment["CLICKKIT_DEBUG"] == "1"

    // Main-thread state only.
    private var deviceList: CFMutableArray?

    private lazy var frameCallback: MTFrameCallback = { _, touches, numberOfTouches, _, _ in
        TouchMonitor.shared.handleFrame(touches: touches, numberOfTouches: numberOfTouches)
    }

    private init() {}

    /// Number of fingers inside the active area (excluding fingers resting in
    /// the outer edge band when the safe area is enabled). Called from the
    /// event tap to decide between right click and middle click.
    func currentActiveFingerCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return Int(latestActiveFingerCount)
    }

    /// Counts touches whose center lies inside the active area, ignoring the
    /// outer `edgeMargin` band on each side when the safe area is enabled.
    private func countActiveFingers(
        touches: UnsafeRawPointer?,
        numberOfTouches: Int32,
        config: Config.Snapshot
    ) -> Int32 {
        guard numberOfTouches > 0 else { return 0 }
        guard config.edgeSafeAreaEnabled, let touches else { return numberOfTouches }

        let margin = config.edgeMargin
        let upper = 1.0 - margin
        let buffer = touches.assumingMemoryBound(to: MTTouch.self)
        var active: Int32 = 0
        for index in 0..<Int(numberOfTouches) {
            let position = buffer[index].normalizedVector.position
            if position.x >= margin, position.x <= upper,
               position.y >= margin, position.y <= upper {
                active += 1
            }
        }
        return active
    }

    private func handleFrame(touches: UnsafeRawPointer?, numberOfTouches: Int32) {
        let activeCount = countActiveFingers(
            touches: touches,
            numberOfTouches: numberOfTouches,
            config: Config.shared.snapshot()
        )

        lock.lock()
        let changed = latestFingerCount != numberOfTouches || latestActiveFingerCount != activeCount
        latestFingerCount = numberOfTouches
        latestActiveFingerCount = activeCount
        lock.unlock()

        if changed && debugLogging {
            log("fingers: \(numberOfTouches) active: \(activeCount)")
        }
    }

    // MARK: - Device lifecycle (main thread)

    /// Must be called on the main thread.
    func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        stop()

        guard let list = MTDeviceCreateList()?.takeRetainedValue() else {
            log("Multitouch device list unavailable")
            return
        }

        let count = CFArrayGetCount(list)
        var registered = 0

        for index in 0..<count {
            guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
            if MTRegisterContactFrameCallback(device, frameCallback) {
                MTDeviceStart(device, 0)
                registered += 1
            }
        }

        // Keep the list alive while its devices are registered.
        deviceList = list

        if debugLogging {
            log("touch monitor started on \(registered)/\(count) device(s)")
        }
    }

    /// Must be called on the main thread.
    func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        resetState()

        if let list = deviceList {
            let count = CFArrayGetCount(list)
            for index in 0..<count {
                guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
                MTDeviceStop(device)
                _ = MTUnregisterContactFrameCallback(device, frameCallback)
            }
        }

        deviceList = nil
    }

    private func resetState() {
        lock.lock()
        latestFingerCount = 0
        latestActiveFingerCount = 0
        lock.unlock()
    }
}
