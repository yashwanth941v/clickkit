import Foundation
import CoreGraphics

/// Intercepts left clicks made with two fingers resting on the mouse surface
/// and rewrites them, in place, into right clicks before any app sees them.
///
/// There is no polling and no synthetic click: the original mouse-down event
/// is changed from left to right inside the event tap callback, so the click
/// arrives at the frontmost app with the same timing as a normal click.
final class RightClickTap {
    private let touchMonitor: TouchMonitor
    private let debugLogging = ProcessInfo.processInfo.environment["TFRC_DEBUG"] == "1"

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// Whether the in-flight left click was converted. Only touched from the
    /// tap callback, which runs on the main run loop.
    private var convertingClick = false

    /// Set from the menu (main thread).
    var isPaused = false

    private(set) var isRunning = false

    private static let eventMask: CGEventMask = {
        var mask: CGEventMask = 0
        for type in [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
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
                let controller = Unmanaged<RightClickTap>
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
        convertingClick = false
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
        convertingClick = false
        isRunning = false

        if debugLogging {
            log("event tap stopped")
        }
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent> {
        // macOS disables a tap if it ever thinks the callback stalled. Revive
        // it immediately so the gesture does not silently stop working.
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            convertingClick = false
            if let eventTap {
                CGEvent.tapEnable(tap: eventTap, enable: true)
            }
            if debugLogging {
                log("event tap was disabled by the system, re-enabled")
            }
            return Unmanaged.passUnretained(event)
        }

        let passThrough = Unmanaged.passUnretained(event)
        guard !isPaused else { return passThrough }

        switch type {
        case .leftMouseDown:
            let shouldConvert = touchMonitor.isTwoFingersDown
            convertingClick = shouldConvert
            if shouldConvert {
                rewrite(event, to: .rightMouseDown)
                if debugLogging {
                    log("converted left click -> right click")
                }
            }

        case .leftMouseDragged:
            if convertingClick {
                rewrite(event, to: .rightMouseDragged)
            }

        case .leftMouseUp:
            if convertingClick {
                convertingClick = false
                rewrite(event, to: .rightMouseUp)
            }

        default:
            break
        }

        return passThrough
    }

    /// Rewrites a single-finger left click event in place into the equivalent
    /// right-button event. MiddleClick uses the same technique for middle click.
    private func rewrite(_ event: CGEvent, to type: CGEventType) {
        event.type = type
        event.setIntegerValueField(
            .mouseEventButtonNumber,
            value: Int64(CGMouseButton.right.rawValue)
        )
    }
}
