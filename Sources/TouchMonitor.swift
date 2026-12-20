import Foundation
import CoreFoundation

/// Tracks how many fingers currently rest on the Magic Mouse / trackpad surface.
///
/// The private framework delivers a frame callback on a background thread
/// whenever the finger count changes (and while fingers move). The event tap
/// reads the latest count on the main thread, so access is lock-protected.
final class TouchMonitor: @unchecked Sendable {
    static let shared = TouchMonitor()

    private let lock = NSLock()
    private var latestFingerCount: Int32 = 0
    private let debugLogging = ProcessInfo.processInfo.environment["TFRC_DEBUG"] == "1"

    // Main-thread state only.
    private var deviceList: CFMutableArray?
    private var deviceCount = 0

    private lazy var frameCallback: MTFrameCallback = { _, _, numberOfTouches, _, _ in
        TouchMonitor.shared.updateFingerCount(numberOfTouches)
    }

    private init() {}

    /// True only while exactly two fingers are on the surface. Three fingers
    /// must stay untouched so MiddleClick can keep doing its middle click.
    var isTwoFingersDown: Bool {
        lock.lock()
        defer { lock.unlock() }
        return latestFingerCount == 2
    }

    private func updateFingerCount(_ count: Int32) {
        lock.lock()
        let changed = latestFingerCount != count
        latestFingerCount = count
        lock.unlock()

        if changed && debugLogging {
            log("fingers: \(count)")
        }
    }

    private func resetFingerCount() {
        lock.lock()
        latestFingerCount = 0
        lock.unlock()
    }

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
        deviceCount = count

        if debugLogging {
            log("touch monitor started on \(registered)/\(count) device(s)")
        }
    }

    /// Must be called on the main thread.
    func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        resetFingerCount()

        if let list = deviceList {
            let count = CFArrayGetCount(list)
            for index in 0..<count {
                guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
                MTDeviceStop(device)
                _ = MTUnregisterContactFrameCallback(device, frameCallback)
            }
        }

        deviceList = nil
        deviceCount = 0
    }
}
