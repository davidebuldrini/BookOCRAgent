import AppKit
import CoreGraphics
import Foundation
import ScreenCaptureKit

struct WindowInfo: Identifiable, Equatable {
    let id: UInt32
    let title: String
    let bundleID: String?
    let frame: CGRect
    let scWindow: SCWindow

    var displayName: String {
        if title.isEmpty {
            return bundleID ?? "Finestra \(id)"
        }
        return title
    }
}

enum WindowResolverError: LocalizedError {
    case noWindows
    case windowNotFound
    case permissionDenied
    case noFrontmostWindow

    var errorDescription: String? {
        switch self {
        case .noWindows: return "Nessuna finestra disponibile."
        case .windowNotFound: return "Finestra target non trovata."
        case .permissionDenied: return "Permesso Registrazione schermo mancante."
        case .noFrontmostWindow: return "Nessuna finestra attiva trovata."
        }
    }
}

@MainActor
final class WindowResolver {
    private let permissions: PermissionManager
    private let contentCache: ScreenCaptureContentCache

    init(
        permissions: PermissionManager = .shared,
        contentCache: ScreenCaptureContentCache = .shared
    ) {
        self.permissions = permissions
        self.contentCache = contentCache
    }

    func listWindows() async throws -> [WindowInfo] {
        guard await permissions.ensureScreenRecordingPermission() else {
            throw WindowResolverError.permissionDenied
        }

        let content = try await contentCache.shareableContent()

        return content.windows
            .filter { window in
                window.frame.width > 100 && window.frame.height > 100
            }
            .map { window in
                WindowInfo(
                    id: window.windowID,
                    title: window.title ?? "",
                    bundleID: window.owningApplication?.bundleIdentifier,
                    frame: window.frame,
                    scWindow: window
                )
            }
            .sorted { $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending }
    }

    func resolveFrontmost(excludingOwnApp: Bool = true) async throws -> WindowInfo {
        let windows = try await listWindows()
        let ownBundleID = Bundle.main.bundleIdentifier

        let eligible = windows.filter { window in
            if excludingOwnApp, let ownBundleID, window.bundleID == ownBundleID {
                return false
            }
            return true
        }

        guard !eligible.isEmpty else {
            throw WindowResolverError.noFrontmostWindow
        }

        let eligibleByID = Dictionary(uniqueKeysWithValues: eligible.map { ($0.id, $0) })

        for windowID in Self.frontmostWindowIDs() {
            if let match = eligibleByID[windowID] {
                return match
            }
        }

        throw WindowResolverError.noFrontmostWindow
    }

    func resolve(profile: ReaderProfile) async throws -> WindowInfo {
        let windows = try await listWindows()

        if let targetID = profile.targetWindowID,
           let match = windows.first(where: { $0.id == targetID }) {
            return match
        }

        if let bundleID = profile.targetWindowBundleID,
           let match = windows.first(where: { $0.bundleID == bundleID }) {
            return match
        }

        if let title = profile.targetWindowTitle, !title.isEmpty,
           let match = windows.first(where: { $0.title.localizedCaseInsensitiveContains(title) }) {
            return match
        }

        throw WindowResolverError.windowNotFound
    }

    static func apply(window: WindowInfo, to profile: inout ReaderProfile) {
        profile.targetWindowID = window.id
        profile.targetWindowBundleID = window.bundleID
        profile.targetWindowTitle = window.title
    }

    static func frontmostWindowIDs() -> [UInt32] {
        onScreenWindowIDs()
    }

    /// Layer-0 on-screen windows, front-to-back.
    static func onScreenWindowIDs() -> [UInt32] {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements],
            kCGNullWindowID
        ) as? [[String: Any]] else {
            return []
        }

        return list.compactMap { info -> UInt32? in
            guard let layer = info[kCGWindowLayer as String] as? Int, layer == 0 else {
                return nil
            }
            return info[kCGWindowNumber as String] as? UInt32
        }
    }
}
