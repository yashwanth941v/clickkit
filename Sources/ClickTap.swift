import Foundation
import CoreGraphics

/// Rewrites mouse clicks in place before any app sees them:
/// - two fingers down + click -> right click
/// - three fingers down + click -> middle click
///
/// The middle-click technique is adapted from MiddleClick
/// (https://github.com/artginzburg/MiddleClick), created by Clément Beffa,
/// maintained by Arthur Ginzburg and contributors, GPL-3.0.
/// Modified for ClickKit, 2026. See CREDITS.md and LICENSE.
///
/// There is no polling and no synthetic click: the original mouse-down event
/// is changed from left/right to the target button inside the event tap
/// callback, so the click arrives with the same timing as a normal click.
final class ClickTap {
    private enum Conversion {
        case right
        case middle
    }

    private enum Phase {
        case down
        case dragged
        case up
    }

    private let touchMonitor: TouchMonitor
    private let debugLogging = ProcessInfo.processInfo.environment["CLICKKIT_DEBUG"] == "1"

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// In-flight converted click. Only touched from the tap callback, which
    /// runs on the main run loop.
    private var conversions: [CGMouseButton: Conversion] = [:]

    private(set) var isRunning = false

    private static let eventMask: CGEventMask = {
        let types: [CGEventType] = [
            .leftMouseDown, .leftMouseDragged, .leftMouseUp,
            .rightMouseDown, .rightMouseDragged, .rightMouseUp,
        ]
        var mask: CGEventMask = 0
        for type in types {
            mask |= CGEventMask(1) << CGEventMask(type.rawValue)
        }
        return mask
    }()

    init(touchMonitor: TouchMonitor) {
        self.touchMonitor = touchMonitor
    }

    /// Must be called on the main thread.
    @discardableResult
    func start() -> Bool {
        dispatchPrecondition(condition: .onQueue(.main))

        if eventTap != nil {
            return true
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cghidEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.eventMask,
            callback: { _, type, event, userInfo in
                guard let userInfo else {
                    return Unmanaged.passUnretained(event)
                }
                let controller = Unmanaged<ClickTap>
                    .fromOpaque(userInfo)
                    .takeUnretainedValue()
                return controller.handle(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            log("Could not create event tap (Accessibility permission missing?)")
            return false
        }

        guard let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0) else {
            CFMachPortInvalidate(tap)
            log("Could not create run loop source for event tap")
            return false
        }

        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        eventTap = tap
        runLoopSource = source
        conversions.removeAll()
        isRunning = true

        if debugLogging {
            log("event tap started")
        }
        return true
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
        conversions.removeAll()
        isRunning = false

        if debugLogging {
            log("event tap stopped")
        }
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent> {
        // macOS disables a tap if it ever thinks the callback stalled. Revive
        // it immediately so the gestures do not silently stop working.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            conversions.removeAll()
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            if debugLogging {
                log("event tap was disabled by the system, re-enabled")
            }
            return Unmanaged.passUnretained(event)
        }

        let passThrough = Unmanaged.passUnretained(event)
        let config = Config.shared.snapshot()

        // An overlapping click on the other button must not consume this release.
        let sourceButton: CGMouseButton = (type == .leftMouseDown || type == .leftMouseDragged || type == .leftMouseUp) ? .left : .right
        switch type {
        case .leftMouseDown, .rightMouseDown:
            conversions[sourceButton] = nil

            let touchState = touchMonitor.currentTouchState()
            let activeFingers = touchState.activeFingerCount
            let rawFingers = touchState.rawFingerCount

            if rawFingers == 3, config.middleClickEnabled {
                // Three-finger click -> middle click everywhere. Check the raw
                // count first so edge/palm filtering can never turn a
                // three-finger click into a right click.
                conversions[sourceButton] = .middle
                touchMonitor.cancelThreeFingerTap()
                rewrite(event, as: .middle, phase: .down)
                if debugLogging {
                    let source = type == .leftMouseDown ? "left" : "right"
                    log("converted \(source) click -> middle click")
                }
            } else if touchState.kind == .mouse, activeFingers == 2, config.rightClickEnabled {
                // Two-finger click -> right click (Magic Mouse only; trackpads
                // keep macOS's native secondary-click behavior). The edge/palm
                // filter applies only here, so a resting edge finger cannot
                // fake a second finger and cause an accidental right click.
                // If macOS already delivered a right click, let it pass as is.
                if type == .leftMouseDown {
                    conversions[sourceButton] = .right
                    rewrite(event, as: .right, phase: .down)
                    if debugLogging {
                        log("converted left click -> right click")
                    }
                }
            }

        case .leftMouseDragged, .rightMouseDragged:
            if let conversion = conversions[sourceButton] {
                rewrite(event, as: conversion, phase: .dragged)
            }

        case .leftMouseUp, .rightMouseUp:
            if let conversion = conversions.removeValue(forKey: sourceButton) {
                rewrite(event, as: conversion, phase: .up)
            }

        default:
            break
        }

        return passThrough
    }

    /// Rewrites a mouse event in place into the equivalent right-button or
    /// middle-button event. MiddleClick uses the same technique for middle click.
    private func rewrite(_ event: CGEvent, as target: Conversion, phase: Phase) {
        let type: CGEventType
        let button: Int64

        switch (target, phase) {
        case (.right, .down):
            type = .rightMouseDown
            button = Int64(CGMouseButton.right.rawValue)
        case (.right, .dragged):
            type = .rightMouseDragged
            button = Int64(CGMouseButton.right.rawValue)
        case (.right, .up):
            type = .rightMouseUp
            button = Int64(CGMouseButton.right.rawValue)
        case (.middle, .down):
            type = .otherMouseDown
            button = Int64(CGMouseButton.center.rawValue)
        case (.middle, .dragged):
            type = .otherMouseDragged
            button = Int64(CGMouseButton.center.rawValue)
        case (.middle, .up):
            type = .otherMouseUp
            button = Int64(CGMouseButton.center.rawValue)
        }

        event.type = type
        event.setIntegerValueField(.mouseEventButtonNumber, value: button)
    }
}
