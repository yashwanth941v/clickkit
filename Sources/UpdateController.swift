import AppKit
import CryptoKit
import Observation
import Security

/// A published ClickKit release fetched from GitHub Releases.
struct UpdateRelease: Equatable, Sendable {
    let version: String
    let notes: String
    let pageURL: URL
    let dmgURL: URL
    let checksumURL: URL
}

enum UpdateError: LocalizedError {
    case badResponse
    case httpStatus(Int)
    case invalidRelease(String)
    case missingChecksum
    case checksumMismatch
    case commandFailed(String, Int32, String)
    case invalidBundle(String)
    case signatureInvalid
    case signatureChanged

    var errorDescription: String? {
        switch self {
        case .badResponse:
            return "GitHub returned an unexpected response."
        case .httpStatus(429), .httpStatus(403):
            return "GitHub's update service is temporarily unavailable. Try again later."
        case .httpStatus(let code):
            return "GitHub returned HTTP \(code)."
        case .invalidRelease(let reason):
            return "The latest GitHub release is incomplete: \(reason)"
        case .missingChecksum:
            return "The latest release has no SHA-256 checksum."
        case .checksumMismatch:
            return "The downloaded update failed its checksum check and was not installed."
        case .commandFailed(let tool, let status, let output):
            let detail = output.trimmingCharacters(in: .whitespacesAndNewlines)
            return detail.isEmpty
                ? "\(tool) failed with exit code \(status)."
                : "\(tool) failed: \(detail)"
        case .invalidBundle(let reason):
            return "The downloaded app is not a valid ClickKit update: \(reason)"
        case .signatureInvalid:
            return "The downloaded app's code signature is invalid."
        case .signatureChanged:
            return "The downloaded app is not signed by the same identity as this copy of ClickKit."
        }
    }
}

/// Manual update check and one-click install from GitHub Releases.
///
/// No background network activity: this only runs when the user clicks
/// "Check for Updates…" in the panel.
enum UpdateService {
    static let latestReleaseURL = URL(
        string: "https://api.github.com/repos/yashwanth941v/clickkit/releases/latest"
    )!

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 300
        return URLSession(configuration: configuration)
    }

    static func latestRelease() async throws -> UpdateRelease {
        var request = URLRequest(url: latestReleaseURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("ClickKit/\(currentVersion)", forHTTPHeaderField: "User-Agent")

        let (data, response) = try await makeSession().data(for: request)
        try validate(response)

        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UpdateError.badResponse
        }
        guard let tag = json["tag_name"] as? String, !tag.isEmpty else {
            throw UpdateError.invalidRelease("missing tag_name")
        }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        guard !version.isEmpty else {
            throw UpdateError.invalidRelease("empty version")
        }
        guard let pageString = json["html_url"] as? String, let pageURL = URL(string: pageString) else {
            throw UpdateError.invalidRelease("missing release page")
        }

        let assets = json["assets"] as? [[String: Any]] ?? []
        func assetURL(_ name: String) -> URL? {
            guard let asset = assets.first(where: { $0["name"] as? String == name }),
                  let string = asset["browser_download_url"] as? String else { return nil }
            return URL(string: string)
        }
        guard let dmgURL = assetURL("ClickKit.dmg") else {
            throw UpdateError.invalidRelease("ClickKit.dmg is not attached")
        }
        guard let checksumURL = assetURL("ClickKit.dmg.sha256") else {
            throw UpdateError.missingChecksum
        }

        return UpdateRelease(
            version: version,
            notes: json["body"] as? String ?? "",
            pageURL: pageURL,
            dmgURL: dmgURL,
            checksumURL: checksumURL
        )
    }

    /// Compares dotted numeric versions such as 2.4.0 and 2.3.11.
    static func isVersion(_ candidate: String, newerThan current: String) -> Bool {
        compareVersions(candidate, current) == .orderedDescending
    }

    static func compareVersions(_ lhs: String, _ rhs: String) -> ComparisonResult {
        let left = versionParts(lhs)
        let right = versionParts(rhs)
        let count = max(left.count, right.count)
        for index in 0..<count {
            let a = index < left.count ? left[index] : 0
            let b = index < right.count ? right[index] : 0
            if a != b { return a < b ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }

    private static func versionParts(_ version: String) -> [Int] {
        let trimmed = version.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        return trimmed.split(separator: ".").map { Int($0) ?? 0 }
    }

    /// Downloads, verifies, and swaps in the update. Returns the app URL to open.
    static func install(_ release: UpdateRelease) async throws -> URL {
        let fileManager = FileManager.default
        let work = fileManager.temporaryDirectory
            .appendingPathComponent("ClickKitUpdate-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: work) }

        let session = makeSession()

        // Fetch the published SHA-256 checksum first.
        let (checksumData, checksumResponse) = try await session.data(from: release.checksumURL)
        try validate(checksumResponse)
        let expectedChecksum = try parseChecksum(String(decoding: checksumData, as: UTF8.self))

        // Download the DMG to a temporary file.
        let (downloadedURL, downloadResponse) = try await session.download(from: release.dmgURL)
        try validate(downloadResponse)
        let dmgURL = work.appendingPathComponent("ClickKit.dmg")
        try fileManager.moveItem(at: downloadedURL, to: dmgURL)

        let dmgData = try Data(contentsOf: dmgURL, options: .mappedIfSafe)
        let digest = SHA256.hash(data: dmgData)
        let actualChecksum = digest.map { String(format: "%02x", $0) }.joined()
        guard actualChecksum == expectedChecksum else { throw UpdateError.checksumMismatch }

        // Mount the DMG read-only.
        let mount = work.appendingPathComponent("mount", isDirectory: true)
        try fileManager.createDirectory(at: mount, withIntermediateDirectories: true)
        var mounted = false
        defer {
            if mounted {
                _ = try? run("/usr/bin/hdiutil", ["detach", mount.path, "-quiet"])
            }
        }
        try run("/usr/bin/hdiutil", [
            "attach", "-nobrowse", "-readonly", "-noautoopen",
            "-mountpoint", mount.path, dmgURL.path
        ])
        mounted = true

        let sourceApp = mount.appendingPathComponent("ClickKit.app")
        let sourceExecutable = sourceApp.appendingPathComponent("Contents/MacOS/ClickKit")
        guard fileManager.isExecutableFile(atPath: sourceExecutable.path) else {
            throw UpdateError.invalidBundle("ClickKit.app is missing from the DMG")
        }
        guard let sourceBundle = Bundle(url: sourceApp),
              sourceBundle.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw UpdateError.invalidBundle("bundle identifier does not match")
        }
        guard let sourceVersion = sourceBundle.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String, sourceVersion == release.version else {
            throw UpdateError.invalidBundle("version does not match \(release.version)")
        }

        // Require the update to be signed by the same identity as this copy,
        // so a tampered GitHub release cannot replace ClickKit with other code.
        let currentApp = Bundle.main.bundleURL
        let currentRequirement = try designatedRequirement(of: currentApp)
        let newRequirement = try designatedRequirement(of: sourceApp)
        guard !currentRequirement.isEmpty, currentRequirement == newRequirement else {
            throw UpdateError.signatureChanged
        }
        try verifySignature(of: sourceApp)

        // Stage next to the installed app so the swap stays on one volume.
        let destinationDirectory = currentApp.deletingLastPathComponent()
        let staging = destinationDirectory
            .appendingPathComponent(".ClickKit.app.update-\(UUID().uuidString)")
        defer { try? fileManager.removeItem(at: staging) }
        try run("/usr/bin/ditto", [sourceApp.path, staging.path])
        _ = try? run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staging.path])

        let stagedRequirement = try designatedRequirement(of: staging)
        guard stagedRequirement == currentRequirement else {
            throw UpdateError.signatureChanged
        }
        try verifySignature(of: staging)

        _ = try? run("/usr/bin/hdiutil", ["detach", mount.path, "-quiet"])
        mounted = false

        // Swap the bundle. The old process keeps running from the unlinked
        // copy until we relaunch the new one.
        let backup = destinationDirectory
            .appendingPathComponent(".ClickKit.app.old-\(UUID().uuidString)")
        do {
            try fileManager.moveItem(at: currentApp, to: backup)
        } catch {
            throw UpdateError.invalidBundle(
                "couldn't replace ClickKit at \(currentApp.path): \(error.localizedDescription)"
            )
        }
        do {
            try fileManager.moveItem(at: staging, to: currentApp)
        } catch {
            try? fileManager.moveItem(at: backup, to: currentApp)
            throw UpdateError.invalidBundle(
                "couldn't put the updated ClickKit in place: \(error.localizedDescription)"
            )
        }
        try? fileManager.removeItem(at: backup)
        return currentApp
    }

    /// Waits for this process to exit, then opens the freshly installed app.
    @MainActor
    static func relaunchAndExit(appURL: URL) {
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = """
            while /bin/kill -0 \(pid) 2>/dev/null; do /bin/sleep 0.1; done
            /usr/bin/open -n "$1"
            """
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", script, "clickkit-update", appURL.path]
        helper.standardOutput = FileHandle.nullDevice
        helper.standardError = FileHandle.nullDevice
        do {
            try helper.run()
        } catch {
            log("couldn't launch update relaunch helper: \(error)")
            NSWorkspace.shared.open(appURL)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            exit(0)
        }
    }

    // MARK: - Helpers

    private static func validate(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.badResponse
        }
        guard http.statusCode == 200 else {
            throw UpdateError.httpStatus(http.statusCode)
        }
    }

    private static func parseChecksum(_ text: String) throws -> String {
        let token = text.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
        let lowered = token.lowercased()
        guard lowered.count == 64, lowered.allSatisfy(\.isHexDigit) else {
            throw UpdateError.missingChecksum
        }
        return lowered
    }

    private static func designatedRequirement(of appURL: URL) throws -> String {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(appURL as CFURL, SecCSFlags(), &staticCode) == errSecSuccess,
              let staticCode else {
            throw UpdateError.signatureInvalid
        }
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(staticCode, SecCSFlags(), &requirement) == errSecSuccess,
              let requirement else {
            throw UpdateError.signatureInvalid
        }
        var string: CFString?
        guard SecRequirementCopyString(requirement, SecCSFlags(), &string) == errSecSuccess,
              let string else {
            throw UpdateError.signatureInvalid
        }
        return string as String
    }

    private static func verifySignature(of appURL: URL) throws {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(appURL as CFURL, SecCSFlags(), &staticCode) == errSecSuccess,
              let staticCode else {
            throw UpdateError.signatureInvalid
        }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode)
        guard SecStaticCodeCheckValidity(staticCode, flags, nil) == errSecSuccess else {
            throw UpdateError.signatureInvalid
        }
    }

    @discardableResult
    private static func run(_ tool: String, _ arguments: [String]) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        let outputPipe = Pipe()
        let errorPipe = Pipe()
        process.standardOutput = outputPipe
        process.standardError = errorPipe
        do {
            try process.run()
        } catch {
            throw UpdateError.commandFailed(tool, -1, error.localizedDescription)
        }
        process.waitUntilExit()
        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        guard process.terminationStatus == 0 else {
            let combined = String(decoding: outputData, as: UTF8.self)
                + String(decoding: errorData, as: UTF8.self)
            throw UpdateError.commandFailed(tool, process.terminationStatus, combined)
        }
        return String(decoding: outputData, as: UTF8.self)
    }
}

/// Drives the manual "Check for Updates…" UI. Main-actor only.
@MainActor
@Observable
final class UpdateController {
    enum Phase: Equatable {
        case idle
        case checking
        case installing(String)
    }

    private(set) var phase: Phase = .idle

    var isBusy: Bool {
        phase != .idle
    }

    var buttonTitle: String {
        switch phase {
        case .idle:
            return "Check for Updates…"
        case .checking:
            return "Checking…"
        case .installing:
            return "Updating…"
        }
    }

    func checkForUpdates() {
        guard phase == .idle else { return }
        phase = .checking
        Task { [weak self] in
            do {
                let release = try await UpdateService.latestRelease()
                guard let self else { return }
                self.phase = .idle
                let current = UpdateService.currentVersion
                if UpdateService.isVersion(release.version, newerThan: current) {
                    self.presentAvailable(release, current: current)
                } else {
                    self.presentAlert(
                        title: "ClickKit is up to date",
                        message: "You're running ClickKit \(current)."
                    )
                }
            } catch {
                guard let self else { return }
                self.phase = .idle
                log("update check failed: \(error.localizedDescription)")
                self.presentAlert(
                    title: "Couldn't check for updates",
                    message: "\(error.localizedDescription)\n\nYou can download the latest version from GitHub Releases.",
                    openReleasesOnOpen: true
                )
            }
        }
    }

    private func presentAvailable(_ release: UpdateRelease, current: String) {
        let alert = NSAlert()
        alert.messageText = "ClickKit \(release.version) is available"
        var details = "You're running ClickKit \(current)."
        let notes = release.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        if !notes.isEmpty {
            let summary = notes.count > 1200 ? String(notes.prefix(1200)) + "…" : notes
            details += "\n\n\(summary)"
        }
        details += "\n\nClickKit will download the update from GitHub, verify it, replace the app, and reopen. Your settings and Accessibility permission stay in place."
        alert.informativeText = details
        alert.addButton(withTitle: "Install Update")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "View Release")
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            install(release)
        } else if response == .alertThirdButtonReturn {
            NSWorkspace.shared.open(release.pageURL)
        }
    }

    private func presentAlert(title: String, message: String, openReleasesOnOpen: Bool = false) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        if openReleasesOnOpen {
            alert.addButton(withTitle: "Open GitHub Releases")
            alert.addButton(withTitle: "OK")
        } else {
            alert.addButton(withTitle: "OK")
        }
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        if openReleasesOnOpen, response == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "https://github.com/yashwanth941v/clickkit/releases")!)
        }
    }

    private func install(_ release: UpdateRelease) {
        guard phase == .idle else { return }
        phase = .installing(release.version)
        let hud = UpdateHUD(title: "Updating to ClickKit \(release.version)…")
        hud.show()
        Task { [weak self] in
            do {
                let appURL = try await UpdateService.install(release)
                hud.close()
                UpdateService.relaunchAndExit(appURL: appURL)
            } catch {
                hud.close()
                guard let self else { return }
                self.phase = .idle
                log("update install failed: \(error.localizedDescription)")
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Couldn't install the update"
                alert.informativeText = "\(error.localizedDescription)\n\nYou can update manually by downloading ClickKit.dmg from GitHub Releases."
                alert.addButton(withTitle: "Open GitHub Releases")
                alert.addButton(withTitle: "OK")
                NSApp.activate(ignoringOtherApps: true)
                if alert.runModal() == .alertFirstButtonReturn {
                    NSWorkspace.shared.open(release.pageURL)
                }
            }
        }
    }
}

/// Small floating spinner shown while the update downloads and swaps in.
@MainActor
private final class UpdateHUD {
    private let panel: NSPanel

    init(title: String) {
        let size = NSSize(width: 320, height: 64)
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.contentView?.wantsLayer = true

        let spinner = NSProgressIndicator(frame: NSRect(x: 20, y: 23, width: 18, height: 18))
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.startAnimation(nil)

        let label = NSTextField(labelWithString: title)
        label.frame = NSRect(x: 48, y: 21, width: 252, height: 22)
        label.font = .systemFont(ofSize: 13, weight: .medium)
        label.lineBreakMode = .byTruncatingTail

        panel.contentView?.addSubview(spinner)
        panel.contentView?.addSubview(label)
        panel.center()
        self.panel = panel
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func close() {
        panel.orderOut(nil)
    }
}
