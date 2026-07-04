import AppKit
import Foundation

enum ControlPanelPositionStore {
    private static let originKey = "com.bookocragent.controlPanelOrigin"

    static func savedOrigin() -> NSPoint? {
        guard let dict = UserDefaults.standard.dictionary(forKey: originKey),
              let x = dict["x"] as? Double,
              let y = dict["y"] as? Double else {
            return nil
        }
        return NSPoint(x: x, y: y)
    }

    static func save(origin: NSPoint) {
        UserDefaults.standard.set(
            ["x": Double(origin.x), "y": Double(origin.y)],
            forKey: originKey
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

    /// Returns a frame on-screen: saved origin if still visible, otherwise bottom-right.
    static func frame(for size: NSSize) -> NSRect {
        let origin = savedOrigin().map(clampToVisibleScreens)
            ?? defaultOrigin(for: size)
        return NSRect(origin: origin, size: size)
    }

    private static func clampToVisibleScreens(_ origin: NSPoint) -> NSPoint {
        let probe = NSRect(origin: origin, size: NSSize(width: 40, height: 40))
        let onScreen = NSScreen.screens.contains { $0.visibleFrame.intersects(probe) }
        guard onScreen else {
            return defaultOrigin(for: NSSize(width: 300, height: 150))
        }
        return origin
    }
}
