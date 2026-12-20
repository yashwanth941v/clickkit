import SwiftUI
import AppKit

@main
struct ClickKitApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        // The controller owns icon visibility. Reading it here makes the scene
        // re-evaluate when it changes; inserting/removing the real status item
        // leaves no gap in the menu bar.
        MenuBarExtra(isInserted: iconInserted(delegate.model.isIconVisible)) {
            ClickKitPanel(model: delegate.model)
        } label: {
            MenuBarLabel(dimmed: delegate.model.iconDimmed)
        }
        .menuBarExtraStyle(.window)
    }

    private func iconInserted(_ visible: Bool) -> Binding<Bool> {
        Binding(get: { visible }, set: { _ in })
    }
}

/// Template SF Symbol image, dimmed through its alpha channel so the menu bar
/// can supply the foreground color in light, dark, and highlighted states.
struct MenuBarLabel: View {
    let dimmed: Bool

    var body: some View {
        Image(nsImage: dimmed ? Self.dimmedIcon : Self.normalIcon)
            .accessibilityLabel("ClickKit")
    }

    private static let normalIcon = icon(dimmed: false)
    private static let dimmedIcon = icon(dimmed: true)

    private static func icon(dimmed: Bool) -> NSImage {
        let symbol = NSImage(systemSymbolName: "computermouse.fill", accessibilityDescription: "ClickKit")
            ?? NSImage(systemSymbolName: "computermouse", accessibilityDescription: "ClickKit")
            ?? NSImage()
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        let sized = symbol.withSymbolConfiguration(config) ?? symbol
        let size = sized.size
        let image = NSImage(size: size, flipped: false) { rect in
            sized.draw(in: rect, from: .zero, operation: .sourceOver, fraction: dimmed ? 0.45 : 1.0)
            return true
        }
        image.isTemplate = true
        return image
    }
}
