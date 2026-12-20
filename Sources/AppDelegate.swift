import AppKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = ClickKitModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        model.start()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        // With the icon hidden there is nothing to click, so opening the app
        // again is the way back. Reveal before returning; auto-hide will put
        // it away again after the delay if it is not used.
        model.revealIcon()
        return true
    }
}
