import CoreGraphics
import Foundation

@main
struct Regression {
    static func rejects<T>(_ operation: () throws -> T) {
        do {
            _ = try operation()
            fatalError("Unexpected success")
        } catch {}
    }

    static func main() throws {
        let base = "https://github.com/yashwanth941v/clickkit/releases"
        func release(_ tag: String, host: String = "github.com") throws -> UpdateRelease {
            let json: [String: Any] = [
                "tag_name": tag, "html_url": "\(base)/tag/\(tag)",
                "assets": ["ClickKit.dmg", "ClickKit.dmg.sha256"].map { name in
                    ["name": name, "browser_download_url":
                        "\(base)/download/\(tag)/\(name)".replacingOccurrences(of: "github.com", with: host)]
                }
            ]
            return try UpdateService.parseRelease(JSONSerialization.data(withJSONObject: json))
        }
        let latest = try release("v2.10.0")
        precondition(UpdateService.isVersion(latest.version, newerThan: "2.9.9"))
        precondition(!UpdateService.isVersion("2.4.3", newerThan: "2.4.3"))
        precondition(!UpdateService.isVersion("2.4.2", newerThan: "2.4.3"))
        for bad in ["v2..4", "v2.4.5-beta", "v-1.2.3", "v01.2.3", "v2.4", "v"] {
            rejects { try release(bad) }
        }
        rejects { try release("v2.4.4", host: "example.invalid") }
        let hash = String(repeating: "a", count: 64)
        let parsed = try UpdateService.parseChecksum(hash.uppercased() + "  ClickKit.dmg\n")
        precondition(parsed == hash)
        rejects { try UpdateService.parseChecksum(hash + "1") }
        rejects { try UpdateService.parseChecksum(String(repeating: "g", count: 64)) }

        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: dir) }
        let old = dir.appendingPathComponent("old.app")
        let new = dir.appendingPathComponent("new.app")
        try fm.createDirectory(at: old, withIntermediateDirectories: false)
        rejects { try UpdateService.swap(old, new) }
        precondition(fm.fileExists(atPath: old.path))
        try fm.createDirectory(at: new, withIntermediateDirectories: false)
        try Data().write(to: new.appendingPathComponent("marker"))
        try UpdateService.swap(old, new)
        precondition(fm.fileExists(atPath: old.appendingPathComponent("marker").path))
        precondition(fm.fileExists(atPath: new.path))

        var settings = Config.shared.snapshot()
        settings.dockQuitEnabled = true
        settings.dockForceQuitEnabled = true
        precondition(DockQuitPolicy.action(for: [], config: settings) == .quit)
        precondition(DockQuitPolicy.action(for: .maskAlternate, config: settings) == .forceQuit)
        for extra: CGEventFlags in [.maskCommand, .maskShift, .maskControl] {
            precondition(DockQuitPolicy.action(for: [.maskAlternate, extra], config: settings) == nil)
        }
        settings.dockForceQuitEnabled = false
        precondition(DockQuitPolicy.action(for: .maskAlternate, config: settings) == nil)

        var tap = TouchMonitor.ThreeFingerTapState()
        func frame(_ ids: [Int32], _ time: Double, x: Float = 0.5) -> Bool {
            tap.update(contacts: ids.map { .init(id: $0, x: x, y: 0.5) }, time: time)
        }
        precondition(!frame([1,2,3], 0) && frame([], 0.1))
        precondition(!frame([1,2,3], 1) && !frame([1,2,4], 1.1) && !frame([], 1.2))
        precondition(!frame([1,2,3], 2) && !frame([], 2.5))
        precondition(!frame([1,2,3], 3) && !frame([1,2,3], 3.1, x: 0.7) && !frame([], 3.2))
        precondition(!frame([1,2,3], 4))
        tap.cancel()
        precondition(!frame([], 4.1))
        print("Release, checksum, atomic swap, Dock and tap checks passed.")

        if CommandLine.arguments.contains("--signed") {
            let app = URL(fileURLWithPath: "build/ClickKit.app")
            let dmg = URL(fileURLWithPath: "dist/ClickKit.dmg")
            let signer = try UpdateService.signingCertificate(of: app)
            let requirement = try UpdateService.designatedRequirement(of: app)
            try UpdateService.verifySignature(of: dmg, signer: signer)
            try UpdateService.verifySignature(of: app, signer: signer, requirement: requirement)
            rejects { try UpdateService.verifySignature(of: dmg, signer: Data()) }
            let copy = dir.appendingPathComponent("modified.app")
            try fm.copyItem(at: app, to: copy)
            try Data().write(to: copy.appendingPathComponent("Contents/Resources/LICENSE"))
            rejects { try UpdateService.verifySignature(of: copy, signer: signer, requirement: requirement) }
            print("Signed app and image accepted. Mismatched signer and modified bundle rejected.")
        }
    }
}
