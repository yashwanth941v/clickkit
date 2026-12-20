import Foundation

/// Polls the Accessibility permission cheaply: every 0.5s until granted, then
/// every 5s so revoking it in System Settings is noticed without a relaunch.
final class AccessibilityMonitor {
    private let onChange: (Bool) -> Void
    private var timer: Timer?
    private var lastKnownTrust: Bool?
    private var hasPrompted = false

    init(onChange: @escaping (Bool) -> Void) {
        self.onChange = onChange
    }

    func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        check()
    }

    private func check() {
        let trusted = SystemPermissions.isAccessibilityTrusted(prompt: !hasPrompted)
        hasPrompted = true

        if trusted != lastKnownTrust {
            lastKnownTrust = trusted
            onChange(trusted)
        }

        timer?.invalidate()
        timer = Timer.scheduledTimer(
            withTimeInterval: trusted ? 5.0 : 0.5,
            repeats: false
        ) { [weak self] _ in
            self?.check()
        }
    }
}
