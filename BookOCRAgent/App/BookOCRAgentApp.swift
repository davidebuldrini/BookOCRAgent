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

    private struct ChromeSuspensionState {
        var controlPanel: Bool
        var scanTextPanel: Bool
        var visionDebug: Bool
    }

    private var statusItem: NSStatusItem?
    private var controlPanel: NSPanel?
    private var pendingControlPanelAppState: AppState?
    private var workspaceObserver: NSObjectProtocol?
    private var suspendedChrome: ChromeSuspensionState?
    private var chromeAnchorBundleID: String?

    private let permissions = PermissionManager.shared
    private let controlPanelSize = NSSize(width: 300, height: 280)

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        NSApp.setActivationPolicy(.accessory)
        installStatusItem()
        registerWorkspaceObserver()
        prefetchIfPermitted()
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

    private func registerWorkspaceObserver() {
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.handleWorkspaceActivation()
            }
        }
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
        AppState.current?.regionManager.setSelectionsVisible(false)
        suspendedChrome = nil
        chromeAnchorBundleID = nil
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
        updateChromeAnchorBundleID()

        if suspendedChrome != nil, isReaderContextValid() {
            resumeAllChrome()
            return
        }

        if let controlPanel {
            if !controlPanel.isVisible {
                controlPanel.setFrame(
                    ControlPanelPositionStore.frame(for: controlPanel.frame.size),
                    display: false
                )
            }
            AppWindowPresenter.showChromePanel(controlPanel, takeFocus: true)
            appState.regionManager.setSelectionsVisible(true)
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
        appState.regionManager.setSelectionsVisible(true)
    }

    private func updateChromeAnchorBundleID() {
        chromeAnchorBundleID = AppState.current?.profileStore.profile.targetWindowBundleID
            ?? NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    private func isReaderContextValid() -> Bool {
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let ourBundle = Bundle.main.bundleIdentifier
        if frontmost == ourBundle { return true }
        if let anchor = chromeAnchorBundleID, frontmost == anchor { return true }
        if let target = AppState.current?.profileStore.profile.targetWindowBundleID,
           frontmost == target {
            return true
        }
        return false
    }

    private func hasVisibleChrome() -> Bool {
        let appState = AppState.current
        return (controlPanel?.isVisible == true)
            || (appState?.isScanTextPanelVisible == true)
            || (appState?.isVisionDebugChromeVisible == true)
    }

    private func handleWorkspaceActivation() {
        if isReaderContextValid() {
            if suspendedChrome != nil {
                resumeAllChrome()
            }
            syncSelectionsWithControlPanelKey()
            return
        }

        if suspendedChrome == nil, hasVisibleChrome() {
            suspendAllChrome()
        }
    }

    private func syncSelectionsWithControlPanelKey() {
        guard controlPanel?.isVisible == true else {
            AppState.current?.regionManager.setSelectionsVisible(false)
            return
        }
        let visible = controlPanel?.isKeyWindow == true
        AppState.current?.regionManager.setSelectionsVisible(visible)
    }

    private func suspendAllChrome() {
        guard suspendedChrome == nil else { return }

        let appState = AppState.current
        let state = ChromeSuspensionState(
            controlPanel: controlPanel?.isVisible == true,
            scanTextPanel: appState?.isScanTextPanelVisible == true,
            visionDebug: appState?.isVisionDebugChromeVisible == true
        )

        guard state.controlPanel || state.scanTextPanel || state.visionDebug else { return }

        suspendedChrome = state

        if state.controlPanel {
            controlPanel?.orderOut(nil)
            appState?.regionManager.setSelectionsVisible(false)
        }
        appState?.suspendAuxiliaryChrome()
    }

    private func resumeAllChrome() {
        guard let state = suspendedChrome else { return }
        guard let appState = AppState.current else { return }

        suspendedChrome = nil

        if state.controlPanel, let controlPanel {
            AppWindowPresenter.showChromePanel(controlPanel, takeFocus: false)
            syncSelectionsWithControlPanelKey()
        }

        appState.resumeAuxiliaryChrome(
            restoreScanText: state.scanTextPanel,
            restoreVisionDebug: state.visionDebug
        )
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
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === controlPanel else { return }
        ControlPanelPositionStore.save(origin: panel.frame.origin)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === controlPanel else { return }
        syncSelectionsWithControlPanelKey()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === controlPanel else { return }
        syncSelectionsWithControlPanelKey()
    }

}
