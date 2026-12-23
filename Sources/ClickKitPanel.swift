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
                dockSection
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
                .foregroundStyle(Color.primary.opacity(model.iconDimmed ? 0.45 : 1.0))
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
                    Text("ClickKit uses Accessibility access to rewrite clicks.")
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

    private func sectionTitle(_ title: String) -> some View {
        Text(title)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
    }

    private var gesturesSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("Mouse & Trackpad")
            Toggle("Two-finger right click (Magic Mouse)", isOn: $model.rightClickEnabled)
            Toggle("Three-finger middle click", isOn: $model.middleClickEnabled)
            Text("Trackpad three-finger tap = middle click follows macOS Tap to click.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 20)
            Toggle("Ignore Magic Mouse edge and palm fingers", isOn: $model.edgeSafeAreaEnabled)
        }
        .toggleStyle(.checkbox)
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var dockSection: some View {
        VStack(alignment: .leading, spacing: 9) {
            sectionTitle("Dock")
            Toggle("Middle-click Dock icon to quit", isOn: $model.dockQuitEnabled)
            Toggle("Hold Option to force quit", isOn: $model.dockForceQuitEnabled)
                .disabled(!model.dockQuitEnabled)
            Toggle("Middle-click Finder Dock icon to close all windows", isOn: $model.closeFinderWindowsOnMiddleClick)
        }
        .toggleStyle(.checkbox)
        .font(.callout)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private var optionsSection: some View {
        VStack(alignment: .leading, spacing: 9) {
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
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                Button(model.updateButtonTitle) {
                    model.checkForUpdates()
                }
                .buttonBorderShape(.capsule)
                .disabled(model.isUpdating)

                Spacer(minLength: 0)

                Text("v\(model.appVersion)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Button {
                NSApplication.shared.terminate(nil)
            } label: {
                Text("Quit ClickKit")
                    .frame(maxWidth: .infinity)
            }
            .buttonBorderShape(.capsule)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }
}
