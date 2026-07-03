import AppKit
import SwiftUI

@MainActor
enum AppWindowPresenter {
    static func configureFloating(_ window: NSWindow) {
        window.level = .floating
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
    }

    static func bringToFront(_ window: NSWindow) {
        configureFloating(window)
        window.center()
        window.orderFrontRegardless()
        window.makeKey()
        NSApp.activate(ignoringOtherApps: true)
    }
}
