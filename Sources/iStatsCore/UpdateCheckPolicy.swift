import Foundation

/// Validated release candidate ready to present to the user or download.
public struct AvailableUpdate: Equatable, Sendable {
    public let version: AppVersion
    public let tagName: String
    public let releaseName: String
    public let releaseNotes: String
    public let releaseURL: URL
    public let publishedAt: String?
    public let assets: SelectedReleaseAssets

    public init(
        version: AppVersion,
        tagName: String,
        releaseName: String,
        releaseNotes: String,
        releaseURL: URL,
        publishedAt: String?,
        assets: SelectedReleaseAssets
    ) {
        self.version = version
        self.tagName = tagName
        self.releaseName = releaseName
        self.releaseNotes = releaseNotes
        self.releaseURL = releaseURL
        self.publishedAt = publishedAt
        self.assets = assets
    }
}

/// Result of comparing the current app version against a GitHub Release.
public enum UpdateEvaluation: Equatable, Sendable {
    case upToDate
    case available(AvailableUpdate)
    case skipped(AppVersion)
    case invalidRelease(reason: String)
}

/// Pure policy rules for evaluating update availability, automatic check throttling, and OS compatibility.
public enum UpdateCheckPolicy {
    public static let defaultAutomaticCheckInterval: TimeInterval = 86_400

    public static func evaluateUpdate(
        current: AppVersion,
        release: GitHubRelease,
        skippedVersion: String?,
        includeSkipped: Bool
    ) -> UpdateEvaluation {
        switch ReleaseSelection.select(from: release) {
        case .failure(let error):
            return .invalidRelease(reason: failureReason(for: error))
        case .success(let selection):
            guard selection.version > current.withoutBuild else {
                return .upToDate
            }

            if !includeSkipped,
               let skippedVersion,
               let parsedSkipped = AppVersion(parsing: skippedVersion),
               parsedSkipped.withoutBuild == selection.version.withoutBuild {
                return .skipped(selection.version)
            }

            let update = AvailableUpdate(
                version: selection.version,
                tagName: release.tagName,
                releaseName: release.name.isEmpty ? release.tagName : release.name,
                releaseNotes: release.body,
                releaseURL: release.htmlURL,
                publishedAt: release.publishedAt,
                assets: selection.assets
            )
            return .available(update)
        }
    }

    public static func shouldPerformAutomaticCheck(
        isEnabled: Bool,
        now: Date,
        lastCheckDate: Date?,
        minimumInterval: TimeInterval = defaultAutomaticCheckInterval
    ) -> Bool {
        guard isEnabled else { return false }
        guard let lastCheckDate else { return true }
        let elapsed = now.timeIntervalSince(lastCheckDate)
        // A date in the future means the clock was moved back; do not let it block checks until then.
        return elapsed < 0 || elapsed >= max(0, minimumInterval)
    }

    public static func isOSVersionSupported(
        minimumSystemVersion: String,
        current: OperatingSystemVersion
    ) -> Bool {
        let trimmed = minimumSystemVersion.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let components = trimmed.split(separator: ".", omittingEmptySubsequences: false)
        guard (1...3).contains(components.count) else { return false }

        var parsed: [Int] = []
        for component in components {
            guard !component.isEmpty,
                  component.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }),
                  let value = Int(component),
                  value >= 0 else {
                return false
            }
            parsed.append(value)
        }

        let reqMajor = parsed[0]
        let reqMinor = parsed.count > 1 ? parsed[1] : 0
        let reqPatch = parsed.count > 2 ? parsed[2] : 0

        if current.majorVersion != reqMajor {
            return current.majorVersion > reqMajor
        }
        if current.minorVersion != reqMinor {
            return current.minorVersion > reqMinor
        }
        return current.patchVersion >= reqPatch
    }

    private static func failureReason(for error: ReleaseSelectionError) -> String {
        switch error {
        case .draftRelease:
            return "Latest release is marked as a draft."
        case .prerelease:
            return "Latest release is a prerelease."
        case .invalidTag(let tag):
            return "Release tag '\(tag)' is not a valid semantic version."
        case .missingArchiveAsset:
            return "Release is missing the application .zip archive."
        case .missingChecksumAsset(let expectedName):
            return "Release is missing checksum asset '\(expectedName)'."
        case .missingSignatureAsset(let expectedName):
            return "Release is missing signature asset '\(expectedName)'."
        case .insecureAssetURL(let url):
            return "Release asset URL must use HTTPS: \(url.absoluteString)"
        }
    }
}
