import AppKit
import ApplicationServices

enum SystemPermissions {
    static func isAccessibilityTrusted(prompt: Bool) -> Bool {
        let promptKey = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([promptKey: prompt] as CFDictionary)
    }

    /// System "Tap to click" setting for the trackpad, read the same way
    /// MiddleClick does. Used as the default for our Tap to Click toggle.
    static func isSystemTapToClickEnabled() -> Bool {
        CFPreferencesGetAppBooleanValue(
            "Clicking" as CFString,
            "com.apple.driver.AppleBluetoothMultitouch.trackpad" as CFString,
            nil
        )
    }

    static func openAccessibilitySettings() {
        guard let url = URL(
            string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
        ) else { return }
        NSWorkspace.shared.open(url)
    }
}
