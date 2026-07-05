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
        var visionDebug: Bool
    }

    private var statusItem: NSStatusItem?
    private var controlPanel: NSPanel?
    private var pendingControlPanelAppState: AppState?
    private var workspaceObserver: NSObjectProtocol?
    private var suspendedChrome: ChromeSuspensionState?
    private var chromeAnchorBundleID: String?

    private let permissions = PermissionManager.shared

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
            button.action = #selector(statusItemClicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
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

    @objc private func statusItemClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            toggleControlPanel()
            return
        }

        switch event.type {
        case .rightMouseUp, .rightMouseDown:
            let menu = NSMenu()
            let quitItem = NSMenuItem(
                title: "Esci",
                action: #selector(quitApplication),
                keyEquivalent: "q"
            )
            quitItem.target = self
            menu.addItem(quitItem)
            menu.popUp(
                positioning: nil,
                at: NSPoint(x: 0, y: sender.bounds.height + 4),
                in: sender
            )
        default:
            toggleControlPanel()
        }
    }

    @objc private func quitApplication() {
        NSApplication.shared.terminate(nil)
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
                controlPanel.setFrame(ControlPanelPositionStore.frame(), display: false)
            }
            AppWindowPresenter.showChromePanel(controlPanel, takeFocus: true)
            appState.regionManager.setSelectionsVisible(true)
            return
        }

        let frame = ControlPanelPositionStore.frame()
        let view = ControlPanelView(appState: appState)
        let hostingView = NSHostingView(rootView: view)
        hostingView.sizingOptions = [.minSize]
        let panel = NSPanel(
            contentRect: frame,
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = "BookOCR"
        panel.contentView = hostingView
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.minSize = ControlPanelPositionStore.toolbarMinSize
        panel.setFrame(frame, display: false)
        controlPanel = panel
        AppWindowPresenter.showChromePanel(panel, position: frame.origin, takeFocus: true)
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
            visionDebug: appState?.isVisionDebugChromeVisible == true
        )

        guard state.controlPanel || state.visionDebug else { return }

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

        appState.resumeAuxiliaryChrome(restoreVisionDebug: state.visionDebug)
    }

    /// Keeps the control panel above region overlays after they refresh.
    func raiseControlPanel() {
        AppWindowPresenter.raiseChromePanels([controlPanel])
    }

    func syncControlPanelLayout(editorVisible: Bool, toolbarHeight: CGFloat) {
        guard let controlPanel else { return }
        let width = max(controlPanel.frame.width, ControlPanelPositionStore.minSize.width)

        if editorVisible {
            controlPanel.minSize = ControlPanelPositionStore.minSize
            if controlPanel.contentLayoutRect.height < ControlPanelPositionStore.minSize.height {
                controlPanel.setContentSize(
                    NSSize(width: width, height: ControlPanelPositionStore.minSize.height)
                )
            }
            return
        }

        guard toolbarHeight > 0 else { return }

        let compactMin = NSSize(
            width: ControlPanelPositionStore.minSize.width,
            height: toolbarHeight
        )
        controlPanel.minSize = compactMin
        if abs(controlPanel.contentLayoutRect.height - toolbarHeight) > 1 {
            controlPanel.setContentSize(NSSize(width: width, height: toolbarHeight))
        }
    }

    var controlPanelWindow: NSPanel? { controlPanel }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard sender === controlPanel else { return true }
        hideControlPanel()
        return false
    }

    func windowDidMove(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === controlPanel else { return }
        ControlPanelPositionStore.save(frame: panel.frame)
    }

    func windowDidEndLiveResize(_ notification: Notification) {
        guard let panel = notification.object as? NSPanel, panel === controlPanel else { return }
        ControlPanelPositionStore.save(frame: panel.frame)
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
