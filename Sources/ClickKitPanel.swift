import SwiftUI
import AppKit

/// Menu bar panel shown by MenuBarExtra(.window). The system supplies the
/// native Liquid Glass window material; inside, the panel sticks to SF Symbols,
/// regular controls, and hairline dividers instead of layering more material.
struct ClickKitPanel: View {
    @Bindable var model: ClickKitModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Divider()

            if !model.isAccessibilityGranted {
                permissionSection
                Divider()
            } else {
                if !model.conflicts.isEmpty {
                    conflictSection
                    Divider()
                }
                gesturesSection
                Divider()
                dockAndFinderSection
                Divider()
            }

            optionsSection
            Divider()
            footer
        }
        .frame(width: 320)
        .onAppear { model.panelOpened() }
        .onDisappear { model.panelClosed() }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Image(systemName: "cursorarrow")
                .font(.system(size: 24))
                .foregroundStyle(model.iconDimmed ? Color.secondary : Color.accentColor)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 30)

            VStack(alignment: .leading, spacing: 2) {
                Text("ClickKit")
                    .font(.headline)
                Text(model.statusSubhead)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Callouts

    private var permissionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "lock.open.fill")
                    .font(.system(size: 18))
                    .foregroundStyle(.orange)
                    .symbolRenderingMode(.hierarchical)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Allow Accessibility access")
                        .font(.callout.weight(.medium))
                    Text("ClickKit needs it to turn your clicks into right and middle clicks.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Button("Open System Settings…") {
                model.openAccessibilitySettings()
            }
            .buttonBorderShape(.capsule)
            .padding(.leading, 34)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var conflictSection: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 18))
                .foregroundStyle(.orange)
                .symbolRenderingMode(.hierarchical)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 3) {
                Text("Conflicting settings")
                    .font(.callout.weight(.medium))
                Text(model.conflictSummary)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("Review…") {
                model.showConflicts()
            }
            .buttonBorderShape(.capsule)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - Controls

    private var gesturesSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle("Two-finger right click", isOn: $model.rightClickEnabled)
            Toggle("Three-finger middle click", isOn: $model.middleClickEnabled)
            Toggle("Three-finger tap", isOn: $model.threeFingerTapEnabled)
                .disabled(!model.middleClickEnabled)

            Text("Two-finger right click and edge protection apply to Magic Mouse. Trackpad clicks stay native.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .toggleStyle(.checkbox)
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var dockAndFinderSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            Toggle("Quit apps from the Dock", isOn: $model.dockQuitEnabled)
            Toggle("Force quit with Option", isOn: $model.dockForceQuitEnabled)
                .disabled(!model.dockQuitEnabled)
            Toggle("Close Finder windows on middle click", isOn: $model.closeFinderWindowsOnMiddleClick)

            Text(dockCaption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 2)
        }
        .toggleStyle(.checkbox)
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var dockCaption: String {
        let tap = model.middleClickEnabled && model.threeFingerTapEnabled ? " or three-finger tap" : ""
        return "Middle-click\(tap) a Dock icon to quit; hold Option to force quit. Middle-clicking a Finder window or the Finder Dock icon closes all Finder windows."
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            if model.isAccessibilityGranted {
                Toggle("Ignore Magic Mouse edge fingers", isOn: $model.edgeSafeAreaEnabled)
            }
            Toggle("Auto-hide menu bar icon", isOn: $model.autoHideMenuBarIcon)
            Toggle("Launch at login", isOn: Binding(
                get: { model.launchAtLogin },
                set: { model.setLaunchAtLogin($0) }
            ))
        }
        .toggleStyle(.checkbox)
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    // MARK: - Footer

    private var footer: some View {
        Button {
            NSApplication.shared.terminate(nil)
        } label: {
            Text("Quit ClickKit")
                .frame(maxWidth: .infinity)
        }
        .buttonBorderShape(.capsule)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
