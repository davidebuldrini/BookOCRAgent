import CoreGraphics
import Foundation

struct OCRRegion: Identifiable, Codable, Equatable {
    let id: UUID
    var order: Int
    var normalizedRect: CodableRect

    /// Default selection covering most of the source window.
    static let defaultRect = CGRect(x: 0.05, y: 0.05, width: 0.9, height: 0.9)

    static var `default`: OCRRegion {
        OCRRegion(order: 1, normalizedRect: defaultRect)
    }

    init(id: UUID = UUID(), order: Int, normalizedRect: CGRect) {
        self.id = id
        self.order = order
        self.normalizedRect = CodableRect(rect: normalizedRect)
    }

    var rect: CGRect { normalizedRect.cgRect }
}

struct CodableRect: Codable, Equatable {
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat

    init(rect: CGRect) {
        x = rect.origin.x
        y = rect.origin.y
        width = rect.size.width
        height = rect.size.height
    }

    var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }
}
