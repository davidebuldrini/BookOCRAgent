import AppKit
import Combine
import Foundation

@MainActor
final class OCRRegionManager: ObservableObject {
    @Published private(set) var overlayVisible = true
    @Published private(set) var isVisionDebugVisible = false
    @Published private(set) var hasVisionDebugCache = false

    private var overlayController: RegionOverlayController?
    private var overlayShowID = UUID()
    private var lastOverlayWindowFrame: CGRect?
    private let scanFlash = ScanFlashController()
    private let visionDebugOverlay = VisionDebugOverlayController()
    private let visionDebugSession = VisionDebugSession()
    private var visionDebugCache: (windowFrame: CGRect, items: [VisionDebugItem])?
    private weak var profileStore: ProfileStore?
    private let focusMonitor: SourceWindowFocusMonitor
    private var readerClickMonitor: Any?
    private var wasReaderAppActive = false

    var visionDebugSessionAccess: VisionDebugSession { visionDebugSession }

    /// Selections are revealed while the control panel has key focus.
    private var selectionsVisible = false

    init(focusMonitor: SourceWindowFocusMonitor? = nil) {
        self.focusMonitor = focusMonitor ?? SourceWindowFocusMonitor()
    }

    private var shouldShowRegionOverlays: Bool {
        selectionsVisible
            || (overlayController?.isDragging == true)
    }

    func configure(profileStore: ProfileStore) {
        self.profileStore = profileStore
        bindFocusMonitor()
        restartFocusMonitorIfNeeded()
        refreshOverlays()
    }

    /// Show/hide selections (e.g. control panel gained or lost key focus).
    func setSelectionsVisible(_ visible: Bool) {
        guard selectionsVisible != visible else {
            if visible { refreshOverlays() }
            return
        }
        selectionsVisible = visible
        refreshOverlays()
    }

    func refreshOverlays() {
        guard let profileStore, overlayVisible else {
            hideOverlay()
            return
        }

        guard shouldShowRegionOverlays else {
            hideOverlay()
            return
        }

        guard let windowID = profileStore.profile.targetWindowID else {
            hideOverlay()
            return
        }

        showOverlayForTargetWindow(windowID: windowID, profileStore: profileStore)
    }

    func hideOverlays() {
        overlayVisible = false
        selectionsVisible = false
        focusMonitor.stop()
        hideOverlay()
        hideVisionDebugBoxes(clearCache: true)
    }

    func showOverlays() {
        overlayVisible = true
        restartFocusMonitorIfNeeded()
        refreshOverlays()
    }

    func flashScan(windowFrame: CGRect, regions: [OCRRegion]) {
        scanFlash.flash(windowFrame: windowFrame, regions: regions)
    }

    func showVisionDebug(windowFrame: CGRect, items: [VisionDebugItem]) {
        visionDebugCache = (windowFrame, items)
        hasVisionDebugCache = !items.isEmpty
        restartFocusMonitorIfNeeded()
        presentVisionDebug(windowFrame: windowFrame, items: items)
    }

    func hideVisionDebugBoxes(clearCache: Bool = false) {
        stopReaderClickMonitor()
        visionDebugOverlay.close()
        visionDebugSession.clear()
        isVisionDebugVisible = false
        if clearCache {
            visionDebugCache = nil
            hasVisionDebugCache = false
        }
    }

    var isVisionDebugChromeVisible: Bool {
        isVisionDebugVisible && visionDebugOverlay.isVisible
    }

    func suspendVisionDebug() {
        guard isVisionDebugVisible else { return }
        visionDebugOverlay.hide()
    }

    func resumeVisionDebug() {
        guard isVisionDebugVisible, visionDebugCache != nil else { return }
        visionDebugOverlay.unhide()
        raiseChromeUI()
    }

    func restartFocusMonitorIfNeeded() {
        guard let profile = profileStore?.profile,
              let windowID = profile.targetWindowID else {
            focusMonitor.stop()
            return
        }
        focusMonitor.start(
            targetWindowID: windowID,
            targetBundleID: profile.targetWindowBundleID
        )
    }

    private func presentVisionDebug(windowFrame: CGRect, items: [VisionDebugItem]) {
        visionDebugSession.configure(items: items)
        visionDebugOverlay.isMouseOverEditor = {
            guard let panel = AppDelegate.shared?.controlPanelWindow else { return false }
            return panel.frame.contains(NSEvent.mouseLocation)
        }
        visionDebugOverlay.show(windowFrame: windowFrame, session: visionDebugSession)
        isVisionDebugVisible = true
        syncReaderAppActiveState()
        startReaderClickMonitor(windowFrame: windowFrame)
        raiseChromeUI()
    }

    private func bindFocusMonitor() {
        focusMonitor.onCheck = { [weak self] in
            self?.handleFocusCheck()
        }
    }

    private func handleFocusCheck() {
        let readerActive = isReaderAppActive()
        let scanRunning = AppState.current?.loopController.isRunning == true

        if readerActive, !wasReaderAppActive, isVisionDebugVisible, !scanRunning {
            hideVisionDebugBoxes(clearCache: false)
        }
        wasReaderAppActive = readerActive

        if shouldShowRegionOverlays {
            refreshOverlays()
        }
    }

    private func isReaderAppActive() -> Bool {
        guard let readerBundle = profileStore?.profile.targetWindowBundleID else { return false }
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier == readerBundle
    }

    private func syncReaderAppActiveState() {
        wasReaderAppActive = isReaderAppActive()
    }

    private func startReaderClickMonitor(windowFrame: CGRect) {
        stopReaderClickMonitor()

        readerClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isVisionDebugVisible else { return }
                guard AppState.current?.loopController.isRunning != true else { return }
                guard windowFrame.contains(NSEvent.mouseLocation) else { return }
                self.hideVisionDebugBoxes(clearCache: false)
            }
        }
    }

    private func stopReaderClickMonitor() {
        if let readerClickMonitor {
            NSEvent.removeMonitor(readerClickMonitor)
            self.readerClickMonitor = nil
        }
    }

    private func raiseChromeUI() {
        AppDelegate.shared?.raiseControlPanel()
    }

    private func showOverlayForTargetWindow(windowID: UInt32, profileStore: ProfileStore) {
        if profileStore.profile.regions.isEmpty {
            hideOverlay()
            return
        }

        let showID = UUID()
        overlayShowID = showID

        Task {
            do {
                let resolver = WindowResolver()
                let windows = try await resolver.listWindows()
                guard overlayShowID == showID else { return }

                guard let window = windows.first(where: { $0.id == windowID })
                        ?? windows.first(where: {
                            if let bundleID = profileStore.profile.targetWindowBundleID {
                                return $0.bundleID == bundleID
                            }
                            return false
                        })
                else {
                    hideOverlay()
                    return
                }

                if window.id != windowID {
                    WindowResolver.apply(window: window, to: &profileStore.profile)
                    restartFocusMonitorIfNeeded()
                }

                showOverlay(
                    windowFrame: window.frame,
                    regions: profileStore.profile.sortedRegions,
                    showID: showID
                )
            } catch {
                guard overlayShowID == showID else { return }
                hideOverlay()
            }
        }
    }

    private func showOverlay(
        windowFrame: CGRect,
        regions: [OCRRegion] = [],
        showID: UUID? = nil
    ) {
        if let showID, overlayShowID != showID { return }

        if let overlayController,
           overlayController.window?.isVisible == true {
            if lastOverlayWindowFrame != windowFrame {
                overlayController.setFrame(windowFrame)
                lastOverlayWindowFrame = windowFrame
            }
            overlayController.updateRegions(regions)
            if let chrome = AppDelegate.shared?.controlPanelWindow, chrome.isVisible {
                overlayController.window?.order(.below, relativeTo: chrome.windowNumber)
            }
            raiseChromeUI()
            return
        }

        let activeShowID = showID ?? UUID()
        if showID == nil {
            overlayShowID = activeShowID
        }

        overlayController?.close()
        let controller = RegionOverlayController(
            windowFrame: windowFrame,
            regions: regions,
            onRegionUpdate: { [weak self] id, rect in
                self?.profileStore?.updateRegion(id: id, rect: rect)
            }
        )
        overlayController = controller
        lastOverlayWindowFrame = windowFrame
        controller.show(below: AppDelegate.shared?.controlPanelWindow)
        raiseChromeUI()
    }

    private func hideOverlay() {
        overlayShowID = UUID()
        overlayController?.close()
        overlayController = nil
        lastOverlayWindowFrame = nil
    }
}
