import XCTest
@testable import iStatsCore

final class ReleaseManifestTests: XCTestCase {
    private func makeReleaseJSON(
        tag: String = "v0.2.0",
        draft: Bool = false,
        prerelease: Bool = false,
        assets: [(String, String, Int64)] = [
            ("iStats-v0.2.0.zip", "https://github.com/cubewin07/iStats/releases/download/v0.2.0/iStats-v0.2.0.zip", 1024),
            ("iStats-v0.2.0.zip.sha256", "https://github.com/cubewin07/iStats/releases/download/v0.2.0/iStats-v0.2.0.zip.sha256", 84),
            ("iStats-v0.2.0.zip.sig", "https://github.com/cubewin07/iStats/releases/download/v0.2.0/iStats-v0.2.0.zip.sig", 90)
        ]
    ) -> Data {
        let assetsJSON = assets.map { name, url, size in
            """
            { "name": "\(name)", "browser_download_url": "\(url)", "size": \(size) }
            """
        }.joined(separator: ",")
        let json = """
        {
          "tag_name": "\(tag)",
          "name": "iStats \(tag)",
          "body": "Bug fixes and improvements.",
          "html_url": "https://github.com/cubewin07/iStats/releases/tag/\(tag)",
          "draft": \(draft),
          "prerelease": \(prerelease),
          "published_at": "2026-12-14T00:00:00Z",
          "assets": [\(assetsJSON)]
        }
        """
        return Data(json.utf8)
    }

    func testDecodesValidGitHubReleaseAndSelectsAllThreeAssets() throws {
        let data = makeReleaseJSON()
        let release = try JSONDecoder().decode(GitHubRelease.self, from: data)
        let result = ReleaseSelection.select(from: release)

        guard case .success(let selected) = result else {
            return XCTFail("Expected success, got \(result)")
        }

        XCTAssertEqual(selected.version, AppVersion(major: 0, minor: 2, patch: 0))
        XCTAssertEqual(selected.assets.archive.name, "iStats-v0.2.0.zip")
        XCTAssertEqual(selected.assets.checksum.name, "iStats-v0.2.0.zip.sha256")
        XCTAssertEqual(selected.assets.signature.name, "iStats-v0.2.0.zip.sig")
    }

    func testRejectsDraftPrereleaseInvalidTagAndMissingAssets() throws {
        let draft = try JSONDecoder().decode(GitHubRelease.self, from: makeReleaseJSON(draft: true))
        XCTAssertEqual(ReleaseSelection.select(from: draft).failureError, .draftRelease)

        let pre = try JSONDecoder().decode(GitHubRelease.self, from: makeReleaseJSON(prerelease: true))
        XCTAssertEqual(ReleaseSelection.select(from: pre).failureError, .prerelease)

        let unflaggedPre = try JSONDecoder().decode(GitHubRelease.self, from: makeReleaseJSON(tag: "v0.2.0-beta.1"))
        XCTAssertEqual(ReleaseSelection.select(from: unflaggedPre).failureError, .prerelease)

        let badTag = try JSONDecoder().decode(GitHubRelease.self, from: makeReleaseJSON(tag: "nightly"))
        XCTAssertEqual(ReleaseSelection.select(from: badTag).failureError, .invalidTag("nightly"))

        let missingZip = try JSONDecoder().decode(GitHubRelease.self, from: makeReleaseJSON(assets: []))
        XCTAssertEqual(ReleaseSelection.select(from: missingZip).failureError, .missingArchiveAsset)

        let missingSha = try JSONDecoder().decode(GitHubRelease.self, from: makeReleaseJSON(assets: [
            ("iStats-v0.2.0.zip", "https://example.com/iStats-v0.2.0.zip", 100),
            ("iStats-v0.2.0.zip.sig", "https://example.com/iStats-v0.2.0.zip.sig", 90)
        ]))
        XCTAssertEqual(
            ReleaseSelection.select(from: missingSha).failureError,
            .missingChecksumAsset(expectedName: "iStats-v0.2.0.zip.sha256")
        )

        let missingSig = try JSONDecoder().decode(GitHubRelease.self, from: makeReleaseJSON(assets: [
            ("iStats-v0.2.0.zip", "https://example.com/iStats-v0.2.0.zip", 100),
            ("iStats-v0.2.0.zip.sha256", "https://example.com/iStats-v0.2.0.zip.sha256", 84)
        ]))
        XCTAssertEqual(
            ReleaseSelection.select(from: missingSig).failureError,
            .missingSignatureAsset(expectedName: "iStats-v0.2.0.zip.sig")
        )
    }

    func testRejectsInsecureHttpAssetURL() throws {
        let insecureURL = URL(string: "http://github.com/iStats-v0.2.0.zip")!
        let release = try JSONDecoder().decode(GitHubRelease.self, from: makeReleaseJSON(assets: [
            ("iStats-v0.2.0.zip", insecureURL.absoluteString, 100),
            ("iStats-v0.2.0.zip.sha256", "https://example.com/iStats-v0.2.0.zip.sha256", 84),
            ("iStats-v0.2.0.zip.sig", "https://example.com/iStats-v0.2.0.zip.sig", 90)
        ]))
        XCTAssertEqual(ReleaseSelection.select(from: release).failureError, .insecureAssetURL(insecureURL))
    }

    func testSHA256ChecksumParser() {
        let hex = String(repeating: "A", count: 64)
        let expected = String(repeating: "a", count: 64)

        XCTAssertEqual(SHA256ChecksumParser.parse(hex), expected)
        XCTAssertEqual(
            SHA256ChecksumParser.parse("\(hex)  dist/iStats-v0.2.0.zip\n", expectedFileName: "iStats-v0.2.0.zip"),
            expected
        )
        XCTAssertEqual(
            SHA256ChecksumParser.parse("\(hex) *iStats-v0.2.0.zip", expectedFileName: "iStats-v0.2.0.zip"),
            expected
        )
        XCTAssertNil(
            SHA256ChecksumParser.parse("\(hex)  other.zip", expectedFileName: "iStats-v0.2.0.zip")
        )
        XCTAssertNil(SHA256ChecksumParser.parse("not-a-hex-digest"))
        XCTAssertNil(SHA256ChecksumParser.parse(String(repeating: "a", count: 63)))
    }

    func testUpdateSignatureParser() {
        let validBytes = Data(repeating: 0x42, count: 64)
        let base64 = validBytes.base64EncodedString() + "\n"
        XCTAssertEqual(UpdateSignatureParser.parseEd25519Signature(base64), validBytes)

        let shortBytes = Data(repeating: 0x42, count: 63).base64EncodedString()
        XCTAssertNil(UpdateSignatureParser.parseEd25519Signature(shortBytes))
        XCTAssertNil(UpdateSignatureParser.parseEd25519Signature("   "))
        XCTAssertNil(UpdateSignatureParser.parseEd25519Signature("%%%notbase64%%%"))
    }
}

private extension Result {
    var failureError: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
