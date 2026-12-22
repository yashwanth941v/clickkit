import Foundation

/// Reads macOS's trackpad preferences without modifying them. Three-finger
/// tap to middle click follows the system's "Tap to click" switch, so the
/// gesture is active only when the user already uses tap gestures on the
/// trackpad. Magic Mouse taps are never handled.
enum SystemTrackpadPreferences {
    private static let trackpadDomains = [
        "com.apple.AppleMultitouchTrackpad",
        "com.apple.driver.AppleBluetoothMultitouch.trackpad",
    ]

    static var tapToClickEnabled: Bool {
        for domain in trackpadDomains {
            guard let value = CFPreferencesCopyAppValue("Clicking" as CFString, domain as CFString) else {
                continue
            }
            if let number = value as? NSNumber, number.boolValue {
                return true
            }
        }
        return false
    }
}

/// Polls the system "Tap to click" preference so changing it in System
/// Settings takes effect without relaunching ClickKit.
final class TrackpadTapMonitor {
    private let onChange: (Bool) -> Void
    private var timer: Timer?
    private var lastKnown: Bool?

    init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
    }

    func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.refresh()
        }
    }

    func refresh() {
        let enabled = SystemTrackpadPreferences.tapToClickEnabled
        guard enabled != lastKnown else { return }
        lastKnown = enabled
        onChange(enabled)
    }
}
