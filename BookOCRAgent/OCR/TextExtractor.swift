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
    let languages: [String]
    let sensitivity: Double

    var minimumTextHeight: Float {
        Self.minimumTextHeight(for: sensitivity)
    }

    static func minimumTextHeight(for sensitivity: Double) -> Float {
        let clamped = min(max(sensitivity, 0), 1)
        let low: Float = 0.05
        let standard: Float = 0.03125
        let high: Float = 0.005

        if clamped <= 0.5 {
            let t = Float(clamped / 0.5)
            return low + t * (standard - low)
        }

        let t = Float((clamped - 0.5) / 0.5)
        return standard + t * (high - standard)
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
            request.recognitionLanguages = configuration.languages
            request.minimumTextHeight = configuration.minimumTextHeight
            request.automaticallyDetectsLanguage = configuration.languages.count > 1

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

    private static func joinLines(_ lines: [String]) -> String {
        guard !lines.isEmpty else { return "" }

        var paragraphs: [String] = []
        var current = ""

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            if current.isEmpty {
                current = trimmed
            } else if trimmed.first?.isLowercase == true || current.hasSuffix("-") {
                if current.hasSuffix("-") {
                    current.removeLast()
                    current += trimmed
                } else {
                    current += " " + trimmed
                }
            } else {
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
