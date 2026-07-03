import CoreGraphics
import Foundation
import ScreenCaptureKit

enum CaptureError: LocalizedError {
    case captureFailed
    case invalidCrop

    var errorDescription: String? {
        switch self {
        case .captureFailed: return "Cattura schermo fallita."
        case .invalidCrop: return "Area di ritaglio non valida."
        }
    }
}

final class CaptureService: @unchecked Sendable {
    func captureWindow(_ window: SCWindow, excluding: [SCWindow] = []) async throws -> CGImage {
        let filter = SCContentFilter(desktopIndependentWindow: window)
        let config = SCStreamConfiguration()
        config.width = Int(window.frame.width) * 2
        config.height = Int(window.frame.height) * 2
        config.showsCursor = false
        config.scalesToFit = false
        config.captureResolution = .best

        let image = try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: config
        )
        return image
    }

    func crop(image: CGImage, normalizedRect: CGRect) throws -> CGImage {
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)

        let pixelRect = CGRect(
            x: normalizedRect.origin.x * width,
            y: (1.0 - normalizedRect.origin.y - normalizedRect.height) * height,
            width: normalizedRect.width * width,
            height: normalizedRect.height * height
        ).integral

        guard pixelRect.width > 1, pixelRect.height > 1,
              let cropped = image.cropping(to: pixelRect) else {
            throw CaptureError.invalidCrop
        }
        return cropped
    }
}
