import AppKit
import Foundation

enum ControlPanelPositionStore {
    private static let frameKey = "com.bookocragent.controlPanelFrame"
    private static let legacyOriginKey = "com.bookocragent.controlPanelOrigin"
    private static let legacyScanTextFrameKey = "com.bookocragent.scanTextPanelFrame"

    static let minSize = NSSize(width: 280, height: 400)
    static let toolbarMinSize = NSSize(width: 280, height: 220)
    static let defaultSize = NSSize(width: 420, height: 560)
    static let optionsWidth: CGFloat = 280

    static func savedFrame() -> NSRect? {
        if let frame = frameFromUserDefaults(key: frameKey) {
            return clampToVisibleScreens(frame)
        }

        if let legacy = legacySavedFrame() {
            return clampToVisibleScreens(legacy)
        }

        return nil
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

    static func defaultOrigin(for size: NSSize) -> NSPoint {
        let screen = NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let margin: CGFloat = 16
        return NSPoint(
            x: screen.maxX - size.width - margin,
            y: screen.minY + margin
        )
    }

    /// Returns a frame on-screen: saved frame if still visible, otherwise bottom-right default.
    static func frame(for size: NSSize? = nil) -> NSRect {
        if let saved = savedFrame() {
            if let size {
                var frame = saved
                frame.size = normalizedSize(size)
                return clampToVisibleScreens(frame) ?? defaultFrame(for: normalizedSize(size))
            }
            return saved
        }
        let targetSize = normalizedSize(size ?? defaultSize)
        return defaultFrame(for: targetSize)
    }

    private static func defaultFrame(for size: NSSize) -> NSRect {
        NSRect(origin: defaultOrigin(for: size), size: size)
    }

    private static func normalizedSize(_ size: NSSize) -> NSSize {
        NSSize(
            width: max(size.width, minSize.width),
            height: max(size.height, minSize.height)
        )
    }

    private static func legacySavedFrame() -> NSRect? {
        if let scanText = frameFromUserDefaults(key: legacyScanTextFrameKey) {
            return scanText
        }

        guard let dict = UserDefaults.standard.dictionary(forKey: legacyOriginKey),
              let x = dict["x"] as? Double,
              let y = dict["y"] as? Double else {
            return nil
        }

        return NSRect(
            origin: NSPoint(x: x, y: y),
            size: defaultSize
        )
    }

    private static func frameFromUserDefaults(key: String) -> NSRect? {
        guard let dict = UserDefaults.standard.dictionary(forKey: key),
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

    private static func clampToVisibleScreens(_ frame: NSRect) -> NSRect? {
        let onScreen = NSScreen.screens.contains { $0.visibleFrame.intersects(frame) }
        guard onScreen else { return nil }

        var clamped = frame
        clamped.size = normalizedSize(clamped.size)
        return clamped
    }
}
