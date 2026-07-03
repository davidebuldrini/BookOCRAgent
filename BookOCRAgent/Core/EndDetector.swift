import CryptoKit
import Foundation

enum EndReason: Equatable {
    case duplicatePage
    case maxPagesReached
    case windowClosed
}

final class EndDetector: @unchecked Sendable {
    private var lastPageHash: String?
    private var pageCount = 0
    let maxPages: Int

    init(maxPages: Int = 5000) {
        self.maxPages = maxPages
    }

    func reset() {
        lastPageHash = nil
        pageCount = 0
    }

    func recordPage(_ text: String) -> EndReason? {
        pageCount += 1

        if pageCount >= maxPages {
            return .maxPagesReached
        }

        let normalized = text
            .lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()

        let hash = SHA256.hash(data: Data(normalized.utf8))
            .compactMap { String(format: "%02x", $0) }
            .joined()

        if let lastPageHash, lastPageHash == hash, normalized.count > 20 {
            return .duplicatePage
        }

        lastPageHash = hash
        return nil
    }
}
