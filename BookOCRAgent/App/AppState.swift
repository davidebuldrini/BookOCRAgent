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

    @Published private(set) var hasScreenRecording = false
    @Published private(set) var hasAccessibility = false

    private var cancellables = Set<AnyCancellable>()

    init() {
        Self.current = self
        regionManager.configure(profileStore: profileStore)
        loopController.onScan = { [weak self] windowFrame, regions in
            self?.regionManager.flashScan(windowFrame: windowFrame, regions: regions)
        }
        forwardChildUpdates()
        Task { await refreshPermissionStatus() }
    }

    var isSourceWindowFrontmost: Bool {
        regionManager.isSourceWindowFrontmost
    }

    var canStart: Bool {
        !profileStore.profile.regions.isEmpty
            && !loopController.isRunning
            && isSourceWindowFrontmost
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

    func addRegion() {
        Task {
            await refreshPermissionStatus()
            guard hasScreenRecording else {
                loopController.reportIdleError(
                    "Permesso Registrazione schermo mancante. Usa il menu BookOCR."
                )
                return
            }

            do {
                let resolver = WindowResolver()
                let window = try await resolver.resolveFrontmost()
                WindowResolver.apply(window: window, to: &profileStore.profile)
                regionManager.restartFocusMonitorIfNeeded()
                regionManager.beginSelection(for: window.frame)
            } catch WindowResolverError.permissionDenied {
                loopController.reportIdleError(
                    "Permesso Registrazione schermo mancante. Usa il menu BookOCR."
                )
                await refreshPermissionStatus()
            } catch WindowResolverError.noFrontmostWindow {
                loopController.reportIdleError(
                    "Nessuna finestra attiva trovata. Porta in primo piano l'app lettore."
                )
            } catch {
                loopController.reportIdleError(error.localizedDescription)
            }
        }
    }

    func start() {
        guard !profileStore.profile.regions.isEmpty else {
            loopController.reportIdleError("Aggiungi almeno una regione OCR.")
            return
        }

        guard !loopController.isRunning else { return }

        Task {
            await refreshPermissionStatus()

            guard hasScreenRecording else {
                loopController.reportIdleError(
                    "Permesso Registrazione schermo mancante. Usa il menu BookOCR."
                )
                return
            }

            guard hasAccessibility else {
                loopController.reportIdleError(
                    "Permesso Accessibilità mancante. Usa il menu BookOCR."
                )
                return
            }

            do {
                let resolver = WindowResolver()
                let window = try await resolver.resolveFrontmost()
                WindowResolver.apply(window: window, to: &profileStore.profile)
                regionManager.hideOverlays()
                loopController.start(profile: profileStore.profile)
            } catch WindowResolverError.permissionDenied {
                loopController.reportIdleError(
                    "Permesso Registrazione schermo mancante. Usa il menu BookOCR."
                )
                await refreshPermissionStatus()
            } catch {
                loopController.reportIdleError(error.localizedDescription)
            }
        }
    }

    func stop() {
        loopController.stop()
        regionManager.showOverlays()
    }

    func toggleEditRegions() {
        regionManager.toggleEditing()
    }

    func removeLastRegion() {
        profileStore.removeLastRegion()
        regionManager.restartFocusMonitorIfNeeded()
        regionManager.refreshOverlays()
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

        regionManager.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }
}
