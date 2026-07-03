import AppKit
import SwiftUI

@main
struct BookOCRAgentApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        MenuBarExtra("BookOCR", systemImage: "book.pages") {
            MenuBarView(appState: appState)
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?

    private var optionsWindow: NSWindow?

    private let permissions = PermissionManager.shared

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        NSApp.setActivationPolicy(.accessory)
        prefetchIfPermitted()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { @MainActor in
            await AppState.current?.refreshPermissionStatus()
        }
    }

    private func prefetchIfPermitted() {
        Task { @MainActor in
            if await permissions.checkScreenRecordingPermission() {
                await ScreenCaptureContentCache.shared.prefetch()
            }
            await AppState.current?.refreshPermissionStatus()
        }
    }

    func openOptions(profileStore: ProfileStore) {
        if let optionsWindow {
            AppWindowPresenter.bringToFront(optionsWindow)
            return
        }

        let view = NavigationStack {
            OptionsView(profileStore: profileStore) { [weak self] in
                self?.closeOptions()
            }
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 360),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "Opzioni"
        window.contentView = NSHostingView(rootView: view)
        optionsWindow = window
        AppWindowPresenter.bringToFront(window)
    }

    func closeOptions() {
        optionsWindow?.close()
        optionsWindow = nil
    }
}
