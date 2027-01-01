import Foundation

/// Semantic version model used for comparing installed app versions against GitHub Releases.
public struct AppVersion: Comparable, Hashable, Sendable, Codable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?
    public let build: Int?

    public init(
        major: Int,
        minor: Int,
        patch: Int,
        prerelease: String? = nil,
        build: Int? = nil
    ) {
        self.major = max(0, major)
        self.minor = max(0, minor)
        self.patch = max(0, patch)
        self.prerelease = prerelease
        self.build = build
    }

    /// Parses strings such as `"0.1.0"`, `"v0.2.0"`, `"V1.2"`, `"1.0.0-beta.1"`, or `"1.0.0+42"`.
    public init?(parsing raw: String) {
        var working = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !working.isEmpty else { return nil }

        if working.hasPrefix("v") || working.hasPrefix("V") {
            working.removeFirst()
        }
        guard !working.isEmpty else { return nil }

        // Split build metadata on first '+'.
        var parsedBuild: Int?
        if let plusIdx = working.firstIndex(of: "+") {
            let buildPart = String(working[working.index(after: plusIdx)...])
            guard !buildPart.isEmpty, Self.isValidMetadata(buildPart) else { return nil }
            if Self.isASCIIDigits(buildPart), let buildInt = Int(buildPart), buildInt >= 0 {
                parsedBuild = buildInt
            }
            working = String(working[..<plusIdx])
        }

        // Split prerelease identifier on first '-'.
        var parsedPrerelease: String?
        if let dashIdx = working.firstIndex(of: "-") {
            let prePart = String(working[working.index(after: dashIdx)...])
            guard Self.isValidPrerelease(prePart) else { return nil }
            parsedPrerelease = prePart
            working = String(working[..<dashIdx])
        }

        let coreParts = working.split(separator: ".", omittingEmptySubsequences: false)
        guard coreParts.count == 2 || coreParts.count == 3 else { return nil }
        guard coreParts.allSatisfy({ Self.isASCIIDigits($0) }) else { return nil }

        guard let maj = Int(coreParts[0]),
              let min = Int(coreParts[1]) else {
            return nil
        }
        let pat: Int
        if coreParts.count == 3 {
            guard let p = Int(coreParts[2]) else { return nil }
            pat = p
        } else {
            pat = 0
        }

        guard maj >= 0, min >= 0, pat >= 0 else { return nil }
        self.init(major: maj, minor: min, patch: pat, prerelease: parsedPrerelease, build: parsedBuild)
    }

    /// Returns a copy without the build number for release-tag comparisons.
    public var withoutBuild: AppVersion {
        AppVersion(major: major, minor: minor, patch: patch, prerelease: prerelease, build: nil)
    }

    public var description: String {
        var result = "\(major).\(minor).\(patch)"
        if let prerelease {
            result += "-\(prerelease)"
        }
        if let build {
            result += "+\(build)"
        }
        return result
    }

    public static func < (lhs: AppVersion, rhs: AppVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }

        switch (lhs.prerelease, rhs.prerelease) {
        case (.some(let lPre), .some(let rPre)):
            if lPre != rPre {
                return comparePrerelease(lPre, rPre)
            }
        case (.some, .none):
            return true
        case (.none, .some):
            return false
        case (.none, .none):
            break
        }

        if let lBuild = lhs.build, let rBuild = rhs.build {
            return lBuild < rBuild
        }
        return false
    }

    // MARK: - Helpers

    private static func isASCIIDigits<S: StringProtocol>(_ s: S) -> Bool {
        !s.isEmpty && s.utf8.allSatisfy { $0 >= 48 && $0 <= 57 }
    }

    private static func isValidIdentifierChar(_ byte: UInt8) -> Bool {
        (byte >= 48 && byte <= 57) || // 0-9
        (byte >= 65 && byte <= 90) || // A-Z
        (byte >= 97 && byte <= 122) || // a-z
        byte == 45 // -
    }

    private static func isValidPrerelease(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }
        let segments = value.split(separator: ".", omittingEmptySubsequences: false)
        return segments.allSatisfy { seg in
            !seg.isEmpty && seg.utf8.allSatisfy(isValidIdentifierChar)
        }
    }

    private static func isValidMetadata(_ value: String) -> Bool {
        let segments = value.split(separator: ".", omittingEmptySubsequences: false)
        return segments.allSatisfy { seg in
            !seg.isEmpty && seg.utf8.allSatisfy(isValidIdentifierChar)
        }
    }

    private static func comparePrerelease(_ lhs: String, _ rhs: String) -> Bool {
        let lParts = lhs.split(separator: ".", omittingEmptySubsequences: false)
        let rParts = rhs.split(separator: ".", omittingEmptySubsequences: false)

        for (l, r) in zip(lParts, rParts) {
            if l == r { continue }
            let lNum = isASCIIDigits(l)
            let rNum = isASCIIDigits(r)
            switch (lNum, rNum) {
            case (true, true):
                if let li = Int(l), let ri = Int(r) {
                    return li < ri
                }
                if l.count != r.count { return l.count < r.count }
                return l < r
            case (true, false):
                return true
            case (false, true):
                return false
            case (false, false):
                return l < r
            }
        }
        return lParts.count < rParts.count
    }
}
