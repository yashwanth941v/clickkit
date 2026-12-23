import AppKit
import Foundation

/// macOS settings that overlap with ClickKit's gestures.
enum Conflict: String, CaseIterable {
    case threeFingerDrag
    case threeFingerTapLookUp
    case magicMouseSecondaryClick

    var title: String {
        switch self {
        case .threeFingerDrag:
            return "Three-finger drag is on"
        case .threeFingerTapLookUp:
            return "Look up & data detectors is on"
        case .magicMouseSecondaryClick:
            return "Magic Mouse secondary click is on"
        }
    }

    var detail: String {
        switch self {
        case .threeFingerDrag:
            return "Turn off Three-finger drag in System Settings > Accessibility > Pointer Control > Trackpad Options, or turn off Three-finger middle click in ClickKit."
        case .threeFingerTapLookUp:
            return "Set Look up & data detectors to Tap with one finger or Off in System Settings > Trackpad > More Gestures, or turn off Tap to click there."
        case .magicMouseSecondaryClick:
            return "Turn off Secondary click in System Settings > Mouse, or turn off Two-finger right click in ClickKit."
        }
    }

    /// Opens the closest System Settings pane for this conflict.
    var settingsURL: URL? {
        switch self {
        case .threeFingerDrag:
            return URL(string: "x-apple.systempreferences:com.apple.Accessibility-Settings.extension")
        case .threeFingerTapLookUp:
            return URL(string: "x-apple.systempreferences:com.apple.Trackpad-Settings.extension")
        case .magicMouseSecondaryClick:
            return URL(string: "x-apple.systempreferences:com.apple.Mouse-Settings.extension")
        }
    }
}

struct ConflictReport {
    let conflicts: [Conflict]

    var isEmpty: Bool { conflicts.isEmpty }
    var signature: String {
        conflicts.map(\.rawValue).sorted().joined(separator: ",")
    }
}

/// Reads the relevant macOS preferences (never writes them) and reports only
/// conflicts for features that are currently enabled in ClickKit.
enum ConflictDetector {
    private static let trackpadDomains = [
        "com.apple.driver.AppleBluetoothMultitouch.trackpad",
        "com.apple.AppleMultitouchTrackpad",
    ]
    private static let mouseDomains = [
        "com.apple.AppleMultitouchMouse",
        "com.apple.driver.AppleBluetoothMultitouch.mouse",
    ]

    static func currentReport(
        config: Config.Snapshot,
        threeFingerTapEnabled: Bool
    ) -> ConflictReport {
        var conflicts: [Conflict] = []

        let usesThreeFingerTap = config.middleClickEnabled && threeFingerTapEnabled

        if config.middleClickEnabled,
           boolPreference("TrackpadThreeFingerDrag", domains: trackpadDomains) {
            conflicts.append(.threeFingerDrag)
        }
        if usesThreeFingerTap,
           boolPreference("TrackpadThreeFingerTapGesture", domains: trackpadDomains) {
            conflicts.append(.threeFingerTapLookUp)
        }

        if config.rightClickEnabled, magicMouseSecondaryClickEnabled() {
            conflicts.append(.magicMouseSecondaryClick)
        }

        return ConflictReport(conflicts: conflicts)
    }

    private static func boolPreference(_ key: String, domains: [String]) -> Bool {
        for domain in domains {
            guard let value = CFPreferencesCopyAppValue(key as CFString, domain as CFString) else {
                continue
            }
            if let number = value as? NSNumber, number.boolValue {
                return true
            }
        }
        return false
    }

    private static func magicMouseSecondaryClickEnabled() -> Bool {
        for domain in mouseDomains {
            guard let value = CFPreferencesCopyAppValue("MouseButtonMode" as CFString, domain as CFString) else {
                continue
            }
            if let mode = value as? String, mode != "OneButton" {
                return true
            }
        }
        return false
    }
}
