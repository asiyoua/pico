import XCTest

@testable import Pico

final class ProtectedTermTests: XCTestCase {
    func testUppercaseTermDoesNotCatchTheLowercaseWord() {
        let hits = ProtectedTermMatcher.hits(in: "a swift reply uses Swift", terms: ["Swift"])
        XCTAssertEqual(hits.map(\.text), ["Swift"])
    }

    func testLowercaseTermKeepsTheSpellingInTheSentence() {
        let hits = ProtectedTermMatcher.hits(in: "用 Llama.cpp 跑", terms: ["llama.cpp"])
        XCTAssertEqual(hits.map(\.text), ["Llama.cpp"])
    }

    func testMaskRoundTripsAndStitchRepairsADroppedMarker() async throws {
        let text = "用 llama.cpp 跑"
        let hits = ProtectedTermMatcher.hits(in: text, terms: ["llama.cpp"])
        let masked = ProtectedTermShield.mask(text, hits: hits)
        let restored = ProtectedTermShield.restore("译 ⟦0⟧ 完", originals: masked.originals)
        XCTAssertEqual(restored, "译 llama.cpp 完")

        let stitched = try await ProtectedTermShield.preserving(text, terms: ["llama.cpp"]) { piece in
            piece.contains("⟦") ? "丢掉了" : "[\(piece)]"
        }
        XCTAssertEqual(stitched, "[用] llama.cpp [跑]")
    }

    func testFallbackKeepsWordBoundariesWhenEngineTrimsWhitespace() async throws {
        let result = try await ProtectedTermShield.preserving("use Swift today", terms: ["Swift"]) { piece in
            piece.contains("⟦") ? "missing marker" : piece.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        XCTAssertEqual(result, "use Swift today")
    }

    func testLiteralPlaceholderAndMultilineSpacingArePreserved() async throws {
        let text = "⟦0⟧  Swift\n\tand Pico"
        let result = try await ProtectedTermShield.preserving(text, terms: ["Swift", "Pico"]) {
            $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        XCTAssertEqual(result, text)
    }

    func testImportAppendsNewTermsAndSkipsDuplicates() {
        let merged = ProtectedTermList.merge(existing: "Pico\nSwift", imported: "Swift\n# 注释\nllama.cpp\nPico")
        XCTAssertEqual(ProtectedTermList.parse(merged), ["Pico", "Swift", "llama.cpp"])
    }
}
