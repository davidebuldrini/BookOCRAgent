import AppKit
import Combine
import Foundation

@MainActor
final class OCRRegionManager: ObservableObject {
    @Published private(set) var isSelecting = false
    @Published private(set) var overlayVisible = true
    @Published private(set) var isVisionDebugVisible = false
    @Published private(set) var hasVisionDebugCache = false

    private var overlayController: RegionOverlayController?
    private var overlayShowID = UUID()
    private var lastOverlayWindowFrame: CGRect?
    private var lastOverlayMode: OverlayMode?
    private let scanFlash = ScanFlashController()
    private let visionDebugOverlay = VisionDebugOverlayController()
    private let visionDebugPreview = VisionDebugPreviewPanelController()
    private let visionDebugSession = VisionDebugSession()
    private var visionDebugCache: (windowFrame: CGRect, items: [VisionDebugItem])?
    private weak var profileStore: ProfileStore?
    private let focusMonitor: SourceWindowFocusMonitor
    private var focusCancellable: AnyCancellable?

    /// Selections are revealed while the pointer is over the control panel or a region.
    private var selectionsVisible = false
    private var overControlPanel = false
    private var hideSelectionsTask: Task<Void, Never>?

    init(focusMonitor: SourceWindowFocusMonitor? = nil) {
        self.focusMonitor = focusMonitor ?? SourceWindowFocusMonitor()
    }

    var isSourceWindowFrontmost: Bool {
        focusMonitor.isSourceWindowFrontmost
    }

    private var shouldShowRegionOverlays: Bool {
        selectionsVisible
            || isSelecting
            || (overlayController?.isDragging == true)
    }

    func configure(profileStore: ProfileStore) {
        self.profileStore = profileStore
        bindFocusMonitor()
        restartFocusMonitorIfNeeded()
        refreshOverlays()
    }

    /// Force-show/hide selections (e.g. control panel closed).
    func setSelectionsVisible(_ visible: Bool) {
        hideSelectionsTask?.cancel()
        hideSelectionsTask = nil
        overControlPanel = false
        guard selectionsVisible != visible else {
            if visible { refreshOverlays() }
            return
        }
        selectionsVisible = visible
        refreshOverlays()
    }

    /// Called on mouse move: show selections while pointer is on the control panel or a region.
    func updateSelectionHover(overControlPanel: Bool, mouseScreenPoint: NSPoint) {
        self.overControlPanel = overControlPanel
        let overRegion = mouseHitsRegion(mouseScreenPoint)
        let wantVisible = overControlPanel
            || overRegion
            || isSelecting
            || (overlayController?.isDragging == true)

        if wantVisible {
            hideSelectionsTask?.cancel()
            hideSelectionsTask = nil
            if !selectionsVisible {
                selectionsVisible = true
                refreshOverlays()
            }
            return
        }

        scheduleHideSelections()
    }

    func beginSelection(for windowFrame: CGRect) {
        isSelecting = true
        selectionsVisible = true
        showOverlay(windowFrame: windowFrame, mode: .select, onSelection: { [weak self] rect in
            guard let self, let profileStore = self.profileStore else { return }
            profileStore.addRegion(rect)
            self.isSelecting = false
            self.restartFocusMonitorIfNeeded()
            self.refreshOverlays()
        })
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
        isSelecting = false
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
        hasVisionDebugCache = true
        restartFocusMonitorIfNeeded()
        presentVisionDebug(windowFrame: windowFrame, items: items)
    }

    func showVisionDebugBoxes() {
        guard let cache = visionDebugCache, focusMonitor.isSourceWindowFrontmost else { return }
        presentVisionDebug(windowFrame: cache.windowFrame, items: cache.items)
    }

    func hideVisionDebugBoxes(clearCache: Bool = false) {
        visionDebugOverlay.close()
        visionDebugPreview.close(notify: false)
        visionDebugSession.clear()
        isVisionDebugVisible = false
        if clearCache {
            visionDebugCache = nil
            hasVisionDebugCache = false
        }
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

    private func scheduleHideSelections() {
        hideSelectionsTask?.cancel()
        hideSelectionsTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }
            let mouse = NSEvent.mouseLocation
            if overControlPanel
                || mouseHitsRegion(mouse)
                || isSelecting
                || overlayController?.isDragging == true {
                return
            }
            selectionsVisible = false
            refreshOverlays()
        }
    }

    private func mouseHitsRegion(_ screenPoint: NSPoint) -> Bool {
        guard let frame = lastOverlayWindowFrame ?? overlayController?.window?.frame,
              frame.width > 0,
              frame.height > 0,
              let regions = profileStore?.profile.sortedRegions,
              !regions.isEmpty
        else {
            return false
        }

        let nx = (screenPoint.x - frame.minX) / frame.width
        let ny = (screenPoint.y - frame.minY) / frame.height
        let point = CGPoint(x: nx, y: ny)
        let pad: CGFloat = 0.015

        for region in regions {
            if region.rect.insetBy(dx: -pad, dy: -pad).contains(point) {
                return true
            }
        }
        return false
    }

    private func presentVisionDebug(windowFrame: CGRect, items: [VisionDebugItem]) {
        guard focusMonitor.isSourceWindowFrontmost else { return }

        visionDebugSession.configure(items: items)
        visionDebugOverlay.isMouseOverPreview = { [weak self] in
            guard let self else { return false }
            return self.visionDebugPreview.containsScreenPoint(NSEvent.mouseLocation)
        }
        visionDebugOverlay.show(windowFrame: windowFrame, session: visionDebugSession)
        visionDebugPreview.show(windowFrame: windowFrame, session: visionDebugSession) { [weak self] in
            self?.hideVisionDebugBoxes(clearCache: false)
        }
        isVisionDebugVisible = true
        raiseChromeUI()
    }

    private func bindFocusMonitor() {
        focusMonitor.onCheck = { [weak self] in
            self?.handleFocusCheck()
        }
        focusCancellable = focusMonitor.$isSourceWindowFrontmost
            .removeDuplicates()
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
    }

    private func handleFocusCheck() {
        if !focusMonitor.isSourceWindowFrontmost {
            if isVisionDebugVisible
                || visionDebugOverlay.isVisible
                || visionDebugPreview.isVisible {
                hideVisionDebugBoxes(clearCache: false)
            }
        }
        // Keep overlay frame in sync only while selections are shown.
        if shouldShowRegionOverlays {
            refreshOverlays()
        }
    }

    private func raiseChromeUI() {
        visionDebugPreview.raise()
        AppDelegate.shared?.raiseControlPanel()
    }

    private func showOverlayForTargetWindow(windowID: UInt32, profileStore: ProfileStore) {
        let mode: OverlayMode = isSelecting ? .select : .edit

        if mode == .edit && profileStore.profile.regions.isEmpty {
            hideOverlay()
            return
        }

        let onSelection: ((CGRect) -> Void)? = isSelecting
            ? { [weak self] rect in
                guard let self, let profileStore = self.profileStore else { return }
                profileStore.addRegion(rect)
                self.isSelecting = false
                self.restartFocusMonitorIfNeeded()
                self.refreshOverlays()
            }
            : nil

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
                    mode: mode,
                    regions: profileStore.profile.sortedRegions,
                    onSelection: onSelection,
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
        mode: OverlayMode,
        regions: [OCRRegion] = [],
        onSelection: ((CGRect) -> Void)?,
        showID: UUID? = nil
    ) {
        if let showID, overlayShowID != showID { return }

        if mode == .edit,
           lastOverlayMode == .edit,
           let overlayController,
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
            mode: mode,
            onSelection: onSelection,
            onRegionUpdate: { [weak self] id, rect in
                self?.profileStore?.updateRegion(id: id, rect: rect)
            }
        )
        overlayController = controller
        lastOverlayWindowFrame = windowFrame
        lastOverlayMode = mode
        controller.show(below: AppDelegate.shared?.controlPanelWindow)
        raiseChromeUI()
    }

    private func hideOverlay() {
        overlayShowID = UUID()
        overlayController?.close()
        overlayController = nil
        lastOverlayWindowFrame = nil
        lastOverlayMode = nil
    }
}
