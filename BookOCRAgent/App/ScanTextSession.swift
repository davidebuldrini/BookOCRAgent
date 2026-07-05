import AppKit
import Foundation
import UniformTypeIdentifiers

enum TextJoiner {
    enum Boundary {
        case dehyphenate
        case space
        case paragraphBreak
    }

    static func boundary(previous: String, next: String) -> Boundary {
        if previous.hasSuffix("-") {
            return .dehyphenate
        }
        if next.first?.isLowercase == true {
            return .space
        }
        return .paragraphBreak
    }

    static func append(previous: String, body: String) -> String {
        guard !previous.isEmpty else { return body }

        switch boundary(previous: previous, next: body) {
        case .dehyphenate:
            var trimmed = previous
            if trimmed.hasSuffix("-") {
                trimmed.removeLast()
            }
            return trimmed + body
        case .space:
            return previous + " " + body
        case .paragraphBreak:
            return previous + "\n\n" + body
        }
    }

    static func bodyStartIndex(previous: String, body: String) -> Int {
        guard !previous.isEmpty else { return 0 }

        switch boundary(previous: previous, next: body) {
        case .dehyphenate:
            return previous.count - 1
        case .space:
            return previous.count + 1
        case .paragraphBreak:
            return previous.count + 2
        }
    }
}

struct LastScanResult: Sendable {
    let windowFrame: CGRect
    let items: [VisionDebugItem]
}

@MainActor
final class ScanTextSession: ObservableObject {
    @Published var text = ""
    @Published private(set) var pageCount = 0
    @Published private(set) var lastScan: LastScanResult?

    var onClear: (() -> Void)?
    var onLastScanUpdated: ((LastScanResult) -> Void)?

    private static let lastSaveDirectoryKey = "com.bookocragent.scanTextLastSaveDirectory"

    @discardableResult
    func appendPage(regionTexts: [String]) -> Bool {
        let body = regionTexts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")

        guard !body.isEmpty else { return false }

        text = TextJoiner.append(previous: text, body: body)
        pageCount += 1
        return true
    }

    func updateLastScan(windowFrame: CGRect, items: [VisionDebugItem]) {
        let result = LastScanResult(windowFrame: windowFrame, items: items)
        lastScan = result
        onLastScanUpdated?(result)
    }

    func clearLastScan() {
        lastScan = nil
    }

    func invalidateTextRanges() {
        guard let scan = lastScan else { return }
        let cleared = scan.items.map { $0.clearingTextRange() }
        lastScan = LastScanResult(windowFrame: scan.windowFrame, items: cleared)
        onLastScanUpdated?(lastScan!)
    }

    func clear() {
        text = ""
        pageCount = 0
        lastScan = nil
        onClear?()
    }

    func saveToDisk(suggestedName: String = "scansione.txt") {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = sanitizedFileName(suggestedName)

        if let lastDir = Self.lastSaveDirectory() {
            panel.directoryURL = lastDir
        }

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            Self.saveLastDirectory(url.deletingLastPathComponent())
        } catch {
            let alert = NSAlert()
            alert.messageText = "Impossibile salvare il file"
            alert.informativeText = error.localizedDescription
            alert.alertStyle = .warning
            alert.runModal()
        }
    }

    private func sanitizedFileName(_ name: String) -> String {
        let base = name
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        return base.hasSuffix(".txt") ? base : base + ".txt"
    }

    private static func lastSaveDirectory() -> URL? {
        guard let path = UserDefaults.standard.string(forKey: lastSaveDirectoryKey) else {
            return nil
        }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    private static func saveLastDirectory(_ url: URL) {
        UserDefaults.standard.set(url.path, forKey: lastSaveDirectoryKey)
    }
}
