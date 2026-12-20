import Foundation
import CoreFoundation
import CoreGraphics

/// Tracks how many fingers rest on the Magic Mouse / trackpad surface and,
/// when tap-to-click is enabled, turns a tap with the configured number of
/// fingers into an emulated middle click.
///
/// The private framework delivers a frame callback on a background thread
/// whenever fingers touch or move. The event tap reads the latest finger count
/// on the main thread, so all state here is lock-protected.
///
/// Tap-to-click detection and the touch-count based middle click are adapted
/// from MiddleClick (https://github.com/artginzburg/MiddleClick), GPL-3.0.
/// Only the finger count and, while tap-to-click is on, the summed normalized
/// positions during the current gesture are inspected in memory. Nothing is
/// stored, logged, or sent anywhere.
final class TouchMonitor: @unchecked Sendable {
    static let shared = TouchMonitor()

    private let lock = NSLock()
    private var latestFingerCount: Int32 = 0
    private var latestActiveFingerCount: Int32 = 0

    // Tap-to-click gesture state, guarded by `lock`.
    private var touchStartTime: Date?
    private var maybeMiddleClick = false
    private var middleClickPos1: SIMD2<Float> = .zero
    private var middleClickPos2: SIMD2<Float> = .zero
    private var lastEmulatedMiddleClickTime: Date?
    private var naturalMiddleClickLastTime: Date?

    private let debugLogging = ProcessInfo.processInfo.environment["TFRC_DEBUG"] == "1"

    // Main-thread state only.
    private var deviceList: CFMutableArray?
    private var deviceCount = 0

    private lazy var frameCallback: MTFrameCallback = { _, touches, numberOfTouches, _, _ in
        TouchMonitor.shared.handleFrame(touches: touches, numberOfTouches: numberOfTouches)
    }

    private init() {}

    /// Number of fingers currently inside the active area (excluding fingers
    /// resting in the outer edge band when the safe area is enabled). Called
    /// from the event tap to decide between right click and middle click.
    func currentActiveFingerCount() -> Int {
        lock.lock()
        defer { lock.unlock() }
        return Int(latestActiveFingerCount)
    }

    /// Records that a physical click was converted to a middle click, so the
    /// finger lift that follows is not also treated as a tap.
    func noteNaturalMiddleClick() {
        lock.lock()
        naturalMiddleClickLastTime = Date()
        lock.unlock()
    }

    // MARK: - Touch frames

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
        let config = Config.shared.snapshot()
        let now = Date()
        var countChanged = false
        var emulateMiddleClick = false
        let activeCount = countActiveFingers(
            touches: touches,
            numberOfTouches: numberOfTouches,
            config: config
        )

        lock.lock()
        if latestFingerCount != numberOfTouches {
            latestFingerCount = numberOfTouches
            countChanged = true
        }
        if latestActiveFingerCount != activeCount {
            latestActiveFingerCount = activeCount
            countChanged = true
        }

        guard !config.isPaused, config.tapToClick else {
            touchStartTime = nil
            maybeMiddleClick = false
            middleClickPos1 = .zero
            middleClickPos2 = .zero
            lock.unlock()
            if countChanged && debugLogging {
                log("fingers: \(numberOfTouches) active: \(activeCount)")
            }
            return
        }

        let fingersQua = Int32(config.middleClickFingers)

        if numberOfTouches == 0 {
            if let startTime = touchStartTime {
                let elapsed = now.timeIntervalSince(startTime)
                touchStartTime = nil

                let moved = middleClickPos1.x != 0 || middleClickPos1.y != 0
                let delta = abs(middleClickPos1.x - middleClickPos2.x)
                    + abs(middleClickPos1.y - middleClickPos2.y)

                let focused = config.focusedBundleID
                let ignored = focused.map { config.ignoredAppBundles.contains($0) } ?? false
                let naturalRecently = naturalMiddleClickLastTime
                    .map { now.timeIntervalSince($0) <= config.maxTimeDelta * 0.75 } ?? false

                if moved, elapsed <= config.maxTimeDelta, delta < config.maxDistanceDelta,
                   !ignored, !naturalRecently {
                    let recentlyEmulated = lastEmulatedMiddleClickTime
                        .map { now.timeIntervalSince($0) < config.maxTimeDelta * 0.3 } ?? false
                    if !recentlyEmulated {
                        lastEmulatedMiddleClickTime = now
                        emulateMiddleClick = true
                    }
                }
            }
        } else {
            if touchStartTime == nil {
                touchStartTime = now
                maybeMiddleClick = true
                middleClickPos1 = .zero
                middleClickPos2 = .zero
            } else if maybeMiddleClick, let startTime = touchStartTime,
                      now.timeIntervalSince(startTime) > config.maxTimeDelta {
                maybeMiddleClick = false
            }

            if numberOfTouches < fingersQua {
                // Too few fingers for a tap gesture; wait for the count to change.
            } else if !config.allowMoreFingers && numberOfTouches > fingersQua {
                maybeMiddleClick = false
                middleClickPos1 = .zero
            } else if let touches {
                processTouches(touches, fingersQua: Int(fingersQua))
            }
        }
        lock.unlock()

        if countChanged && debugLogging {
            log("fingers: \(numberOfTouches) active: \(activeCount)")
        }
        if emulateMiddleClick {
            if debugLogging {
                log("emulated middle click (\(config.middleClickFingers)-finger tap)")
            }
            postMiddleClick()
        }
    }

    /// Caller must hold `lock`. Mirrors MiddleClick's tap distance tracking:
    /// `middleClickPos1` is the summed touch position on the first frame of the
    /// gesture and `middleClickPos2` is the summed position on the latest frame.
    private func processTouches(_ touches: UnsafeRawPointer, fingersQua: Int) {
        if maybeMiddleClick {
            middleClickPos1 = .zero
        } else {
            middleClickPos2 = .zero
        }

        let buffer = touches.assumingMemoryBound(to: MTTouch.self)
        var sum = SIMD2<Float>.zero
        for index in 0..<fingersQua {
            let position = buffer[index].normalizedVector.position
            sum += SIMD2<Float>(position.x, position.y)
        }

        if maybeMiddleClick {
            middleClickPos1 += sum
        } else {
            middleClickPos2 += sum
        }

        if maybeMiddleClick {
            middleClickPos2 = middleClickPos1
            maybeMiddleClick = false
        }
    }

    /// Posts a synthetic middle click at the pointer location for tap-to-click.
    private func postMiddleClick() {
        guard let location = CGEvent(source: nil)?.location else { return }
        let button = CGMouseButton.center
        CGEvent(
            mouseEventSource: nil,
            mouseType: .otherMouseDown,
            mouseCursorPosition: location,
            mouseButton: button
        )?.post(tap: .cghidEventTap)
        CGEvent(
            mouseEventSource: nil,
            mouseType: .otherMouseUp,
            mouseCursorPosition: location,
            mouseButton: button
        )?.post(tap: .cghidEventTap)
    }

    private func resetState() {
        lock.lock()
        latestFingerCount = 0
        latestActiveFingerCount = 0
        touchStartTime = nil
        maybeMiddleClick = false
        middleClickPos1 = .zero
        middleClickPos2 = .zero
        lastEmulatedMiddleClickTime = nil
        naturalMiddleClickLastTime = nil
        lock.unlock()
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
        deviceCount = count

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
        deviceCount = 0
    }
}
