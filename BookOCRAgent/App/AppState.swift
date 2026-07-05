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

    private let scanTextPanel = ScanTextPanelController()

    private let captureService = CaptureService()
    private let textExtractor = TextExtractor()

    @Published private(set) var hasScreenRecording = false
    @Published private(set) var hasAccessibility = false

    private var cancellables = Set<AnyCancellable>()

    init() {
        Self.current = self
        regionManager.configure(profileStore: profileStore)
        loopController.textSession = scanTextSession
        scanTextSession.onClear = { [weak self] in
            self?.loopController.resetPageTracking()
        }
        loopController.onScan = { [weak self] windowFrame, regions in
            self?.regionManager.flashScan(windowFrame: windowFrame, regions: regions)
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

    var canToggleVisionBoxes: Bool {
        guard !loopController.isRunning else { return false }
        if regionManager.isVisionDebugVisible { return true }
        return hasScreenRecording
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
                let resolver = WindowResolver()
                let window = try await resolver.resolveFrontmost()
                WindowResolver.apply(window: window, to: &profileStore.profile)
                regionManager.refreshOverlays()
                showScanTextPanel(beside: window)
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
                showScanTextPanel(beside: window)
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

    func toggleVisionDebugBoxes() {
        if regionManager.isVisionDebugVisible {
            regionManager.hideVisionDebugBoxes(clearCache: false)
            loopController.reportIdleMessage("Box Vision nascosti.")
            return
        }

        runVisionDebugScan()
    }

    private func runVisionDebugScan() {
        guard !loopController.isRunning else { return }

        Task {
            await refreshPermissionStatus()

            guard hasScreenRecording else {
                loopController.reportIdleError(
                    "Permesso Registrazione schermo mancante. Abilita i permessi nel pannello controlli."
                )
                return
            }

            do {
                let resolver = WindowResolver()
                let window = try await resolver.resolveFrontmost()
                WindowResolver.apply(window: window, to: &profileStore.profile)

                let fullImage = try await captureService.captureWindow(window.scWindow)
                let sortedRegions = profileStore.profile.sortedRegions
                var debugItems: [VisionDebugItem] = []
                var firstLine: String?

                for region in sortedRegions {
                    let crop = try captureService.crop(
                        image: fullImage,
                        normalizedRect: region.rect
                    )

                    do {
                        let observations = try await textExtractor.extractObservations(
                            from: crop,
                            configuration: profileStore.profile.ocrConfiguration
                        )
                        if firstLine == nil {
                            firstLine = observations.first?.text
                        }
                        debugItems.append(contentsOf: observations.map { observation in
                            VisionDebugItem(
                                text: observation.text,
                                windowNormalizedBox: TextExtractor.mapBoundingBoxToWindow(
                                    observation.boundingBox,
                                    region: region.rect
                                )
                            )
                        })
                    } catch TextExtractorError.noTextFound {
                        continue
                    }
                }

                if debugItems.isEmpty {
                    regionManager.hideVisionDebugBoxes(clearCache: true)
                    loopController.reportIdleError("Nessun testo riconosciuto nelle regioni.")
                    return
                }

                regionManager.showVisionDebug(windowFrame: window.frame, items: debugItems)

                var message = "\(debugItems.count) box Vision su \(sortedRegions.count) regioni"
                if let firstLine {
                    let preview = firstLine.prefix(60)
                    message += " — \"\(preview)\(firstLine.count > 60 ? "…" : "")\""
                }
                loopController.reportIdleMessage(message)
            } catch WindowResolverError.permissionDenied {
                loopController.reportIdleError(
                    "Permesso Registrazione schermo mancante. Abilita i permessi nel pannello controlli."
                )
                await refreshPermissionStatus()
            } catch WindowResolverError.noFrontmostWindow {
                loopController.reportIdleError("Nessuna finestra sotto il pannello controlli.")
            } catch {
                loopController.reportIdleError(error.localizedDescription)
            }
        }
    }

    private func showScanTextPanel(beside window: WindowInfo) {
        let name = window.displayName
            .replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
        scanTextPanel.show(
            beside: window.frame,
            session: scanTextSession,
            loopController: loopController,
            suggestedSaveName: "\(name).txt"
        )
    }

    var isScanTextPanelVisible: Bool { scanTextPanel.isVisible }

    var isVisionDebugChromeVisible: Bool { regionManager.isVisionDebugChromeVisible }

    func suspendAuxiliaryChrome() {
        if scanTextPanel.isVisible {
            scanTextPanel.hide()
        }
        regionManager.suspendVisionDebug()
    }

    func resumeAuxiliaryChrome(restoreScanText: Bool, restoreVisionDebug: Bool) {
        if restoreScanText {
            scanTextPanel.unhide()
        }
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
