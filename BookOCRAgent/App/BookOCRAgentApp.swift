import AppKit
import SwiftUI

@main
struct BookOCRAgentApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        MenuBarExtra("BookOCR", systemImage: "book.pages") {
            MenuBarView(appState: appState)
                .onAppear {
                    appDelegate.showControlPanel(appState: appState)
                }
        }
        .menuBarExtraStyle(.menu)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static weak var shared: AppDelegate?

    private var optionsWindow: NSWindow?
    private var controlPanel: NSPanel?
    private var pendingControlPanelAppState: AppState?
    private var mouseMonitors: [Any] = []

    private let permissions = PermissionManager.shared
    private let controlPanelSize = NSSize(width: 300, height: 150)

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        NSApp.setActivationPolicy(.accessory)
        prefetchIfPermitted()
        presentControlPanelWhenReady()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { @MainActor in
            await AppState.current?.refreshPermissionStatus()
        }
        if let appState = AppState.current ?? pendingControlPanelAppState {
            showControlPanel(appState: appState)
        }
    }

    private func presentControlPanelWhenReady() {
        if let appState = AppState.current {
            showControlPanel(appState: appState)
            return
        }

        Task { @MainActor in
            for _ in 0..<20 {
                if let appState = AppState.current {
                    showControlPanel(appState: appState)
                    return
                }
                try? await Task.sleep(nanoseconds: 50_000_000)
            }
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

    func showControlPanel(appState: AppState, activate: Bool = false) {
        pendingControlPanelAppState = appState

        if let controlPanel {
            if !controlPanel.isVisible {
                controlPanel.setFrame(
                    ControlPanelPositionStore.frame(for: controlPanel.frame.size),
                    display: false
                )
            }
            AppWindowPresenter.showChromePanel(controlPanel)
            startSelectionHoverTracking()
            updateSelectionVisibilityFromMouse()
            return
        }

        let frame = ControlPanelPositionStore.frame(for: controlPanelSize)
        let view = ControlPanelView(appState: appState)
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.titled, .closable, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "BookOCR"
        panel.contentView = NSHostingView(rootView: view)
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.setFrame(frame, display: false)
        controlPanel = panel
        AppWindowPresenter.showChromePanel(panel, position: frame.origin)
        startSelectionHoverTracking()
        updateSelectionVisibilityFromMouse()
    }

    /// Keeps the control panel above region overlays after they refresh.
    func raiseControlPanel() {
        AppWindowPresenter.raiseChromePanels([controlPanel])
    }

    var controlPanelWindow: NSPanel? { controlPanel }

    func windowDidMove(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === controlPanel else { return }
        ControlPanelPositionStore.save(origin: panel.frame.origin)
        updateSelectionVisibilityFromMouse()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === controlPanel else { return }
        ControlPanelPositionStore.save(origin: panel.frame.origin)
    }

    func windowWillClose(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === controlPanel else { return }
        stopSelectionHoverTracking()
        AppState.current?.regionManager.setSelectionsVisible(false)
        controlPanel = nil
    }

    // MARK: - Selection visibility (mouse over control panel / regions)

    private func startSelectionHoverTracking() {
        stopSelectionHoverTracking()

        let handler: (NSEvent) -> Void = { [weak self] _ in
            self?.updateSelectionVisibilityFromMouse()
        }

        if let local = NSEvent.addLocalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .leftMouseDown, .leftMouseUp]
        ) { event in
            handler(event)
            return event
        } {
            mouseMonitors.append(local)
        }

        if let global = NSEvent.addGlobalMonitorForEvents(
            matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged],
            handler: handler
        ) {
            mouseMonitors.append(global)
        }
    }

    private func stopSelectionHoverTracking() {
        for monitor in mouseMonitors {
            NSEvent.removeMonitor(monitor)
        }
        mouseMonitors.removeAll()
    }

    private func updateSelectionVisibilityFromMouse() {
        guard let controlPanel, controlPanel.isVisible else {
            AppState.current?.regionManager.setSelectionsVisible(false)
            return
        }

        let mouse = NSEvent.mouseLocation
        let overPanel = controlPanel.frame.contains(mouse)
        AppState.current?.regionManager.updateSelectionHover(
            overControlPanel: overPanel,
            mouseScreenPoint: mouse
        )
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
