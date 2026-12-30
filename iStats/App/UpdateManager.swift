import AppKit
import CryptoKit
import Foundation
import OSLog
import iStatsCore

// MARK: - State & Errors

public enum UpdateState: Equatable, Sendable {
    case idle
    case checking
    case upToDate(checkedAt: Date)
    case available(AvailableUpdate)
    case downloading(progress: Double)
    case verifying
    case readyToInstall(AvailableUpdate, stagedAppURL: URL)
    case needsManualInstall(stagedAppURL: URL)
    case failed(message: String)
}

public enum UpdateError: LocalizedError, Equatable, Sendable {
    case httpError(Int)
    case rateLimited
    case noReleasesFound
    case invalidResponse
    case fileSizeMismatch(expected: Int64, actual: Int64)
    case checksumMismatch
    case invalidChecksumFormat
    case missingPublicKey
    case invalidSignatureFormat
    case invalidSignature
    case extractionFailed(String)
    case missingAppBundleInArchive
    case bundleIdentifierMismatch(expected: String, actual: String?)
    case versionMismatch(expected: String, actual: String?)
    case unsupportedOSVersion(required: String)
    case codeSignatureInvalid(String)
    case helperBinaryMissing

    public var errorDescription: String? {
        switch self {
        case .httpError(let code):
            return "Update server returned HTTP \(code)."
        case .rateLimited:
            return "GitHub API rate limit exceeded. Please try again later."
        case .noReleasesFound:
            return "No published GitHub releases were found."
        case .invalidResponse:
            return "Received an invalid response from GitHub."
        case .fileSizeMismatch(let expected, let actual):
            return "Downloaded archive size (\(actual) bytes) did not match expected size (\(expected) bytes)."
        case .checksumMismatch:
            return "Downloaded archive failed SHA-256 checksum verification."
        case .invalidChecksumFormat:
            return "Release checksum file has an invalid format."
        case .missingPublicKey:
            return "Update verification public key is not configured in this build."
        case .invalidSignatureFormat:
            return "Release signature file has an invalid Ed25519 format."
        case .invalidSignature:
            return "Downloaded archive failed Ed25519 signature verification."
        case .extractionFailed(let details):
            return "Failed to extract update archive: \(details)"
        case .missingAppBundleInArchive:
            return "Update archive did not contain iStats.app."
        case .bundleIdentifierMismatch(let expected, let actual):
            return "Bundle identifier mismatch (expected \(expected), got \(actual ?? "none"))."
        case .versionMismatch(let expected, let actual):
            return "Extracted app version (\(actual ?? "unknown")) did not match release \(expected)."
        case .unsupportedOSVersion(let required):
            return "This update requires macOS \(required) or newer."
        case .codeSignatureInvalid(let details):
            return "Updated app failed macOS code signature verification: \(details)"
        case .helperBinaryMissing:
            return "Embedded iStatsUpdater helper binary was not found inside the app bundle."
        }
    }
}

// MARK: - Protocols

public enum FeedFetchResult: Equatable, Sendable {
    case updated(GitHubRelease, etag: String?)
    case notModified
}

public protocol ReleaseFeedFetching: Sendable {
    func fetchLatestRelease(etag: String?) async throws -> FeedFetchResult
}

public struct DownloadedUpdateArtifacts: Equatable, Sendable {
    public let archiveURL: URL
    public let checksumText: String
    public let signatureText: String
    public let stagingDirectory: URL

    public init(
        archiveURL: URL,
        checksumText: String,
        signatureText: String,
        stagingDirectory: URL
    ) {
        self.archiveURL = archiveURL
        self.checksumText = checksumText
        self.signatureText = signatureText
        self.stagingDirectory = stagingDirectory
    }
}

public protocol ArchiveDownloading: Sendable {
    func download(
        assets: SelectedReleaseAssets,
        progress: @Sendable @escaping (Double) -> Void
    ) async throws -> DownloadedUpdateArtifacts
}

public protocol UpdateVerifyingAndStaging: Sendable {
    func verifyAndStage(
        artifacts: DownloadedUpdateArtifacts,
        expectedUpdate: AvailableUpdate
    ) async throws -> URL
}

public protocol UpdateInstalling: Sendable {
    func isTargetWritable(targetAppURL: URL) -> Bool
    func launchHelperAndTerminate(
        stagedAppURL: URL,
        targetAppURL: URL,
        stagingDirectory: URL
    ) async throws
}

// MARK: - Default Implementations

public struct GitHubReleaseFeedFetcher: ReleaseFeedFetching {
    public static let defaultLatestReleaseURL = URL(
        string: "https://api.github.com/repos/cubewin07/iStats/releases/latest"
    )!

    private let url: URL
    private let session: URLSession

    public init(
        url: URL = GitHubReleaseFeedFetcher.defaultLatestReleaseURL,
        session: URLSession = .shared
    ) {
        self.url = url
        self.session = session
    }

    public func fetchLatestRelease(etag: String?) async throws -> FeedFetchResult {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("iStats-Updater", forHTTPHeaderField: "User-Agent")
        if let etag, !etag.isEmpty {
            request.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.invalidResponse
        }

        switch http.statusCode {
        case 200:
            let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
            let newETag = http.value(forHTTPHeaderField: "ETag")
            return .updated(release, etag: newETag)
        case 304:
            return .notModified
        case 404:
            throw UpdateError.noReleasesFound
        case 403, 429:
            throw UpdateError.rateLimited
        default:
            throw UpdateError.httpError(http.statusCode)
        }
    }
}

public struct URLSessionArchiveDownloader: ArchiveDownloading {
    private let session: URLSession
    private let stagingRoot: URL

    public init(
        session: URLSession = .shared,
        stagingRoot: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("com.istats.updates", isDirectory: true)
    ) {
        self.session = session
        self.stagingRoot = stagingRoot
    }

    public func download(
        assets: SelectedReleaseAssets,
        progress: @Sendable @escaping (Double) -> Void
    ) async throws -> DownloadedUpdateArtifacts {
        let stagingDir = stagingRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: stagingDir, withIntermediateDirectories: true)

        let archiveURL = stagingDir.appendingPathComponent(assets.archive.name)
        do {
            try await downloadFile(
                from: assets.archive.browserDownloadURL,
                to: archiveURL,
                expectedSize: assets.archive.size,
                progress: progress
            )

            let checksumText = try await fetchText(from: assets.checksum.browserDownloadURL)
            let signatureText = try await fetchText(from: assets.signature.browserDownloadURL)

            return DownloadedUpdateArtifacts(
                archiveURL: archiveURL,
                checksumText: checksumText,
                signatureText: signatureText,
                stagingDirectory: stagingDir
            )
        } catch {
            try? FileManager.default.removeItem(at: stagingDir)
            throw error
        }
    }

    private func downloadFile(
        from url: URL,
        to destinationURL: URL,
        expectedSize: Int64,
        progress: @Sendable @escaping (Double) -> Void
    ) async throws {
        var request = URLRequest(url: url)
        request.setValue("iStats-Updater", forHTTPHeaderField: "User-Agent")

        let (bytes, response) = try await session.bytes(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw UpdateError.httpError(http.statusCode)
        }

        let totalBytes = expectedSize > 0 ? expectedSize : response.expectedContentLength
        FileManager.default.createFile(atPath: destinationURL.path, contents: nil)
        let handle = try FileHandle(forWritingTo: destinationURL)
        defer { try? handle.close() }

        var buffer = Data()
        buffer.reserveCapacity(64 * 1024)
        var written: Int64 = 0
        var lastReportedFraction = -0.05

        for try await byte in bytes {
            buffer.append(byte)
            if buffer.count >= 64 * 1024 {
                try handle.write(contentsOf: buffer)
                written += Int64(buffer.count)
                buffer.removeAll(keepingCapacity: true)
                if totalBytes > 0 {
                    let fraction = min(1.0, Double(written) / Double(totalBytes))
                    if fraction - lastReportedFraction >= 0.02 {
                        lastReportedFraction = fraction
                        progress(fraction)
                    }
                }
            }
        }
        if !buffer.isEmpty {
            try handle.write(contentsOf: buffer)
            written += Int64(buffer.count)
        }
        progress(1.0)
    }

    private func fetchText(from url: URL) async throws -> String {
        var request = URLRequest(url: url)
        request.setValue("iStats-Updater", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw UpdateError.invalidResponse
        }
        guard (200...299).contains(http.statusCode) else {
            throw UpdateError.httpError(http.statusCode)
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw UpdateError.invalidResponse
        }
        return text
    }
}

public struct DefaultUpdateVerifier: UpdateVerifyingAndStaging {
    public static let publicKeyInfoPlistKey = "iStatsUpdatePublicKey"
    public static let defaultBundleIdentifier = "com.istats.iStats"

    private let expectedBundleIdentifier: String
    private let publicKeyBase64: String?
    private let currentOSVersion: OperatingSystemVersion
    private let runCodesignCheck: Bool

    public init(
        expectedBundleIdentifier: String = DefaultUpdateVerifier.defaultBundleIdentifier,
        publicKeyBase64: String? = Bundle.main.object(forInfoDictionaryKey: DefaultUpdateVerifier.publicKeyInfoPlistKey) as? String,
        currentOSVersion: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion,
        runCodesignCheck: Bool = true
    ) {
        self.expectedBundleIdentifier = expectedBundleIdentifier
        self.publicKeyBase64 = publicKeyBase64
        self.currentOSVersion = currentOSVersion
        self.runCodesignCheck = runCodesignCheck
    }

    public func verifyAndStage(
        artifacts: DownloadedUpdateArtifacts,
        expectedUpdate: AvailableUpdate
    ) async throws -> URL {
        try await Task.detached(priority: .utility) {
            try verifySynchronously(artifacts: artifacts, expectedUpdate: expectedUpdate)
        }.value
    }

    private func verifySynchronously(
        artifacts: DownloadedUpdateArtifacts,
        expectedUpdate: AvailableUpdate
    ) throws -> URL {
        // 1. Verify archive byte size matches release metadata.
        let attrs = try FileManager.default.attributesOfItem(atPath: artifacts.archiveURL.path)
        let actualSize = (attrs[.size] as? NSNumber)?.int64Value ?? 0
        if expectedUpdate.assets.archive.size > 0 && actualSize != expectedUpdate.assets.archive.size {
            throw UpdateError.fileSizeMismatch(expected: expectedUpdate.assets.archive.size, actual: actualSize)
        }

        // 2. Verify SHA-256 integrity.
        guard let expectedSHA256 = SHA256ChecksumParser.parse(
            artifacts.checksumText,
            expectedFileName: expectedUpdate.assets.archive.name
        ) else {
            throw UpdateError.invalidChecksumFormat
        }
        let actualSHA256 = try sha256Hex(ofFileAt: artifacts.archiveURL)
        guard actualSHA256 == expectedSHA256 else {
            throw UpdateError.checksumMismatch
        }

        // 3. Verify Ed25519 authenticity against embedded public key.
        let trimmedKey = publicKeyBase64?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmedKey.isEmpty,
              let keyData = Data(base64Encoded: trimmedKey, options: .ignoreUnknownCharacters),
              let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: keyData) else {
            throw UpdateError.missingPublicKey
        }
        guard let signatureData = UpdateSignatureParser.parseEd25519Signature(artifacts.signatureText) else {
            throw UpdateError.invalidSignatureFormat
        }
        let archiveData = try Data(contentsOf: artifacts.archiveURL, options: .mappedIfSafe)
        guard publicKey.isValidSignature(signatureData, for: archiveData) else {
            throw UpdateError.invalidSignature
        }

        // 4. Extract with ditto to preserve bundle structure, permissions, and symlinks.
        let extractDir = artifacts.stagingDirectory.appendingPathComponent("extracted", isDirectory: true)
        try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)
        let dittoResult = try runProcess(
            executableURL: URL(fileURLWithPath: "/usr/bin/ditto"),
            arguments: ["-x", "-k", artifacts.archiveURL.path, extractDir.path]
        )
        guard dittoResult.status == 0 else {
            throw UpdateError.extractionFailed(dittoResult.stderr)
        }

        // 5. Locate extracted iStats.app and inspect Info.plist.
        let stagedAppURL = try locateAppBundle(in: extractDir)
        let infoPlistURL = stagedAppURL.appendingPathComponent("Contents/Info.plist")
        let plistData = try Data(contentsOf: infoPlistURL)
        guard let plist = try PropertyListSerialization.propertyList(
            from: plistData,
            options: [],
            format: nil
        ) as? [String: Any] else {
            throw UpdateError.missingAppBundleInArchive
        }

        let bundleID = plist["CFBundleIdentifier"] as? String
        guard bundleID == expectedBundleIdentifier else {
            throw UpdateError.bundleIdentifierMismatch(expected: expectedBundleIdentifier, actual: bundleID)
        }

        let shortVersion = plist["CFBundleShortVersionString"] as? String
        guard let shortVersion,
              let parsedVersion = AppVersion(parsing: shortVersion),
              parsedVersion.withoutBuild == expectedUpdate.version.withoutBuild else {
            throw UpdateError.versionMismatch(
                expected: expectedUpdate.version.withoutBuild.description,
                actual: shortVersion
            )
        }

        if let minOS = plist["LSMinimumSystemVersion"] as? String, !minOS.isEmpty {
            guard UpdateCheckPolicy.isOSVersionSupported(
                minimumSystemVersion: minOS,
                current: currentOSVersion
            ) else {
                throw UpdateError.unsupportedOSVersion(required: minOS)
            }
        }

        // 6. Verify macOS code signature on the extracted bundle.
        if runCodesignCheck {
            let codesignResult = try runProcess(
                executableURL: URL(fileURLWithPath: "/usr/bin/codesign"),
                arguments: ["--verify", "--deep", "--strict", stagedAppURL.path]
            )
            guard codesignResult.status == 0 else {
                throw UpdateError.codeSignatureInvalid(codesignResult.stderr)
            }
        }

        return stagedAppURL
    }

    private func locateAppBundle(in extractDir: URL) throws -> URL {
        let canonical = extractDir.appendingPathComponent("iStats.app", isDirectory: true)
        if FileManager.default.fileExists(atPath: canonical.path) {
            return canonical
        }
        let entries = try FileManager.default.contentsOfDirectory(
            at: extractDir,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        )
        if let app = entries.first(where: { $0.pathExtension == "app" }) {
            return app
        }
        throw UpdateError.missingAppBundleInArchive
    }

    private func sha256Hex(ofFileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while autoreleasepool(invoking: {
            let chunk = handle.readData(ofLength: 64 * 1024)
            guard !chunk.isEmpty else { return false }
            hasher.update(data: chunk)
            return true
        }) {}
        let digest = hasher.finalize()
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func runProcess(executableURL: URL, arguments: [String]) throws -> (status: Int32, stderr: String) {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        let errPipe = Pipe()
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errPipe
        try process.run()
        // Drain stderr before waiting: a full pipe buffer would block the child and deadlock both sides.
        let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let stderr = String(data: errData, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (process.terminationStatus, stderr)
    }
}

public struct DefaultUpdateInstaller: UpdateInstalling {
    private let helperSourceURLProvider: @Sendable () -> URL?
    private let terminateHandler: @MainActor @Sendable () -> Void

    public init(
        helperSourceURLProvider: @escaping @Sendable () -> URL? = {
            Bundle.main.url(forAuxiliaryExecutable: "iStatsUpdater")
        },
        terminateHandler: @escaping @MainActor @Sendable () -> Void = {
            NSApp.terminate(nil)
        }
    ) {
        self.helperSourceURLProvider = helperSourceURLProvider
        self.terminateHandler = terminateHandler
    }

    public func isTargetWritable(targetAppURL: URL) -> Bool {
        let parent = targetAppURL.deletingLastPathComponent()
        return FileManager.default.isWritableFile(atPath: parent.path)
    }

    public func launchHelperAndTerminate(
        stagedAppURL: URL,
        targetAppURL: URL,
        stagingDirectory: URL
    ) async throws {
        guard let helperSourceURL = helperSourceURLProvider(),
              FileManager.default.fileExists(atPath: helperSourceURL.path) else {
            throw UpdateError.helperBinaryMissing
        }

        // Copy helper out of the bundle being replaced into staging before spawning.
        let stagedHelperURL = stagingDirectory.appendingPathComponent("iStatsUpdater")
        if FileManager.default.fileExists(atPath: stagedHelperURL.path) {
            try FileManager.default.removeItem(at: stagedHelperURL)
        }
        try FileManager.default.copyItem(at: helperSourceURL, to: stagedHelperURL)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: stagedHelperURL.path)

        let process = Process()
        process.executableURL = stagedHelperURL
        process.arguments = [
            "--pid", "\(ProcessInfo.processInfo.processIdentifier)",
            "--target", targetAppURL.path,
            "--staged", stagedAppURL.path,
            "--cleanup", stagingDirectory.path
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()

        await terminateHandler()
    }
}

// MARK: - UpdateManager

@MainActor
public final class UpdateManager: ObservableObject {
    public static let shared = UpdateManager()

    @Published public private(set) var state: UpdateState = .idle

    private let preferencesStore: PreferencesStore
    private let currentVersionProvider: () -> AppVersion
    private let targetAppURLProvider: () -> URL
    private let feedFetcher: any ReleaseFeedFetching
    private let downloader: any ArchiveDownloading
    private let verifier: any UpdateVerifyingAndStaging
    private let installer: any UpdateInstalling
    private let nowProvider: () -> Date
    private let stagingRoot: URL

    private var activeStagingDirectory: URL?
    private var isInstalling = false
    private var isChecking = false
    private var automaticCheckTimer: Timer?

    /// The update waiting for the user, if any. Drives the menu items and the dot in the panels.
    public var pendingUpdate: AvailableUpdate? {
        switch state {
        case .available(let update), .readyToInstall(let update, _): return update
        default: return nil
        }
    }

    /// Called once per version when an automatic check finds an update.
    public var onUpdateFound: ((AvailableUpdate) -> Void)?
    private let logger = Logger(subsystem: "com.istats.updater", category: "UpdateManager")

    public init(
        preferencesStore: PreferencesStore = .shared,
        currentVersionProvider: @escaping () -> AppVersion = UpdateManager.bundleAppVersion,
        targetAppURLProvider: @escaping () -> URL = { Bundle.main.bundleURL },
        feedFetcher: any ReleaseFeedFetching = GitHubReleaseFeedFetcher(),
        downloader: any ArchiveDownloading = URLSessionArchiveDownloader(),
        verifier: any UpdateVerifyingAndStaging = DefaultUpdateVerifier(),
        installer: any UpdateInstalling = DefaultUpdateInstaller(),
        nowProvider: @escaping () -> Date = { Date() },
        stagingRoot: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("com.istats.updates", isDirectory: true)
    ) {
        self.preferencesStore = preferencesStore
        self.currentVersionProvider = currentVersionProvider
        self.targetAppURLProvider = targetAppURLProvider
        self.feedFetcher = feedFetcher
        self.downloader = downloader
        self.verifier = verifier
        self.installer = installer
        self.nowProvider = nowProvider
        self.stagingRoot = stagingRoot
    }

    nonisolated public static func bundleAppVersion() -> AppVersion {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let buildString = info?["CFBundleVersion"] as? String
        let parsed = AppVersion(parsing: short) ?? AppVersion(major: 0, minor: 1, patch: 0)
        if let buildString, let buildNum = Int(buildString), parsed.build == nil {
            return AppVersion(
                major: parsed.major,
                minor: parsed.minor,
                patch: parsed.patch,
                prerelease: parsed.prerelease,
                build: buildNum
            )
        }
        return parsed
    }

    /// Checks now if a check is due, then looks again every hour. A menu bar app runs for weeks,
    /// so checking only at launch would miss most releases.
    public func startAutomaticChecks() {
        guard automaticCheckTimer == nil else { return }
        checkForUpdatesInBackgroundIfDue()
        let timer = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkForUpdatesInBackgroundIfDue() }
        }
        timer.tolerance = 600
        RunLoop.main.add(timer, forMode: .common)
        automaticCheckTimer = timer
    }

    public func checkForUpdatesInBackgroundIfDue() {
        guard UpdateCheckPolicy.shouldPerformAutomaticCheck(
            isEnabled: preferencesStore.automaticallyChecksForUpdates,
            now: nowProvider(),
            lastCheckDate: preferencesStore.lastUpdateCheckDate
        ) else {
            return
        }
        Task {
            await checkForUpdates(isAutomatic: true)
        }
    }

    public func checkForUpdates(isAutomatic: Bool = false) async {
        if isChecking {
            // Asked by hand while a silent check runs: show it, and let that check report its result.
            if !isAutomatic { state = .checking }
            return
        }
        switch state {
        case .checking, .downloading, .verifying:
            return
        case .readyToInstall, .needsManualInstall:
            // A background check must not throw away an update that is already downloaded.
            if isAutomatic { return }
        default:
            break
        }

        isChecking = true
        defer { isChecking = false }
        // Automatic checks stay out of sight until they find something, and leave the state alone if they fail.
        if !isAutomatic { state = .checking }
        let etagToSend = preferencesStore.lastCachedReleaseData != nil ? preferencesStore.lastUpdateETag : nil

        do {
            let result = try await feedFetcher.fetchLatestRelease(etag: etagToSend)
            let release: GitHubRelease
            switch result {
            case .updated(let fetched, let newETag):
                release = fetched
                preferencesStore.lastUpdateETag = newETag
                if let encoded = try? JSONEncoder().encode(fetched) {
                    preferencesStore.lastCachedReleaseData = encoded
                }
            case .notModified:
                if let cachedData = preferencesStore.lastCachedReleaseData,
                   let cachedRelease = try? JSONDecoder().decode(GitHubRelease.self, from: cachedData) {
                    release = cachedRelease
                } else {
                    // Fallback to unconditional fetch if cached payload is missing/corrupt.
                    let fresh = try await feedFetcher.fetchLatestRelease(etag: nil)
                    guard case .updated(let fetched, let newETag) = fresh else {
                        throw UpdateError.invalidResponse
                    }
                    release = fetched
                    preferencesStore.lastUpdateETag = newETag
                    if let encoded = try? JSONEncoder().encode(fetched) {
                        preferencesStore.lastCachedReleaseData = encoded
                    }
                }
            }

            let checkedAt = nowProvider()
            preferencesStore.lastUpdateCheckDate = checkedAt
            if isAutomatic {
                // The user may have started a download while this check was running.
                switch state {
                case .idle, .checking, .upToDate, .available, .failed: break
                default: return
                }
            }

            let evaluation = UpdateCheckPolicy.evaluateUpdate(
                current: currentVersionProvider(),
                release: release,
                skippedVersion: preferencesStore.skippedUpdateVersion,
                includeSkipped: !isAutomatic
            )

            switch evaluation {
            case .upToDate:
                state = .upToDate(checkedAt: checkedAt)
            case .skipped:
                state = .upToDate(checkedAt: checkedAt)
            case .available(let update):
                state = .available(update)
                if isAutomatic { announce(update) }
            case .invalidRelease(let reason):
                if isAutomatic, state != .checking {
                    logger.info("Ignoring invalid automatic release check: \(reason, privacy: .public)")
                } else {
                    state = .failed(message: reason)
                }
            }
        } catch {
            if isAutomatic, state != .checking {
                logger.info("Automatic update check failed: \(error.localizedDescription, privacy: .public)")
            } else {
                state = .failed(message: error.localizedDescription)
            }
        }
    }

    private func announce(_ update: AvailableUpdate) {
        let version = update.version.withoutBuild.description
        guard preferencesStore.lastAnnouncedUpdateVersion != version else { return }
        preferencesStore.lastAnnouncedUpdateVersion = version
        onUpdateFound?(update)
    }

    public func downloadAndStage(_ update: AvailableUpdate) async {
        cleanupActiveStaging()
        state = .downloading(progress: 0)

        do {
            let artifacts = try await downloader.download(assets: update.assets) { [weak self] fraction in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if case .downloading = self.state {
                        self.state = .downloading(progress: fraction)
                    }
                }
            }
            activeStagingDirectory = artifacts.stagingDirectory
            state = .verifying

            let stagedAppURL = try await verifier.verifyAndStage(
                artifacts: artifacts,
                expectedUpdate: update
            )
            state = .readyToInstall(update, stagedAppURL: stagedAppURL)
        } catch {
            cleanupActiveStaging()
            state = .failed(message: error.localizedDescription)
        }
    }

    public func installStagedUpdate() async {
        // A second click while the helper launches would spawn a second helper for the same bundle.
        guard !isInstalling, case .readyToInstall(_, let stagedAppURL) = state else { return }
        isInstalling = true
        defer { isInstalling = false }

        let targetAppURL = targetAppURLProvider()

        guard installer.isTargetWritable(targetAppURL: targetAppURL) else {
            state = .needsManualInstall(stagedAppURL: stagedAppURL)
            return
        }

        guard let stagingDirectory = activeStagingDirectory else {
            state = .failed(message: "Update staging directory is no longer available.")
            return
        }

        do {
            try await installer.launchHelperAndTerminate(
                stagedAppURL: stagedAppURL,
                targetAppURL: targetAppURL,
                stagingDirectory: stagingDirectory
            )
        } catch {
            state = .failed(message: error.localizedDescription)
        }
    }

    public func skipVersion(_ version: AppVersion) {
        preferencesStore.skippedUpdateVersion = version.withoutBuild.description
        state = .upToDate(checkedAt: nowProvider())
    }

    public func pruneStaleStagingDirectories(maxAge: TimeInterval = 3600) {
        let root = stagingRoot
        let cutoff = nowProvider().addingTimeInterval(-maxAge)
        Task.detached(priority: .utility) {
            let fm = FileManager.default
            guard let contents = try? fm.contentsOfDirectory(
                at: root,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else {
                return
            }
            for item in contents {
                let values = try? item.resourceValues(forKeys: [.contentModificationDateKey])
                if let modified = values?.contentModificationDate, modified < cutoff {
                    try? fm.removeItem(at: item)
                }
            }
        }
    }

    private func cleanupActiveStaging() {
        if let dir = activeStagingDirectory {
            try? FileManager.default.removeItem(at: dir)
            activeStagingDirectory = nil
        }
    }
}
