import Foundation

enum EndReason: Equatable {
    case duplicatePage
    case maxPagesReached
    case windowClosed
}

enum PageObservation: Equatable {
    case newPage
    case duplicate(attempt: Int)
    case end(EndReason)
}

final class EndDetector: @unchecked Sendable {
    static let duplicateThreshold = 3
    static let similarityThreshold = 0.85
    static let prefixLengthRatioThreshold = 0.80

    private var lastPageNormalized: String?
    private var pageCount = 0
    private var consecutiveDuplicates = 0
    let maxPages: Int

    init(maxPages: Int = 5000) {
        self.maxPages = maxPages
    }

    func reset() {
        lastPageNormalized = nil
        pageCount = 0
        consecutiveDuplicates = 0
    }

    func recordPage(_ text: String) -> PageObservation {
        pageCount += 1

        if pageCount >= maxPages {
            return .end(.maxPagesReached)
        }

        let normalized = Self.normalize(text)

        if let lastPageNormalized, Self.isSimilar(normalized, lastPageNormalized) {
            consecutiveDuplicates += 1
            if consecutiveDuplicates >= Self.duplicateThreshold {
                return .end(.duplicatePage)
            }
            return .duplicate(attempt: consecutiveDuplicates)
        }

        consecutiveDuplicates = 0
        lastPageNormalized = normalized
        return .newPage
    }

    static func normalize(_ text: String) -> String {
        let stripped = text.lowercased().unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) || scalar == " " {
                return Character(scalar)
            }
            return " "
        }

        return String(stripped)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    static func isSimilar(_ a: String, _ b: String) -> Bool {
        guard !a.isEmpty, !b.isEmpty else {
            return a == b
        }

        if a == b {
            return true
        }

        let wordsA = Set(a.split(separator: " ").map(String.init))
        let wordsB = Set(b.split(separator: " ").map(String.init))
        guard !wordsA.isEmpty, !wordsB.isEmpty else {
            return false
        }

        let intersection = wordsA.intersection(wordsB).count
        let union = wordsA.union(wordsB).count
        let jaccard = Double(intersection) / Double(union)
        if jaccard >= similarityThreshold {
            return true
        }

        let shorter = a.count <= b.count ? a : b
        let longer = a.count <= b.count ? b : a
        let lengthRatio = Double(shorter.count) / Double(longer.count)
        if lengthRatio >= prefixLengthRatioThreshold {
            if longer.hasPrefix(shorter) || longer.hasSuffix(shorter) {
                return true
            }
        }

        return false
    }
}
