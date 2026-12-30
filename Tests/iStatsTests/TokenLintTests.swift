import XCTest

/// Source-level design-system lint (ADR 0011): panels and the Kit read type and spacing from `Instrument` tokens.
final class TokenLintTests: XCTestCase {
    private var repoRoot: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // iStatsTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo
    }

    private func swiftFiles(under relative: String, excluding: Set<String> = []) throws -> [(name: String, text: String)] {
        let dir = repoRoot.appendingPathComponent(relative)
        let urls = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" && !excluding.contains($0.lastPathComponent) } ?? []
        XCTAssertFalse(urls.isEmpty, "No sources found under \(dir.path)")
        return try urls.map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
    }

    private func offenders(_ files: [(name: String, text: String)], matching pattern: String) -> [String] {
        var hits: [String] = []
        for file in files {
            for (i, line) in file.text.components(separatedBy: "\n").enumerated()
            where line.range(of: pattern, options: .regularExpression) != nil
                && !line.trimmingCharacters(in: .whitespaces).hasPrefix("//") {
                hits.append("\(file.name):\(i + 1)")
            }
        }
        return hits
    }

    func testNoLiteralFontSizesInPanelsAndKit() throws {
        let panels = try swiftFiles(under: "iStats/UI/Panels")
        let instrument = try swiftFiles(under: "iStats/UI/Instrument", excluding: ["InstrumentTokens.swift"])
        let hits = offenders(panels + instrument, matching: #"\.system\(size:"#)
        XCTAssertTrue(hits.isEmpty, "Use Instrument.Typography tokens instead of literal sizes: \(hits)")
    }

    func testCutawayReadsTypeFromItsTokens() throws {
        let files = try swiftFiles(under: "iStats/UI/Cutaway")
        XCTAssertTrue(files.contains { $0.name == "CutawayTokens.swift" })
        let views = files.filter { $0.name != "CutawayTokens.swift" }
        let hits = offenders(views, matching: #"\.system\(|\.custom\(|Font\.(largeTitle|title|headline|subheadline|body|callout|footnote|caption)|\.font\(\.(largeTitle|title|headline|subheadline|body|callout|footnote|caption)"#)
        XCTAssertTrue(hits.isEmpty, "Use Cutaway.Typography instead of other fonts: \(hits)")
    }

    /// Gradients and shadows of the drawings belong in `Finish.swift`, where they go into kept images (design.md §4).
    private static let gradientOrShadow =
        #"(?i)gradient\s*\(|\bgradient\s*[:=]\s*(CG|NS|CA)|\.(linear|radial|angular|elliptical|conic)Gradient\b|(CG|NS|CA)Gradient|\.shadow\s*\(|setShadow|NSShadow|shadow(Color|Radius|Opacity|Offset|Path)|\.blur\s*\("#

    func testGradientsAndShadowsStayInTheFinish() throws {
        let files = try swiftFiles(under: "iStats/UI/Cutaway/Drawing", excluding: ["Finish.swift", "ChipPart.swift"])
        XCTAssertTrue(files.contains { $0.name == "LayeredPicture.swift" })
        let hits = offenders(files, matching: Self.gradientOrShadow)
        XCTAssertTrue(hits.isEmpty, "Draw gradients and shadows with a function of Finish.swift: \(hits)")
    }

    /// Open: the live layer of the CPU picture (10.2) makes its own gradient. When it no longer does, this test fails:
    /// then delete it and the exception above.
    func testTheProcessorPictureStillMakesItsOwnGradient() throws {
        let chip = try swiftFiles(under: "iStats/UI/Cutaway/Drawing/Parts").filter { $0.name == "ChipPart.swift" }
        XCTAssertEqual(chip.count, 1)
        XCTExpectFailure("ChipPart.swift makes a gradient outside Finish.swift")
        XCTAssertEqual(offenders(chip, matching: Self.gradientOrShadow), [])
    }

    func testTheGradientLintFindsWhatItShould() {
        let bad = ["LinearGradient(colors: [])", ".fill(.linearGradient(x))", "Painter.gradient(stops)", "context.drawRadialGradient(g)",
                   "let g: CGGradient?", "CAGradientLayer()", ".shadow(radius: 2)", "context.setShadow(offset: o)", "layer.shadowOpacity = 1", ".blur(radius: 3)"]
        let good = ["painter.card(rect, radius: 28, of: .overview)", "static let gradientTop = 22.0", "// a gradient ( in words )", "let cardShadow = 1"]
        XCTAssertEqual(offenders([("bad", bad.joined(separator: "\n"))], matching: Self.gradientOrShadow).count, bad.count)
        XCTAssertEqual(offenders([("good", good.joined(separator: "\n"))], matching: Self.gradientOrShadow), [])
    }

    func testNoStatusThresholdLiteralsInPanels() throws {
        let panels = try swiftFiles(under: "iStats/UI/Panels") + swiftFiles(under: "iStats/UI/Cutaway")
        let hits = offenders(panels, matching: #"(>=|>) ?(90|75|65)(\.0)?\b.*(\.critical|\.warning|\.elevated)"#)
        XCTAssertTrue(hits.isEmpty, "Use StatusThresholds instead of literal cutoffs: \(hits)")
    }

    func testDeletedLegacyTokensStayDeleted() {
        let legacy = repoRoot.appendingPathComponent("iStats/UI/Design/Tokens.swift")
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
    }
}
