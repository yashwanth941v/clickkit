import Foundation
import CoreFoundation
import CoreGraphics
import IOKit

enum TouchDeviceKind {
    case mouse
    case trackpad
}

struct TouchState {
    let kind: TouchDeviceKind?
    let rawFingerCount: Int
    let activeFingerCount: Int
}

/// Tracks fingers on each MultitouchSupport device separately, because Magic
/// Mouse and trackpad get different treatment:
/// - Magic Mouse: edge-filtered finger count drives optional two-finger right
///   click, three-finger middle click, and optional three-finger tap.
/// - Trackpad: fingers are counted natively (no edge filtering, no right-click
///   conversion; macOS System Settings own two-finger right click). ClickKit
///   only adds middle click via three-finger click and optional three-finger tap.
///
/// The private framework delivers frame callbacks on background threads. The
/// event tap reads the latest active device state on the main thread, so all
/// state here is lock-protected.
///
/// The touch-frame pipeline, middle-click recognition, and tap gesture logic
/// are adapted from MiddleClick (https://github.com/artginzburg/MiddleClick),
/// GPL-3.0. Only finger counts and normalized touch positions (for the Magic
/// Mouse edge band and, when enabled, the current tap gesture) are inspected
/// in memory. Nothing is stored, logged, or sent anywhere.
final class TouchMonitor: @unchecked Sendable {
    static let shared = TouchMonitor()

    private struct DeviceState {
        let kind: TouchDeviceKind
        var rawCount: Int32 = 0
        var activeCount: Int32 = 0

        // Optional three-finger tap tracking, guarded by TouchMonitor.lock.
        var touchStartTime: Date?
        var maybeMiddleClick = false
        var pos1: SIMD2<Float> = .zero
        var pos2: SIMD2<Float> = .zero

        mutating func resetTap() {
            touchStartTime = nil
            maybeMiddleClick = false
            pos1 = .zero
            pos2 = .zero
        }
    }

    // MiddleClick's default tap thresholds: 300 ms and 0.05 summed normalized distance.
    private static let maxTapDuration: TimeInterval = 0.3
    private static let maxTapDistance: Float = 0.05

    private let lock = NSLock()
    private var devices: [UInt: DeviceState] = [:]
    private var activeDeviceKey: UInt?
    private var latestKind: TouchDeviceKind?
    private var latestRawCount: Int32 = 0
    private var latestActiveCount: Int32 = 0
    private var lastEmulatedMiddleClickTime: Date?
    private var naturalMiddleClickLastTime: Date?

    private let debugLogging = ProcessInfo.processInfo.environment["CLICKKIT_DEBUG"] == "1"

    // Main-thread state only.
    private var deviceList: CFMutableArray?

    private lazy var frameCallback: MTFrameCallback = { device, touches, numberOfTouches, _, _ in
        TouchMonitor.shared.handleFrame(
            device: device,
            touches: touches,
            numberOfTouches: numberOfTouches
        )
    }

    private init() {}

    /// Latest state of whichever touch device is currently in use.
    func currentTouchState() -> TouchState {
        lock.lock()
        defer { lock.unlock() }
        return TouchState(
            kind: latestKind,
            rawFingerCount: Int(latestRawCount),
            activeFingerCount: Int(latestActiveCount)
        )
    }

    /// Records that a physical click was converted to a middle click, so the
    /// finger lift that follows is not also treated as a three-finger tap.
    func noteNaturalMiddleClick() {
        lock.lock()
        naturalMiddleClickLastTime = Date()
        lock.unlock()
    }

    // MARK: - Touch frames

    /// Counts touches whose center lies inside the active area of the Magic
    /// Mouse. Only called for mouse devices; trackpads always count natively.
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

    private func handleFrame(
        device: UnsafeRawPointer?,
        touches: UnsafeRawPointer?,
        numberOfTouches: Int32
    ) {
        guard let device else { return }
        let key = UInt(bitPattern: device)
        let config = Config.shared.snapshot()
        let now = Date()
        var emulateTap = false
        var debugMessage: String?

        lock.lock()
        guard var state = devices[key] else {
            lock.unlock()
            return
        }

        let previousRaw = state.rawCount
        let previousActive = state.activeCount
        let activeCount: Int32
        if state.kind == .mouse {
            activeCount = countActiveFingers(
                touches: touches,
                numberOfTouches: numberOfTouches,
                config: config
            )
        } else {
            activeCount = numberOfTouches
        }
        state.rawCount = numberOfTouches
        state.activeCount = activeCount

        if config.middleClickEnabled && config.threeFingerTapEnabled {
            emulateTap = processTap(
                state: &state,
                touches: touches,
                numberOfTouches: numberOfTouches,
                now: now
            )
        } else {
            state.resetTap()
        }

        if (numberOfTouches > 0 && previousRaw == 0) || activeDeviceKey == nil {
            activeDeviceKey = key
        } else if numberOfTouches == 0, activeDeviceKey == key {
            if let other = devices.first(where: { $0.key != key && $0.value.rawCount > 0 })?.key {
                activeDeviceKey = other
            }
        }

        devices[key] = state

        if let activeKey = activeDeviceKey, let activeState = devices[activeKey] {
            latestKind = activeState.kind
            latestRawCount = activeState.rawCount
            latestActiveCount = activeState.activeCount
        }

        if state.rawCount != previousRaw || state.activeCount != previousActive {
            let kindName = state.kind == .mouse ? "mouse" : "trackpad"
            debugMessage = "\(kindName) fingers: \(numberOfTouches) active: \(activeCount)"
        }
        lock.unlock()

        if let debugMessage, debugLogging {
            log(debugMessage)
        }
        if emulateTap {
            if debugLogging {
                log("emulated middle click (three-finger tap)")
            }
            postMiddleClick()
        }
    }

    /// Caller must hold `lock`. Returns true when a three-finger tap finished
    /// on this frame and a synthetic middle click should be posted.
    /// Mirrors MiddleClick's tap distance and timing logic, fixed to 3 fingers.
    private func processTap(
        state: inout DeviceState,
        touches: UnsafeRawPointer?,
        numberOfTouches: Int32,
        now: Date
    ) -> Bool {
        if numberOfTouches == 0 {
            guard let startTime = state.touchStartTime else { return false }
            let elapsed = now.timeIntervalSince(startTime)
            state.touchStartTime = nil

            let moved = state.pos1.x != 0 || state.pos1.y != 0
            let delta = abs(state.pos1.x - state.pos2.x) + abs(state.pos1.y - state.pos2.y)
            guard moved, elapsed <= Self.maxTapDuration, delta < Self.maxTapDistance else { return false }

            if let natural = naturalMiddleClickLastTime,
               now.timeIntervalSince(natural) <= Self.maxTapDuration * 0.75 {
                return false
            }
            if let lastEmulated = lastEmulatedMiddleClickTime,
               now.timeIntervalSince(lastEmulated) < Self.maxTapDuration * 0.3 {
                return false
            }
            lastEmulatedMiddleClickTime = now
            return true
        }

        if state.touchStartTime == nil {
            state.touchStartTime = now
            state.maybeMiddleClick = true
            state.pos1 = .zero
            state.pos2 = .zero
        } else if state.maybeMiddleClick, let startTime = state.touchStartTime,
                  now.timeIntervalSince(startTime) > Self.maxTapDuration {
            state.maybeMiddleClick = false
        }

        let fingersQua: Int32 = 3
        if numberOfTouches < fingersQua {
            return false
        }
        if numberOfTouches > fingersQua {
            state.maybeMiddleClick = false
            state.pos1 = .zero
            return false
        }
        guard let touches else { return false }

        if state.maybeMiddleClick {
            state.pos1 = .zero
        } else {
            state.pos2 = .zero
        }

        let buffer = touches.assumingMemoryBound(to: MTTouch.self)
        var sum = SIMD2<Float>.zero
        for index in 0..<Int(fingersQua) {
            let position = buffer[index].normalizedVector.position
            sum += SIMD2<Float>(position.x, position.y)
        }

        if state.maybeMiddleClick {
            state.pos1 += sum
        } else {
            state.pos2 += sum
        }

        if state.maybeMiddleClick {
            state.pos2 = state.pos1
            state.maybeMiddleClick = false
        }
        return false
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

    // MARK: - Device classification

    /// Reads the IOKit description of each AppleMultitouchDevice so a device
    /// can be classified as a Magic Mouse or a trackpad.
    private func deviceKindsByLocationID() -> [UInt32: TouchDeviceKind] {
        var result: [UInt32: TouchDeviceKind] = [:]
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("AppleMultitouchDevice"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return result
        }
        defer { IOObjectRelease(iterator) }

        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            defer { IOObjectRelease(service) }

            var unmanagedProperties: Unmanaged<CFMutableDictionary>?
            guard IORegistryEntryCreateCFProperties(
                service,
                &unmanagedProperties,
                kCFAllocatorDefault,
                0
            ) == KERN_SUCCESS,
                let properties = unmanagedProperties?.takeRetainedValue() as? [String: Any]
            else { continue }

            let locationID = (properties["LocationID"] as? NSNumber)?.uint32Value
                ?? (properties["LocationID"] as? UInt32)
            guard let locationID else { continue }

            let product = (properties["Product"] as? String) ?? ""
            let transport = (properties["Transport"] as? String) ?? ""
            let width = (properties["Sensor Surface Width"] as? NSNumber)?.doubleValue ?? 0
            let height = (properties["Sensor Surface Height"] as? NSNumber)?.doubleValue ?? 0

            let kind: TouchDeviceKind
            if product.localizedCaseInsensitiveContains("trackpad") {
                kind = .trackpad
            } else if product.localizedCaseInsensitiveContains("mouse") {
                kind = .mouse
            } else if width > 0, height > 0 {
                // Magic Mouse touch surface is taller than wide; trackpads are wider than tall.
                kind = width >= height ? .trackpad : .mouse
            } else {
                kind = transport == "Bluetooth" ? .mouse : .trackpad
            }
            result[locationID] = kind
        }
        return result
    }

    private func classifyDevice(
        _ device: UnsafeRawPointer,
        byLocationID: [UInt32: TouchDeviceKind]
    ) -> TouchDeviceKind {
        var deviceID: UInt64 = 0
        if MTDeviceGetDeviceID(device, &deviceID) == 0 {
            let locationID = UInt32(truncatingIfNeeded: deviceID)
            if let kind = byLocationID[locationID] {
                return kind
            }
        }
        return MTDeviceIsBuiltIn(device) ? .trackpad : .mouse
    }

    // MARK: - Device lifecycle (main thread)

    /// Must be called on the main thread.
    func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        stop()

        let kindsByLocationID = deviceKindsByLocationID()

        guard let list = MTDeviceCreateList()?.takeRetainedValue() else {
            log("Multitouch device list unavailable")
            return
        }

        let count = CFArrayGetCount(list)
        var registered = 0

        for index in 0..<count {
            guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
            let kind = classifyDevice(device, byLocationID: kindsByLocationID)
            let key = UInt(bitPattern: device)

            lock.lock()
            devices[key] = DeviceState(kind: kind)
            lock.unlock()

            if MTRegisterContactFrameCallback(device, frameCallback) {
                MTDeviceStart(device, 0)
                registered += 1
                if debugLogging {
                    log("touch device \(index): \(kind == .mouse ? "mouse" : "trackpad")")
                }
            } else {
                lock.lock()
                devices.removeValue(forKey: key)
                lock.unlock()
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

        if let list = deviceList {
            let count = CFArrayGetCount(list)
            for index in 0..<count {
                guard let device = CFArrayGetValueAtIndex(list, index) else { continue }
                MTDeviceStop(device)
                _ = MTUnregisterContactFrameCallback(device, frameCallback)
            }
        }
        deviceList = nil

        lock.lock()
        devices.removeAll()
        activeDeviceKey = nil
        latestKind = nil
        latestRawCount = 0
        latestActiveCount = 0
        lastEmulatedMiddleClickTime = nil
        naturalMiddleClickLastTime = nil
        lock.unlock()
    }
}
