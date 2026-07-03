import CryptoKit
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

    private var lastPageHash: String?
    private var pageCount = 0
    private var consecutiveDuplicates = 0
    let maxPages: Int

    init(maxPages: Int = 5000) {
        self.maxPages = maxPages
    }

    func reset() {
        lastPageHash = nil
        pageCount = 0
        consecutiveDuplicates = 0
    }

    func recordPage(_ text: String) -> PageObservation {
        pageCount += 1

        if pageCount >= maxPages {
            return .end(.maxPagesReached)
        }

        let normalized = text
            .lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()

        let hash = SHA256.hash(data: Data(normalized.utf8))
            .compactMap { String(format: "%02x", $0) }
            .joined()

        if let lastPageHash, lastPageHash == hash, normalized.count > 20 {
            consecutiveDuplicates += 1
            if consecutiveDuplicates >= Self.duplicateThreshold {
                return .end(.duplicatePage)
            }
            return .duplicate(attempt: consecutiveDuplicates)
        }

        consecutiveDuplicates = 0
        lastPageHash = hash
        return .newPage
    }
}
