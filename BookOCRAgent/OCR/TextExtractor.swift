import CoreGraphics
import Foundation
import Vision

enum TextExtractorError: LocalizedError {
    case noTextFound

    var errorDescription: String? {
        switch self {
        case .noTextFound: return "Nessun testo riconosciuto nell'area."
        }
    }
}

struct OCRConfiguration: Sendable {
    let minimumTextHeight: Float

    var clampedMinimumTextHeight: Float {
        min(max(minimumTextHeight, 0), 1)
    }
}

struct VisionTextObservation: Sendable {
    let text: String
    let boundingBox: CGRect
}

final class TextExtractor: @unchecked Sendable {
    func extractText(from image: CGImage, configuration: OCRConfiguration) async throws -> String {
        let observations = try await extractObservations(from: image, configuration: configuration)
        let lines = observations.map(\.text)
        let text = Self.joinLines(lines)
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw TextExtractorError.noTextFound
        }
        return text
    }

    func extractObservations(
        from image: CGImage,
        configuration: OCRConfiguration
    ) async throws -> [VisionTextObservation] {
        try await withCheckedThrowingContinuation { continuation in
            let request = VNRecognizeTextRequest { request, error in
                if let error {
                    continuation.resume(throwing: error)
                    return
                }

                let observations = request.results as? [VNRecognizedTextObservation] ?? []
                let results = observations.compactMap { observation -> VisionTextObservation? in
                    guard let text = observation.topCandidates(1).first?.string,
                          !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                        return nil
                    }
                    return VisionTextObservation(text: text, boundingBox: observation.boundingBox)
                }

                if results.isEmpty {
                    continuation.resume(throwing: TextExtractorError.noTextFound)
                } else {
                    continuation.resume(returning: results)
                }
            }

            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.minimumTextHeight = configuration.clampedMinimumTextHeight
            request.automaticallyDetectsLanguage = true

            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }

    static func mapBoundingBoxToWindow(_ box: CGRect, region: CGRect) -> CGRect {
        CGRect(
            x: region.minX + box.minX * region.width,
            y: region.minY + box.minY * region.height,
            width: box.width * region.width,
            height: box.height * region.height
        )
    }

    static func joinObservations(
        _ observations: [VisionTextObservation],
        region: CGRect
    ) -> (text: String, items: [VisionDebugItem]) {
        guard !observations.isEmpty else { return ("", []) }

        var paragraphTexts: [String] = []
        var paragraphItemGroups: [[(VisionTextObservation, NSRange)]] = []
        var current = ""
        var currentItems: [(VisionTextObservation, NSRange)] = []

        func commitParagraph() {
            guard !current.isEmpty else { return }
            paragraphTexts.append(current)
            paragraphItemGroups.append(currentItems)
            current = ""
            currentItems = []
        }

        for observation in observations {
            let trimmed = observation.text.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            if current.isEmpty {
                current = trimmed
                currentItems.append((observation, NSRange(location: 0, length: trimmed.count)))
                continue
            }

            switch TextJoiner.boundary(previous: current, next: trimmed) {
            case .dehyphenate:
                if !currentItems.isEmpty {
                    var last = currentItems[currentItems.count - 1]
                    last.1.length -= 1
                    currentItems[currentItems.count - 1] = last
                }
                current.removeLast()
                let start = current.count
                current += trimmed
                currentItems.append((observation, NSRange(location: start, length: trimmed.count)))
            case .space:
                let start = current.count + 1
                current += " " + trimmed
                currentItems.append((observation, NSRange(location: start, length: trimmed.count)))
            case .paragraphBreak:
                commitParagraph()
                current = trimmed
                currentItems = [(observation, NSRange(location: 0, length: trimmed.count))]
            }
        }
        commitParagraph()

        var finalText = ""
        var items: [VisionDebugItem] = []
        for (index, paragraphText) in paragraphTexts.enumerated() {
            if index > 0 {
                finalText += "\n\n"
            }
            let offset = finalText.count
            finalText += paragraphText
            for (observation, range) in paragraphItemGroups[index] {
                items.append(
                    VisionDebugItem(
                        text: observation.text.trimmingCharacters(in: .whitespaces),
                        windowNormalizedBox: mapBoundingBoxToWindow(observation.boundingBox, region: region),
                        textRange: NSRange(location: offset + range.location, length: range.length)
                    )
                )
            }
        }

        return (finalText, items)
    }

    private static func joinLines(_ lines: [String]) -> String {
        guard !lines.isEmpty else { return "" }

        var paragraphs: [String] = []
        var current = ""

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            if current.isEmpty {
                current = trimmed
                continue
            }

            switch TextJoiner.boundary(previous: current, next: trimmed) {
            case .dehyphenate:
                current.removeLast()
                current += trimmed
            case .space:
                current += " " + trimmed
            case .paragraphBreak:
                paragraphs.append(current)
                current = trimmed
            }
        }

        if !current.isEmpty {
            paragraphs.append(current)
        }

        return paragraphs.joined(separator: "\n\n")
    }
}
