import AppKit
import Combine
import Foundation

@MainActor
final class OCRRegionManager: ObservableObject {
    @Published private(set) var isSelecting = false
    @Published private(set) var overlayVisible = true

    private var overlayController: RegionOverlayController?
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
        showOverlay(windowFrame: windowFrame, interactive: true) { [weak self] rect in
            guard let self, let profileStore = self.profileStore else { return }
            profileStore.addRegion(rect)
            self.isSelecting = false
            self.restartFocusMonitorIfNeeded()
            self.refreshOverlays()
        }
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
            hideOverlay()
            return
        }

        showOverlayForTargetWindow(windowID: windowID, profileStore: profileStore)
    }

    func hideOverlays() {
        overlayVisible = false
        focusMonitor.stop()
        hideOverlay()
    }

    func showOverlays() {
        overlayVisible = true
        restartFocusMonitorIfNeeded()
        refreshOverlays()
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
                    interactive: false,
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
        interactive: Bool,
        regions: [OCRRegion] = [],
        onSelection: ((CGRect) -> Void)?
    ) {
        hideOverlay()
        let controller = RegionOverlayController(
            windowFrame: windowFrame,
            regions: regions,
            interactive: interactive,
            onSelection: onSelection
        )
        overlayController = controller
        controller.show()
    }

    private func hideOverlay() {
        overlayController?.close()
        overlayController = nil
    }
}
