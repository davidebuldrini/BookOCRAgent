import Foundation

final class TextStore: @unchecked Sendable {
    private let fileURL: URL
    private let fileHandle: FileHandle?
    private var pageCount = 0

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

    func appendPage(regionTexts: [String]) throws {
        pageCount += 1
        let header = "\n--- Pagina \(pageCount) ---\n\n"
        let body = regionTexts.joined(separator: "\n\n")
        let chunk = header + body + "\n"

        guard let data = chunk.data(using: .utf8) else { return }
        fileHandle?.write(data)
        try fileHandle?.synchronize()
    }

    func close() {
        try? fileHandle?.close()
    }
}
