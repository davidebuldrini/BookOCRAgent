import AppKit
import Foundation

enum VisionDebugPreviewFrameStore {
    private static let frameKey = "com.bookocragent.visionDebugPreviewFrame"
    private static let defaultSize = NSSize(width: 340, height: 480)
    static let minSize = NSSize(width: 260, height: 200)

    static func savedFrame() -> NSRect? {
        guard let dict = UserDefaults.standard.dictionary(forKey: frameKey),
              let x = dict["x"] as? Double,
              let y = dict["y"] as? Double,
              let width = dict["width"] as? Double,
              let height = dict["height"] as? Double,
              width >= Double(minSize.width),
              height >= Double(minSize.height) else {
            return nil
        }
        return NSRect(x: x, y: y, width: width, height: height)
    }

    static func save(frame: NSRect) {
        UserDefaults.standard.set(
            [
                "x": Double(frame.origin.x),
                "y": Double(frame.origin.y),
                "width": Double(frame.size.width),
                "height": Double(frame.size.height),
            ],
            forKey: frameKey
        )
    }

    /// Saved frame if still on-screen; otherwise default placement beside the reader window.
    static func frame(beside windowFrame: CGRect) -> NSRect {
        if let saved = savedFrame(), let clamped = clampToVisibleScreens(saved) {
            return clamped
        }
        return defaultFrame(beside: windowFrame)
    }

    static func defaultFrame(beside windowFrame: CGRect) -> NSRect {
        let panelWidth = defaultSize.width
        let panelHeight = min(max(windowFrame.height, 280), 900)
        let gap: CGFloat = 12
        let screen = NSScreen.screens.first { $0.frame.intersects(windowFrame) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? windowFrame

        var originX = windowFrame.maxX + gap
        if originX + panelWidth > visible.maxX {
            originX = windowFrame.minX - panelWidth - gap
        }
        if originX < visible.minX {
            originX = visible.minX + gap
        }

        var originY = windowFrame.midY - panelHeight / 2
        originY = min(max(originY, visible.minY + gap), visible.maxY - panelHeight - gap)

        return NSRect(x: originX, y: originY, width: panelWidth, height: panelHeight)
    }

    private static func clampToVisibleScreens(_ frame: NSRect) -> NSRect? {
        let onScreen = NSScreen.screens.contains { $0.visibleFrame.intersects(frame) }
        guard onScreen else { return nil }

        var clamped = frame
        clamped.size.width = max(clamped.size.width, minSize.width)
        clamped.size.height = max(clamped.size.height, minSize.height)
        return clamped
    }
}
