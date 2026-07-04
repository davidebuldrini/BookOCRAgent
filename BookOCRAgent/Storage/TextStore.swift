import Foundation

enum TextJoiner {
    enum Boundary {
        /// Previous ends with `-`: remove it and concatenate.
        case dehyphenate
        /// Next starts with lowercase: join with a space.
        case space
        /// New paragraph.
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
}

final class TextStore: @unchecked Sendable {
    private let fileURL: URL
    private let fileHandle: FileHandle?
    private var hasContent = false
    private var lastEndedWithHyphen = false

    init(sessionName: String, outputDirectory: URL) throws {
        try FileManager.default.createDirectory(
            at: outputDirectory,
            withIntermediateDirectories: true
        )

        let sanitized = sessionName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")

        let timestamp = ISO8601DateFormatter().string(from: Date())
        fileURL = outputDirectory.appendingPathComponent("\(sanitized)-\(timestamp).md")

        FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        fileHandle = try FileHandle(forWritingTo: fileURL)
    }

    var outputPath: String { fileURL.path }
    private(set) var savedPageCount = 0

    @discardableResult
    func appendPage(regionTexts: [String]) throws -> Bool {
        let body = regionTexts
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n\n")

        guard !body.isEmpty else { return false }
        guard let fileHandle else { return false }

        let chunk: String
        if !hasContent {
            chunk = body
        } else {
            switch TextJoiner.boundary(
                previous: lastEndedWithHyphen ? "-" : ".",
                next: body
            ) {
            case .dehyphenate:
                let end = try fileHandle.seekToEnd()
                if end > 0 {
                    try fileHandle.seek(toOffset: end - 1)
                }
                chunk = body
            case .space:
                chunk = " " + body
            case .paragraphBreak:
                chunk = "\n\n" + body
            }
        }

        guard let data = chunk.data(using: .utf8) else { return false }
        fileHandle.write(data)
        try fileHandle.synchronize()

        hasContent = true
        lastEndedWithHyphen = body.hasSuffix("-")
        savedPageCount += 1
        return true
    }

    func close() {
        try? fileHandle?.close()
    }
}
