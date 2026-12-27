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
/// - Magic Mouse: the edge/palm-filtered finger count drives optional
///   two-finger right click, so resting fingers do not fake a second finger.
///   Three-finger middle click uses the raw finger count so it works anywhere
///   on the surface. Taps are never turned into middle clicks on a mouse.
/// - Trackpad: fingers are counted natively (no edge filtering, no right-click
///   conversion; macOS System Settings own two-finger right click). ClickKit
///   adds three-finger middle click and, when macOS "Tap to click" is enabled,
///   three-finger tap as middle click, plus Dock quitting.
///
/// The private framework delivers frame callbacks on background threads. The
/// event tap reads the latest active device state on the main thread, so all
/// state here is lock-protected.
///
/// The touch-frame pipeline and middle-click recognition are adapted from
/// MiddleClick (https://github.com/artginzburg/MiddleClick), created by
/// Clément Beffa, maintained by Arthur Ginzburg and contributors, GPL-3.0.
/// The per-contact three-finger tap recognizer is adapted from MiddleQuit
/// (https://github.com/LoopyDev/MiddleQuit), Copyright (C) 2025-2026 LoopyDev,
/// GPL-3.0 or later. Modified for ClickKit, 2026. See CREDITS.md and LICENSE.
/// Only finger counts and normalized touch positions are inspected
/// transiently in memory. Nothing is stored, logged, or sent anywhere.
final class TouchMonitor: @unchecked Sendable {
    static let shared = TouchMonitor()

    struct TapContact {
        var id: Int32
        var x: Float
        var y: Float
    }

    /// Per-contact tap state: tracks each finger's origin id so finger reordering
    /// or a swipe cancels the tap, and requires exactly three contacts at peak.
    struct ThreeFingerTapState {
        static let maxDuration: Double = 0.35
        static let maxTravel: Float = 0.06

        var startTime: Double?
        var origins: [TapContact] = []
        var peakCount = 0
        var cancelled = false

        mutating func cancel() {
            cancelled = true
        }

        mutating func reset() {
            startTime = nil
            origins.removeAll(keepingCapacity: true)
            peakCount = 0
            cancelled = false
        }

        mutating func update(contacts: [TapContact], time: Double) -> Bool {
            guard !contacts.isEmpty else {
                defer { reset() }
                guard let start = startTime else { return false }
                return !cancelled && peakCount == 3 && (0...Self.maxDuration).contains(time - start)
            }

            if startTime == nil {
                startTime = time
            }
            if contacts.count > peakCount {
                peakCount = contacts.count
            }
            guard !cancelled else { return false }
            for contact in contacts {
                if let index = origins.firstIndex(where: { $0.id == contact.id }) {
                    let dx = contact.x - origins[index].x
                    let dy = contact.y - origins[index].y
                    if dx * dx + dy * dy > Self.maxTravel * Self.maxTravel {
                        cancelled = true
                    }
                } else {
                    // A replacement finger can keep the peak at three during a swipe.
                    guard origins.count < 3 else {
                        cancelled = true
                        return false
                    }
                    origins.append(contact)
                }
            }
            return false
        }
    }

    private struct DeviceState {
        let kind: TouchDeviceKind
        var rawCount: Int32 = 0
        var activeCount: Int32 = 0
        var tap = ThreeFingerTapState()
    }

    private static let touchingStages: ClosedRange<Int32> = 3...5

    private let lock = NSLock()
    private var devices: [UInt: DeviceState] = [:]
    private var activeDeviceKey: UInt?
    private var latestKind: TouchDeviceKind?
    private var latestRawCount: Int32 = 0
    private var latestActiveCount: Int32 = 0
    private var trackpadTapToClickEnabled = false
    private var threeFingerTapHandler: (() -> Void)?

    private let debugLogging = ProcessInfo.processInfo.environment["CLICKKIT_DEBUG"] == "1"

    // Main-thread state only.
    private var deviceList: CFMutableArray?

    private lazy var frameCallback: MTFrameCallback = { device, touches, numberOfTouches, timestamp, _ in
        TouchMonitor.shared.handleFrame(
            device: device,
            touches: touches,
            numberOfTouches: numberOfTouches,
            timestamp: timestamp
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

    /// Called on the main thread once when a three-finger tap is recognized.
    func setThreeFingerTapHandler(_ handler: @escaping () -> Void) {
        lock.lock()
        threeFingerTapHandler = handler
        lock.unlock()
    }

    /// Cancels an in-progress tap when a physical three-finger click was turned
    /// into a middle click, so lifting the fingers does not also count as a tap.
    func cancelThreeFingerTap() {
        lock.lock()
        if let key = activeDeviceKey, var state = devices[key] {
            state.tap.cancel()
            devices[key] = state
        }
        lock.unlock()
    }

    // MARK: - Touch frames

    /// Mirrors macOS's trackpad "Tap to click" preference. Three-finger tap
    /// is only tracked on trackpads while this is enabled.
    func setTrackpadTapToClickEnabled(_ enabled: Bool) {
        lock.lock()
        trackpadTapToClickEnabled = enabled
        if !enabled {
            for key in devices.keys {
                devices[key]?.tap.reset()
            }
        }
        lock.unlock()
    }

    private func shouldTrackTap(_ config: Config.Snapshot, kind: TouchDeviceKind) -> Bool {
        kind == .trackpad && trackpadTapToClickEnabled && config.middleClickEnabled
    }

    private func isActivePosition(_ position: MTPoint, config: Config.Snapshot) -> Bool {
        let edge = config.edgeMargin
        let upper = 1.0 - edge
        return position.x >= edge && position.x <= upper
            && position.y >= config.palmMargin && position.y <= upper
    }

    /// Counts touches whose center lies inside the active area of the Magic
    /// Mouse: away from the side/front edges and above the palm-rest band at
    /// the rear. Only called for mouse devices; trackpads count natively.
    private func countActiveFingers(
        touches: UnsafeRawPointer?,
        numberOfTouches: Int32,
        config: Config.Snapshot
    ) -> Int32 {
        guard numberOfTouches > 0 else { return 0 }
        guard config.edgeSafeAreaEnabled, let touches else { return numberOfTouches }

        let buffer = touches.assumingMemoryBound(to: MTTouch.self)
        var active: Int32 = 0
        for index in 0..<Int(numberOfTouches) {
            let position = buffer[index].normalizedVector.position
            if isActivePosition(position, config: config) {
                active += 1
            }
        }
        return active
    }

    private func tapContacts(
        touches: UnsafeRawPointer?,
        numberOfTouches: Int32
    ) -> [TapContact] {
        guard let touches, numberOfTouches > 0 else { return [] }
        let buffer = touches.assumingMemoryBound(to: MTTouch.self)
        var contacts: [TapContact] = []
        contacts.reserveCapacity(min(Int(numberOfTouches), 5))
        for index in 0..<Int(numberOfTouches) {
            let touch = buffer[index]
            guard Self.touchingStages.contains(touch.stage) else { continue }
            let position = touch.normalizedVector.position
            contacts.append(TapContact(id: touch.identifier, x: position.x, y: position.y))
        }
        return contacts
    }

    private func handleFrame(
        device: UnsafeRawPointer?,
        touches: UnsafeRawPointer?,
        numberOfTouches: Int32,
        timestamp: Double
    ) {
        guard let device else { return }
        let key = UInt(bitPattern: device)
        let config = Config.shared.snapshot()
        var tapped = false
        var debugMessage: String?
        var tapHandler: (() -> Void)?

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

        if shouldTrackTap(config, kind: state.kind) {
            let contacts = tapContacts(touches: touches, numberOfTouches: numberOfTouches)
            tapped = state.tap.update(contacts: contacts, time: timestamp)
        } else {
            state.tap.reset()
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
        if tapped {
            tapHandler = threeFingerTapHandler
        }
        lock.unlock()

        if let debugMessage, debugLogging {
            log(debugMessage)
        }
        if tapped, let tapHandler {
            if debugLogging {
                log("three-finger tap")
            }
            DispatchQueue.main.async(execute: tapHandler)
        }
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
        lock.unlock()
    }
}
