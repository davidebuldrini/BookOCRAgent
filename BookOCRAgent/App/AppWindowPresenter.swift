import AppKit
import SwiftUI

@MainActor
enum AppWindowPresenter {
    /// Region / Vision overlays sit at `.floating`. Chrome UI must stay above them.
    static let chromeWindowLevel = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 2)

    static func configureFloating(_ window: NSWindow) {
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
    }

    static func configureChromePanel(_ panel: NSPanel) {
        panel.level = chromeWindowLevel
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .stationary]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = false
    }

    static func bringToFront(_ window: NSWindow) {
        configureFloating(window)
        window.center()
        window.orderFrontRegardless()
        window.makeKey()
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Shows a chrome panel (control box, preview) above overlays and other apps.
    static func showChromePanel(_ panel: NSPanel, position: NSPoint? = nil, takeFocus: Bool = false) {
        configureChromePanel(panel)
        if let position {
            var frame = panel.frame
            frame.origin = position
            panel.setFrame(frame, display: false)
        }
        if takeFocus {
            NSApp.activate(ignoringOtherApps: true)
            panel.makeKeyAndOrderFront(nil)
        } else {
            panel.orderFrontRegardless()
        }
    }

    /// Re-assert chrome panels above content overlays after overlays refresh.
    static func raiseChromePanels(_ panels: [NSPanel?]) {
        for panel in panels {
            guard let panel, panel.isVisible else { continue }
            panel.level = chromeWindowLevel
            panel.orderFrontRegardless()
        }
    }
}
