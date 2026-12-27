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
    case commandFailed(String, Int32)
    case invalidBundle(String)
    case signatureInvalid
    case signatureChanged

    var errorDescription: String? {
        switch self {
        case .badResponse:
            return "GitHub sent an unexpected response."
        case .httpStatus(429), .httpStatus(403):
            return "GitHub is busy right now. Try again later."
        case .httpStatus(let code):
            return "GitHub returned an error (HTTP \(code))."
        case .invalidRelease(let reason):
            return "The latest release is incomplete: \(reason)"
        case .missingChecksum:
            return "The latest release is missing its checksum."
        case .checksumMismatch:
            return "Its checksum didn't match, so it wasn't installed."
        case .commandFailed(let tool, let status):
            return "\((tool as NSString).lastPathComponent) failed (exit code \(status))."
        case .invalidBundle(let reason):
            return "It isn't a valid ClickKit app: \(reason)"
        case .signatureInvalid:
            return "It isn't properly signed."
        case .signatureChanged:
            return "It's signed with a different certificate than this copy of ClickKit."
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

        return try parseRelease(data)
    }

    static func parseRelease(_ data: Data) throws -> UpdateRelease {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UpdateError.badResponse
        }
        guard let tag = json["tag_name"] as? String, !tag.isEmpty else {
            throw UpdateError.invalidRelease("missing version tag")
        }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ part in
            guard let value = Int(part), value >= 0 else { return false }
            return String(value) == part
        }), json["draft"] as? Bool != true, json["prerelease"] as? Bool != true else {
            throw UpdateError.invalidRelease("expected a stable X.Y.Z version")
        }
        let base = "https://github.com/yashwanth941v/clickkit/releases"
        guard let pageURL = URL(string: "\(base)/tag/\(tag)"),
              json["html_url"] as? String == pageURL.absoluteString else {
            throw UpdateError.invalidRelease("unexpected release link")
        }

        let assets = json["assets"] as? [[String: Any]] ?? []
        func assetURL(_ name: String) -> URL? {
            guard let asset = assets.first(where: { $0["name"] as? String == name }),
                  let string = asset["browser_download_url"] as? String,
                  string == "\(base)/download/\(tag)/\(name)" else { return nil }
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
        guard isVersion(release.version, newerThan: currentVersion) else {
            throw UpdateError.invalidRelease("expected a newer version")
        }
        let currentApp = Bundle.main.bundleURL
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

        // Both download assets come from the same account. Authenticate
        // the image independently before asking macOS to mount it.
        let signer = try signingCertificate(of: currentApp)
        try verifySignature(of: dmgURL, signer: signer)

        // Mount the DMG read-only.
        let mount = work.appendingPathComponent("mount", isDirectory: true)
        try fileManager.createDirectory(at: mount, withIntermediateDirectories: true)
        var mounted = false
        defer {
            if mounted {
                try? run("/usr/bin/hdiutil", ["detach", mount.path, "-quiet"])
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
            throw UpdateError.invalidBundle("ClickKit.app is missing")
        }
        guard let sourceBundle = Bundle(url: sourceApp),
              sourceBundle.bundleIdentifier == Bundle.main.bundleIdentifier else {
            throw UpdateError.invalidBundle("bundle ID doesn't match")
        }
        guard let sourceVersion = sourceBundle.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String, sourceVersion == release.version else {
            throw UpdateError.invalidBundle("version doesn't match \(release.version)")
        }

        let requirement = try designatedRequirement(of: currentApp)
        try verifySignature(of: sourceApp, signer: signer, requirement: requirement)

        // Stage next to the installed app so the swap stays on one volume.
        let destinationDirectory = currentApp.deletingLastPathComponent()
        let stageDirectory = destinationDirectory
            .appendingPathComponent(".ClickKit.update-\(UUID().uuidString)", isDirectory: true)
        try fileManager.createDirectory(at: stageDirectory, withIntermediateDirectories: false,
                                        attributes: [.posixPermissions: 0o700])
        defer { try? fileManager.removeItem(at: stageDirectory) }
        let staging = stageDirectory.appendingPathComponent("ClickKit.app")
        try run("/usr/bin/ditto", [sourceApp.path, staging.path])
        try verifySignature(of: staging, signer: signer, requirement: requirement)
        try run("/usr/bin/hdiutil", ["detach", mount.path, "-quiet"])
        mounted = false

        try swap(currentApp, staging)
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

    static func parseChecksum(_ text: String) throws -> String {
        let token = text.split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
        let lowered = token.lowercased()
        guard lowered.count == 64, lowered.allSatisfy(\.isHexDigit) else {
            throw UpdateError.missingChecksum
        }
        return lowered
    }

    // Both paths stay populated even if the process is interrupted.
    static func swap(_ current: URL, _ staged: URL) throws {
        guard renamex_np(current.path, staged.path, UInt32(RENAME_SWAP)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    private static func staticCode(at url: URL) throws -> SecStaticCode {
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, SecCSFlags(), &code) == errSecSuccess,
              let code else { throw UpdateError.signatureInvalid }
        return code
    }

    static func designatedRequirement(of url: URL) throws -> SecRequirement {
        let code = try staticCode(at: url)
        var requirement: SecRequirement?
        guard SecCodeCopyDesignatedRequirement(code, SecCSFlags(), &requirement) == errSecSuccess,
              let requirement else { throw UpdateError.signatureInvalid }
        return requirement
    }

    static func signingCertificate(of url: URL) throws -> Data {
        let code = try staticCode(at: url)
        var info: CFDictionary?
        let flags = SecCSFlags(rawValue: kSecCSSigningInformation)
        guard SecCodeCopySigningInformation(code, flags, &info) == errSecSuccess,
              let metadata = info as? [String: Any],
              let chain = metadata[kSecCodeInfoCertificates as String] as? [SecCertificate],
              let leaf = chain.first else { throw UpdateError.signatureInvalid }
        return SecCertificateCopyData(leaf) as Data
    }

    static func verifySignature(of url: URL, signer: Data, requirement: SecRequirement? = nil) throws {
        let code = try staticCode(at: url)
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSCheckNestedCode | kSecCSStrictValidate)
        guard SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess else {
            throw UpdateError.signatureInvalid
        }
        guard try signingCertificate(of: url) == signer else { throw UpdateError.signatureChanged }
    }

    private static func run(_ tool: String, _ arguments: [String]) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw UpdateError.commandFailed(tool, process.terminationStatus)
        }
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
                    message: "\(error.localizedDescription)\n\nYou can download the latest version from GitHub.",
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
        details += "\n\nClickKit will download it from GitHub, install it, and reopen. Your settings are kept. macOS may ask you to approve ClickKit again."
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
                if let failure = error as? UpdateError {
                    switch failure {
                    case .signatureChanged, .signatureInvalid, .checksumMismatch, .missingChecksum, .invalidBundle:
                        self.presentAlert(title: "Update verification failed",
                                          message: failure.localizedDescription + " Keep your current copy and check again later.")
                        return
                    default: break
                    }
                }
                let alert = NSAlert()
                alert.alertStyle = .warning
                alert.messageText = "Couldn't install the update"
                alert.informativeText = "\(error.localizedDescription)\n\nDownload the latest ClickKit.dmg from GitHub Releases to update manually."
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
