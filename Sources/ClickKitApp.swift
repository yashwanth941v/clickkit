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

    /// Cursor arrows read slightly low and left-heavy in menu bar slots because
    /// of the symbol's asymmetric tip/tail, so nudge the glyph up and add a
    /// little left padding to optically center it with neighboring icons.
    private static let opticalOffset: CGFloat = 0.5
    private static let leftPadding: CGFloat = 1.0

    private static func icon(dimmed: Bool) -> NSImage {
        let symbol = NSImage(systemSymbolName: "cursorarrow", accessibilityDescription: "ClickKit")
            ?? NSImage()
        let config = NSImage.SymbolConfiguration(pointSize: 15, weight: .regular)
        let sized = symbol.withSymbolConfiguration(config) ?? symbol
        let glyphSize = sized.size
        let size = NSSize(width: glyphSize.width + leftPadding, height: glyphSize.height)
        let image = NSImage(size: size, flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            // Draw the symbol as a mask, then fill it with solid white so the
            // icon stays white in dark, light, and highlighted menu bar states.
            let drawRect = NSRect(
                x: leftPadding,
                y: opticalOffset,
                width: glyphSize.width,
                height: glyphSize.height
            )
            sized.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
            context.setBlendMode(.sourceIn)
            let alpha: CGFloat = dimmed ? 0.45 : 1.0
            context.setFillColor(NSColor(srgbRed: 1, green: 1, blue: 1, alpha: alpha).cgColor)
            context.fill(rect)
            return true
        }
        image.isTemplate = false
        return image
    }
}
