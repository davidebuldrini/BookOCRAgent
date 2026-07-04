import AppKit
import SwiftUI

@main
struct BookOCRAgentApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()

    var body: some Scene {
        // Required Scene; status item and control panel live in AppDelegate.
        Settings {
            EmptyView()
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    static weak var shared: AppDelegate?

    private var statusItem: NSStatusItem?
    private var controlPanel: NSPanel?
    private var pendingControlPanelAppState: AppState?
    private var mouseMonitors: [Any] = []

    private let permissions = PermissionManager.shared
    private let controlPanelSize = NSSize(width: 300, height: 280)

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        NSApp.setActivationPolicy(.accessory)
        installStatusItem()
        prefetchIfPermitted()
        presentControlPanelWhenReady()
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        Task { @MainActor in
            await AppState.current?.refreshPermissionStatus()
        }
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.image = NSImage(
                systemSymbolName: "book.pages",
                accessibilityDescription: "BookOCR"
            )
            button.toolTip = "BookOCR"
            button.target = self
            button.action = #selector(statusItemClicked)
        }
        statusItem = item
    }

    @objc private func statusItemClicked() {
        toggleControlPanel()
    }

    func toggleControlPanel() {
        if let controlPanel, controlPanel.isVisible {
            hideControlPanel()
            return
        }

        guard let appState = AppState.current ?? pendingControlPanelAppState else { return }
        showControlPanel(appState: appState)
    }

    func hideControlPanel() {
        controlPanel?.orderOut(nil)
        stopSelectionHoverTracking()
        AppState.current?.regionManager.setSelectionsVisible(false)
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
            AppWindowPresenter.showChromePanel(controlPanel, takeFocus: true)
            startSelectionHoverTracking()
            updateSelectionVisibilityFromMouse()
            return
        }

        let frame = ControlPanelPositionStore.frame(for: controlPanelSize)
        let view = ControlPanelView(appState: appState)
        let hostingView = NSHostingView(rootView: view)
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.titled, .closable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "BookOCR"
        panel.contentView = hostingView
        panel.isReleasedWhenClosed = false
        panel.delegate = self

        let fitting = hostingView.fittingSize
        let size = NSSize(
            width: max(controlPanelSize.width, fitting.width),
            height: max(controlPanelSize.height, fitting.height)
        )
        let sizedFrame = ControlPanelPositionStore.frame(for: size)
        panel.setFrame(sizedFrame, display: false)
        controlPanel = panel
        AppWindowPresenter.showChromePanel(panel, position: sizedFrame.origin, takeFocus: true)
        startSelectionHoverTracking()
        updateSelectionVisibilityFromMouse()
    }

    /// Keeps the control panel above region overlays after they refresh.
    func raiseControlPanel() {
        AppWindowPresenter.raiseChromePanels([controlPanel])
    }

    /// Resizes the panel to fit SwiftUI content, keeping the bottom-left origin
    /// so height grows upward.
    func resizeControlPanel(to contentSize: CGSize) {
        guard let controlPanel else { return }

        let contentRect = NSRect(
            origin: .zero,
            size: NSSize(
                width: max(controlPanelSize.width, contentSize.width),
                height: max(1, contentSize.height)
            )
        )
        let frameSize = controlPanel.frameRect(forContentRect: contentRect).size
        var frame = controlPanel.frame
        guard abs(frame.width - frameSize.width) > 0.5
            || abs(frame.height - frameSize.height) > 0.5
        else { return }

        frame.size = frameSize

        let visible = (controlPanel.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        if frame.maxY > visible.maxY {
            frame.origin.y = visible.maxY - frame.height
        }
        if frame.origin.y < visible.minY {
            frame.origin.y = visible.minY
        }
        if frame.maxX > visible.maxX {
            frame.origin.x = visible.maxX - frame.width
        }
        if frame.origin.x < visible.minX {
            frame.origin.x = visible.minX
        }

        controlPanel.setFrame(frame, display: true)
        ControlPanelPositionStore.save(origin: frame.origin)
    }

    var controlPanelWindow: NSPanel? { controlPanel }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === controlPanel else { return true }
        hideControlPanel()
        return false
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === controlPanel else { return }
        ControlPanelPositionStore.save(origin: panel.frame.origin)
        updateSelectionVisibilityFromMouse()
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === controlPanel else { return }
        ControlPanelPositionStore.save(origin: panel.frame.origin)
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

}
