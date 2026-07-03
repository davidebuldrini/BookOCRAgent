import AppKit
import Combine
import Foundation

@MainActor
final class OCRRegionManager: ObservableObject {
    @Published private(set) var isSelecting = false
    @Published private(set) var isEditing = false
    @Published private(set) var overlayVisible = true
    @Published private(set) var isVisionDebugVisible = false

    private var overlayController: RegionOverlayController?
    private let scanFlash = ScanFlashController()
    private let visionDebugOverlay = VisionDebugOverlayController()
    private weak var profileStore: ProfileStore?
    private let focusMonitor: SourceWindowFocusMonitor
    private var focusCancellable: AnyCancellable?

    init(focusMonitor: SourceWindowFocusMonitor? = nil) {
        self.focusMonitor = focusMonitor ?? SourceWindowFocusMonitor()
    }

    var isSourceWindowFrontmost: Bool {
        focusMonitor.isSourceWindowFrontmost
    }

    func configure(profileStore: ProfileStore) {
        self.profileStore = profileStore
        bindFocusMonitor()
        restartFocusMonitorIfNeeded()
        refreshOverlays()
    }

    func beginSelection(for windowFrame: CGRect) {
        isSelecting = true
        isEditing = false
        showOverlay(windowFrame: windowFrame, mode: .select, onSelection: { [weak self] rect in
            guard let self, let profileStore = self.profileStore else { return }
            profileStore.addRegion(rect)
            self.isSelecting = false
            self.restartFocusMonitorIfNeeded()
            self.refreshOverlays()
        })
    }

    func toggleEditing() {
        isEditing.toggle()
        refreshOverlays()
    }

    func refreshOverlays() {
        guard let profileStore, overlayVisible else {
            hideOverlay()
            return
        }

        guard let windowID = profileStore.profile.targetWindowID else {
            hideOverlay()
            return
        }

        if isSelecting {
            showOverlayForTargetWindow(windowID: windowID, profileStore: profileStore)
            return
        }

        guard focusMonitor.isSourceWindowFrontmost else {
            if isEditing {
                isEditing = false
            }
            hideOverlay()
            return
        }

        showOverlayForTargetWindow(windowID: windowID, profileStore: profileStore)
    }

    func hideOverlays() {
        overlayVisible = false
        isEditing = false
        focusMonitor.stop()
        hideOverlay()
        hideVisionDebugBoxes()
    }

    func showOverlays() {
        overlayVisible = true
        restartFocusMonitorIfNeeded()
        refreshOverlays()
    }

    func flashScan(windowFrame: CGRect, regions: [OCRRegion]) {
        scanFlash.flash(windowFrame: windowFrame, regions: regions)
    }

    func showVisionDebugBoxes(windowFrame: CGRect, boxes: [CGRect]) {
        visionDebugOverlay.show(windowFrame: windowFrame, boxes: boxes)
        isVisionDebugVisible = true
    }

    func hideVisionDebugBoxes() {
        visionDebugOverlay.close()
        isVisionDebugVisible = false
    }

    func restartFocusMonitorIfNeeded() {
        guard overlayVisible, let windowID = profileStore?.profile.targetWindowID else {
            focusMonitor.stop()
            return
        }
        focusMonitor.start(targetWindowID: windowID)
    }

    private func bindFocusMonitor() {
        focusCancellable = focusMonitor.$isSourceWindowFrontmost
            .sink { [weak self] _ in
                self?.objectWillChange.send()
                self?.handleFocusChange()
            }
    }

    private func handleFocusChange() {
        guard !isSelecting else { return }
        refreshOverlays()
    }

    private func showOverlayForTargetWindow(windowID: UInt32, profileStore: ProfileStore) {
        let mode: OverlayMode = isEditing ? .edit : .display
        Task {
            do {
                let resolver = WindowResolver()
                let windows = try await resolver.listWindows()
                guard let window = windows.first(where: { $0.id == windowID }) else {
                    hideOverlay()
                    return
                }
                showOverlay(
                    windowFrame: window.frame,
                    mode: mode,
                    regions: profileStore.profile.sortedRegions,
                    onSelection: nil
                )
            } catch {
                hideOverlay()
            }
        }
    }

    private func showOverlay(
        windowFrame: CGRect,
        mode: OverlayMode,
        regions: [OCRRegion] = [],
        onSelection: ((CGRect) -> Void)?
    ) {
        hideOverlay()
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
        controller.show()
    }

    private func hideOverlay() {
        overlayController?.close()
        overlayController = nil
    }
}
