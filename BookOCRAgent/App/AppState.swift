import AppKit
import Combine
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    static weak var current: AppState?

    let profileStore = ProfileStore()
    let permissions = PermissionManager.shared
    let regionManager = OCRRegionManager()
    let loopController = PageLoopController()
    let scanTextSession = ScanTextSession()

    @Published private(set) var hasScreenRecording = false
    @Published private(set) var hasAccessibility = false
    @Published var scanTextSuggestedSaveName = "scansione.txt"

    private var cancellables = Set<AnyCancellable>()

    init() {
        Self.current = self
        regionManager.configure(profileStore: profileStore)
        loopController.textSession = scanTextSession
        scanTextSession.onClear = { [weak self] in
            self?.loopController.resetPageTracking()
            self?.regionManager.hideVisionDebugBoxes(clearCache: true)
        }
        scanTextSession.onLastScanUpdated = { [weak self] result in
            guard let self else { return }
            guard !result.items.isEmpty else {
                self.regionManager.hideVisionDebugBoxes(clearCache: true)
                return
            }
            self.regionManager.showVisionDebug(
                windowFrame: result.windowFrame,
                items: result.items
            )
        }
        loopController.onScan = { [weak self] windowFrame, regions in
            self?.regionManager.flashScan(windowFrame: windowFrame, regions: regions)
        }
        loopController.onPageScanned = { [weak self] windowFrame, items in
            self?.scanTextSession.updateLastScan(windowFrame: windowFrame, items: items)
        }
        forwardChildUpdates()
        Task { await refreshPermissionStatus() }
    }

    var canToggleScan: Bool {
        if loopController.isRunning { return true }
        return canBeginScan
    }

    var canStart: Bool {
        canBeginScan
    }

    var canStep: Bool {
        canBeginScan
    }

    private var canBeginScan: Bool {
        !loopController.isRunning
            && hasScreenRecording
            && hasAccessibility
    }

    func refreshPermissionStatus() async {
        hasScreenRecording = await permissions.checkScreenRecordingPermission()
        hasAccessibility = permissions.checkAccessibilityPermission()
    }

    func openScreenRecordingSettings() {
        Task {
            await permissions.autoRegisterScreenRecordingInSystemSettings()
            await refreshPermissionStatus()
        }
    }

    func openAccessibilitySettings() {
        permissions.autoRegisterAccessibilityInSystemSettings()
        Task { await refreshPermissionStatus() }
    }

    func toggleScan() {
        if loopController.isRunning {
            loopController.pause()
            regionManager.refreshOverlays()
            return
        }
        start()
    }

    func start() {
        guard !loopController.isRunning else { return }

        Task {
            await refreshPermissionStatus()

            guard hasScreenRecording else {
                loopController.reportIdleError(
                    "Permesso Registrazione schermo mancante. Abilita i permessi nel pannello controlli."
                )
                return
            }

            guard hasAccessibility else {
                loopController.reportIdleError(
                    "Permesso Accessibilità mancante. Abilita i permessi nel pannello controlli."
                )
                return
            }

            do {
                scanTextSession.clearLastScan()
                regionManager.hideVisionDebugBoxes(clearCache: true)
                let resolver = WindowResolver()
                let window = try await resolver.resolveFrontmost()
                WindowResolver.apply(window: window, to: &profileStore.profile)
                regionManager.refreshOverlays()
                updateSuggestedSaveName(from: window)
                loopController.start(profile: profileStore.profile)
            } catch WindowResolverError.permissionDenied {
                loopController.reportIdleError(
                    "Permesso Registrazione schermo mancante. Abilita i permessi nel pannello controlli."
                )
                await refreshPermissionStatus()
            } catch {
                loopController.reportIdleError(error.localizedDescription)
            }
        }
    }

    func step() {
        guard !loopController.isRunning else { return }

        Task {
            await refreshPermissionStatus()

            guard hasScreenRecording else {
                loopController.reportIdleError(
                    "Permesso Registrazione schermo mancante. Abilita i permessi nel pannello controlli."
                )
                return
            }

            guard hasAccessibility else {
                loopController.reportIdleError(
                    "Permesso Accessibilità mancante. Abilita i permessi nel pannello controlli."
                )
                return
            }

            do {
                let resolver = WindowResolver()
                let window = try await resolver.resolveFrontmost()
                WindowResolver.apply(window: window, to: &profileStore.profile)
                regionManager.refreshOverlays()
                updateSuggestedSaveName(from: window)
                loopController.step(profile: profileStore.profile)
            } catch WindowResolverError.permissionDenied {
                loopController.reportIdleError(
                    "Permesso Registrazione schermo mancante. Abilita i permessi nel pannello controlli."
                )
                await refreshPermissionStatus()
            } catch {
                loopController.reportIdleError(error.localizedDescription)
            }
        }
    }

    private func updateSuggestedSaveName(from window: WindowInfo) {
        let name = window.displayName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        scanTextSuggestedSaveName = "\(name).txt"
    }

    var isVisionDebugChromeVisible: Bool { regionManager.isVisionDebugChromeVisible }

    func suspendAuxiliaryChrome() {
        regionManager.suspendVisionDebug()
    }

    func resumeAuxiliaryChrome(restoreVisionDebug: Bool) {
        if restoreVisionDebug {
            regionManager.resumeVisionDebug()
        }
    }

    private func forwardChildUpdates() {
        profileStore.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        loopController.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        scanTextSession.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)

        regionManager.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }
}
