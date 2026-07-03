import CoreGraphics
import Foundation

struct OCRRegion: Identifiable, Codable, Equatable {
    let id: UUID
    var order: Int
    var normalizedRect: CodableRect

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
