import XCTest
@testable import OpenUsage

/// Regression coverage for the model ids Antigravity actually logs (census of a live
/// `~/.gemini/antigravity*` store, Dec 2026). These flagged the unknown-model warning
/// despite being published models with known rates.
final class AntigravityCensusPricingTests: XCTestCase {
    // The full shipped fixture: supplement + both bundled snapshots, the way production resolves.
    private let pricing = TestPricing.bundled

    func testGemini4NeonVariantsPriceAtGoogleRates() {
        let expected = ModelRates(
            inputPerMillion: 3, outputPerMillion: 15,
            cacheWritePerMillion: 3, cacheReadPerMillion: 0.15
        )
        for model in [
            "gemini-4-neon", "gemini-4-neon-low", "gemini-4-neon-medium",
            "gemini-4-neon-high", "gemini-4-neon-xhigh"
        ] {
            XCTAssertEqual(pricing.resolve(model: model), expected, model)
            XCTAssertEqual(pricing.familyName(for: model, stripping: ["-preview"]), "gemini-4-neon", model)
        }
    }

    func testGemini4HydrogenTieredAndSonarVariantsPriceAtGoogleRates() {
        let expected = ModelRates(
            inputPerMillion: 1.5, outputPerMillion: 7.5,
            cacheWritePerMillion: 1.5, cacheReadPerMillion: 0.075
        )
        for model in [
            "gemini-4-hydrogen", "gemini-4-hydrogen-tiered",
            "gemini-4-hydrogen-tiered-high", "gemini-4-hydrogen-tiered-xhigh",
            "gemini-4-hydrogen-tiered-xhighz", "gemini-4-hydrogen-sonar"
        ] {
            XCTAssertEqual(pricing.resolve(model: model), expected, model)
            XCTAssertEqual(pricing.familyName(for: model, stripping: ["-preview"]), "gemini-4-hydrogen", model)
        }
    }

    func testGpt61TerraPricesAtMicrosoftRates() {
        let expected = ModelRates(
            inputPerMillion: 1, outputPerMillion: 5,
            cacheWritePerMillion: 1.25, cacheReadPerMillion: 0.05
        )
        XCTAssertEqual(pricing.resolve(model: "gpt-6.1-terra"), expected)
        XCTAssertEqual(pricing.resolve(model: "gpt-6.1-terra-high"), expected)
    }

    func testGemini35FlashLitePricesAtGoogleRates() {
        let expected = ModelRates(
            inputPerMillion: 0.3, outputPerMillion: 2.5,
            cacheWritePerMillion: 0.3, cacheReadPerMillion: 0.03
        )
        XCTAssertEqual(pricing.resolve(model: "gemini-3.5-flash-lite"), expected)
    }

    func testFamilyFirstClaudeIdsResolve() {
        // Antigravity logs both claude-4.6-opus-high (version-first, long covered) and
        // claude-opus-4-6-thinking (family-first). Both must price.
        XCTAssertNotNil(pricing.resolve(model: "claude-opus-4-6-thinking"))
        XCTAssertNotNil(pricing.resolve(model: "claude-opus-5-5-high-fast"))
        XCTAssertEqual(pricing.supplement.canonicalName(for: "claude-opus-5-5-high-fast"), "claude-opus-5-5-fast")
        XCTAssertEqual(pricing.supplement.canonicalName(for: "claude-opus-4-6-thinking"), "claude-opus-4-6")
    }

    func testRemainingCensusModelsPriceThroughTheBundledCatalogs() {
        // High-volume ids from the same census that existing rules and the refreshed
        // snapshots already cover — pinned here so a future snapshot regen can't silently drop them.
        for model in [
            "gpt-5.5", "gpt-6-luna", "gemini-3-flash-a",
            "gemini-3.7-flash", "gemini-3.8-flash", "gemini-4-argon"
        ] {
            XCTAssertNotNil(pricing.resolve(model: model), model)
        }
    }

    func testNoiseArtifactsAreDroppedFromCandidates() {
        XCTAssertEqual(AntigravityDbUsageScanner.modelCandidates(id: "claude.md", label: nil), [])
        XCTAssertEqual(AntigravityDbUsageScanner.modelCandidates(id: nil, label: "gpt.com"), [])
        // Real model ids survive; a noise label never hides a priceable id.
        XCTAssertEqual(
            AntigravityDbUsageScanner.modelCandidates(id: "gemini-4-neon", label: "claude.md"),
            ["gemini-4-neon"]
        )
    }
}
