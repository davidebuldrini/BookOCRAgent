import Foundation
import ScreenCaptureKit

/// Caches filtered `SCShareableContent` to avoid slow cold-start enumeration after idle.
@MainActor
final class ScreenCaptureContentCache {
    static let shared = ScreenCaptureContentCache()

    private let ttl: TimeInterval = 45
    private var cachedContent: SCShareableContent?
    private var cachedAt: Date?

    private init() {}

    func store(_ content: SCShareableContent) {
        cachedContent = content
        cachedAt = Date()
    }

    func invalidate() {
        cachedContent = nil
        cachedAt = nil
    }

    func prefetch() async {
        do {
            let content = try await Self.fetchFilteredShareableContent()
            store(content)
        } catch {
            invalidate()
        }
    }

    func shareableContent() async throws -> SCShareableContent {
        if let cachedContent, let cachedAt, Date().timeIntervalSince(cachedAt) < ttl {
            return cachedContent
        }
        let content = try await Self.fetchFilteredShareableContent()
        store(content)
        return content
    }

    static func fetchFilteredShareableContent() async throws -> SCShareableContent {
        try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
    }
}
