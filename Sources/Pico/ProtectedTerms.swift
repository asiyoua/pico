import Foundation

/// Words that stay as written. Built-in names ship with the app; the user
/// can edit that list and import more, one term per line.
enum ProtectedTermList {
    static let builtIn = [
        "Pico",
        "macOS",
        "iOS",
        "iPadOS",
        "watchOS",
        "GitHub",
        "Xcode",
        "SwiftUI",
        "Swift",
        "Python",
        "JavaScript",
        "TypeScript",
        "llama.cpp",
        "PyTorch",
        "CUDA",
        "JSON",
        "Markdown",
        "SQLite",
        "API",
        "URL",
    ]

    static var builtInText: String { builtIn.joined(separator: "\n") }

    static func parse(_ text: String) -> [String] {
        var terms: [String] = []
        var seen = Set<String>()
        for line in text.split(whereSeparator: \.isNewline) {
            let term = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard term.count >= 2, !term.hasPrefix("#") else { continue }
            guard seen.insert(matchKey(term)).inserted else { continue }
            terms.append(term)
        }
        return terms
    }

    static func merge(existing: String, imported: String) -> String {
        var terms = parse(existing)
        var seen = Set(terms.map(matchKey))
        for term in parse(imported) where seen.insert(matchKey(term)).inserted {
            terms.append(term)
        }
        return terms.joined(separator: "\n")
    }

    /// Terms with an uppercase letter match exactly. All-lowercase terms
    /// also match other casings, and the original spelling is what stays.
    static func matchKey(_ term: String) -> String {
        term.contains(where: \.isUppercase) ? "case:\(term)" : "fold:\(term.lowercased())"
    }
}

struct ProtectedTermHit: Equatable {
    var range: Range<String.Index>
    var text: String
}

enum ProtectedTermMatcher {
    static func hits(in text: String, terms: [String]) -> [ProtectedTermHit] {
        let ordered = terms
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 }
            .sorted { $0.count > $1.count }
        let nsText = text as NSString
        var covered: [Range<String.Index>] = []
        var found: [ProtectedTermHit] = []
        for term in ordered {
            let options: NSString.CompareOptions = term.contains(where: \.isUppercase) ? [] : [.caseInsensitive]
            var search = NSRange(location: 0, length: nsText.length)
            while search.length > 0 {
                let foundRange = nsText.range(of: term, options: options, range: search)
                if foundRange.location == NSNotFound { break }
                if let range = Range(foundRange, in: text),
                    isBoundary(text, range: range),
                    !covered.contains(where: { $0.overlaps(range) }) {
                    covered.append(range)
                    found.append(ProtectedTermHit(range: range, text: String(text[range])))
                }
                let next = foundRange.location + max(foundRange.length, 1)
                if next >= nsText.length { break }
                search = NSRange(location: next, length: nsText.length - next)
            }
        }
        return found.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    static func spans(in text: String, terms: [String]) -> [Range<String.Index>] {
        hits(in: text, terms: terms).map(\.range)
    }

    /// ASCII letters, digits and underscore stick to a term. CJK and
    /// punctuation are edges, so `API接口` still protects `API`.
    private static func isBoundary(_ text: String, range: Range<String.Index>) -> Bool {
        if range.lowerBound > text.startIndex {
            let previous = text[text.index(before: range.lowerBound)]
            if isTokenCharacter(previous) { return false }
        }
        if range.upperBound < text.endIndex, isTokenCharacter(text[range.upperBound]) { return false }
        return true
    }

    private static func isTokenCharacter(_ character: Character) -> Bool {
        guard character.unicodeScalars.count == 1, let value = character.unicodeScalars.first?.value else {
            return false
        }
        return (48...57).contains(value) || (65...90).contains(value) || (97...122).contains(value) || value == 95
    }
}

enum ProtectedTermShield {
    private static func token(_ index: Int) -> String { "⟦\(index)⟧" }

    static func mask(_ text: String, hits: [ProtectedTermHit]) -> (masked: String, originals: [String]) {
        var masked = ""
        var originals: [String] = []
        var cursor = text.startIndex
        for hit in hits {
            masked += text[cursor..<hit.range.lowerBound]
            masked += token(originals.count)
            originals.append(hit.text)
            cursor = hit.range.upperBound
        }
        masked += text[cursor...]
        return (masked, originals)
    }

    static func restore(_ translated: String, originals: [String]) -> String? {
        var output = translated
        for (index, original) in originals.enumerated() {
            let marker = token(index)
            guard output.contains(marker) else { return nil }
            output = output.replacingOccurrences(of: marker, with: original)
        }
        return output
    }

    static func preserving(
        _ text: String,
        terms: [String],
        translate: @Sendable (String) async throws -> String
    ) async throws -> String {
        let hits = ProtectedTermMatcher.hits(in: text, terms: terms)
        guard !hits.isEmpty else { return try await translate(text) }
        // Literal placeholders in the original must survive a round trip.
        if text.contains("⟦") { return try await stitch(text, hits: hits, translate: translate) }
        let masked = mask(text, hits: hits)
        let translated = try await translate(masked.masked)
        if let restored = restore(translated, originals: masked.originals) {
            return restored
        }
        return try await stitch(text, hits: hits, translate: translate)
    }

    private static func stitch(
        _ text: String,
        hits: [ProtectedTermHit],
        translate: @Sendable (String) async throws -> String
    ) async throws -> String {
        var output = ""
        var cursor = text.startIndex
        for hit in hits {
            output += try await translateGap(String(text[cursor..<hit.range.lowerBound]), translate: translate)
            output += hit.text
            cursor = hit.range.upperBound
        }
        output += try await translateGap(String(text[cursor...]), translate: translate)
        return output
    }

    private static func translateGap(
        _ gap: String,
        translate: @Sendable (String) async throws -> String
    ) async throws -> String {
        guard let start = gap.firstIndex(where: { !$0.isWhitespace }),
            let last = gap.lastIndex(where: { !$0.isWhitespace }) else { return gap }
        try Task.checkCancellation()
        // The API trims its output. Keep separators outside the translation.
        let end = gap.index(after: last)
        let translated = try await translate(String(gap[start..<end]))
        return String(gap[..<start]) + translated + String(gap[end...])
    }
}
