import Foundation

/// GitHub Releases API payload (`GET /repos/{owner}/{repo}/releases/latest`).
public struct GitHubRelease: Codable, Equatable, Sendable {
    public let tagName: String
    public let name: String
    public let body: String
    public let htmlURL: URL
    public let isDraft: Bool
    public let isPrerelease: Bool
    public let publishedAt: String?
    public let assets: [GitHubReleaseAsset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case name
        case body
        case htmlURL = "html_url"
        case isDraft = "draft"
        case isPrerelease = "prerelease"
        case publishedAt = "published_at"
        case assets
    }

    public init(
        tagName: String,
        name: String,
        body: String,
        htmlURL: URL,
        isDraft: Bool,
        isPrerelease: Bool,
        publishedAt: String?,
        assets: [GitHubReleaseAsset]
    ) {
        self.tagName = tagName
        self.name = name
        self.body = body
        self.htmlURL = htmlURL
        self.isDraft = isDraft
        self.isPrerelease = isPrerelease
        self.publishedAt = publishedAt
        self.assets = assets
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.tagName = try container.decode(String.self, forKey: .tagName)
        self.name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        self.body = try container.decodeIfPresent(String.self, forKey: .body) ?? ""
        self.htmlURL = try container.decode(URL.self, forKey: .htmlURL)
        self.isDraft = try container.decodeIfPresent(Bool.self, forKey: .isDraft) ?? false
        self.isPrerelease = try container.decodeIfPresent(Bool.self, forKey: .isPrerelease) ?? false
        self.publishedAt = try container.decodeIfPresent(String.self, forKey: .publishedAt)
        self.assets = try container.decodeIfPresent([GitHubReleaseAsset].self, forKey: .assets) ?? []
    }
}

/// Asset entry inside a GitHub Release response.
public struct GitHubReleaseAsset: Codable, Equatable, Sendable {
    public let name: String
    public let browserDownloadURL: URL
    public let size: Int64

    enum CodingKeys: String, CodingKey {
        case name
        case browserDownloadURL = "browser_download_url"
        case size
    }

    public init(name: String, browserDownloadURL: URL, size: Int64) {
        self.name = name
        self.browserDownloadURL = browserDownloadURL
        self.size = size
    }
}

/// The three required release assets matching the release contract (ADR 0012).
public struct SelectedReleaseAssets: Equatable, Sendable {
    public let archive: GitHubReleaseAsset
    public let checksum: GitHubReleaseAsset
    public let signature: GitHubReleaseAsset

    public init(
        archive: GitHubReleaseAsset,
        checksum: GitHubReleaseAsset,
        signature: GitHubReleaseAsset
    ) {
        self.archive = archive
        self.checksum = checksum
        self.signature = signature
    }
}

public enum ReleaseSelectionError: Error, Equatable, Sendable {
    case draftRelease
    case prerelease
    case invalidTag(String)
    case missingArchiveAsset
    case missingChecksumAsset(expectedName: String)
    case missingSignatureAsset(expectedName: String)
    case insecureAssetURL(URL)
}

/// Pure release selector validating tag, release flags, and required `.zip`/`.sha256`/`.sig` assets.
public enum ReleaseSelection {
    public static func select(
        from release: GitHubRelease
    ) -> Result<(version: AppVersion, assets: SelectedReleaseAssets), ReleaseSelectionError> {
        if release.isDraft {
            return .failure(.draftRelease)
        }
        if release.isPrerelease {
            return .failure(.prerelease)
        }
        guard let version = AppVersion(parsing: release.tagName) else {
            return .failure(.invalidTag(release.tagName))
        }
        // Also reject prerelease tags published without GitHub's prerelease flag.
        guard version.prerelease == nil else {
            return .failure(.prerelease)
        }

        let exactArchiveName = "iStats-\(release.tagName).zip"
        let archive = release.assets.first(where: { $0.name == exactArchiveName })
            ?? release.assets.first(where: {
                let lower = $0.name.lowercased()
                return lower.hasPrefix("istats") && lower.hasSuffix(".zip")
            })

        guard let archive else {
            return .failure(.missingArchiveAsset)
        }

        let expectedChecksumName = "\(archive.name).sha256"
        guard let checksum = release.assets.first(where: { $0.name == expectedChecksumName }) else {
            return .failure(.missingChecksumAsset(expectedName: expectedChecksumName))
        }

        let expectedSignatureName = "\(archive.name).sig"
        guard let signature = release.assets.first(where: { $0.name == expectedSignatureName }) else {
            return .failure(.missingSignatureAsset(expectedName: expectedSignatureName))
        }

        for url in [archive.browserDownloadURL, checksum.browserDownloadURL, signature.browserDownloadURL] {
            guard url.scheme?.lowercased() == "https" else {
                return .failure(.insecureAssetURL(url))
            }
        }

        return .success((
            version: version,
            assets: SelectedReleaseAssets(archive: archive, checksum: checksum, signature: signature)
        ))
    }
}

/// Parses `shasum -a 256` output (`<hex>  <filename>` or bare `<64-hex>`).
public enum SHA256ChecksumParser {
    public static func parse(_ raw: String, expectedFileName: String? = nil) -> String? {
        let lines = raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        guard let firstLine = lines.first else { return nil }

        let parts = firstLine.split(maxSplits: 1, omittingEmptySubsequences: true) {
            $0 == " " || $0 == "\t"
        }
        guard let digestSlice = parts.first else { return nil }
        let digest = String(digestSlice).lowercased()

        guard digest.count == 64, digest.utf8.allSatisfy(isLowercaseHexByte) else {
            return nil
        }

        if let expectedFileName, parts.count == 2 {
            var filePart = String(parts[1]).trimmingCharacters(in: .whitespaces)
            if filePart.hasPrefix("*") {
                filePart.removeFirst()
            }
            let baseName = URL(fileURLWithPath: filePart).lastPathComponent
            guard baseName == expectedFileName else {
                return nil
            }
        }

        return digest
    }

    private static func isLowercaseHexByte(_ byte: UInt8) -> Bool {
        (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102)
    }
}

/// Parses a detached base64-encoded 64-byte Ed25519 signature file.
public enum UpdateSignatureParser {
    public static let expectedByteCount = 64

    public static func parseEd25519Signature(_ raw: String) -> Data? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let data = Data(base64Encoded: trimmed, options: .ignoreUnknownCharacters),
              data.count == expectedByteCount else {
            return nil
        }
        return data
    }
}
