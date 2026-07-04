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

    private let captureService = CaptureService()
    private let textExtractor = TextExtractor()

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
        canBeginScan
    }

    var canStep: Bool {
        canBeginScan
    }

    var canStop: Bool {
        loopController.isRunning || loopController.hasOpenSession
    }

    var canTestOCR: Bool {
        !profileStore.profile.regions.isEmpty
            && !loopController.isRunning
            && isSourceWindowFrontmost
            && hasScreenRecording
    }

    var canToggleVisionBoxes: Bool {
        guard !loopController.isRunning else { return false }
        if regionManager.isVisionDebugVisible { return true }
        return regionManager.hasVisionDebugCache && isSourceWindowFrontmost
    }

    private var canBeginScan: Bool {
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
                regionManager.refreshOverlays()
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
        regionManager.refreshOverlays()
    }

    func step() {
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
                regionManager.refreshOverlays()
                loopController.step(profile: profileStore.profile)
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

    func removeLastRegion() {
        profileStore.removeLastRegion()
        regionManager.hideVisionDebugBoxes(clearCache: true)
        regionManager.restartFocusMonitorIfNeeded()
        regionManager.refreshOverlays()
    }

    func testOCR() {
        runVisionDebugScan()
    }

    func toggleVisionDebugBoxes() {
        if regionManager.isVisionDebugVisible {
            regionManager.hideVisionDebugBoxes(clearCache: false)
            loopController.reportIdleMessage("Box Vision nascosti.")
            return
        }

        guard regionManager.hasVisionDebugCache else { return }

        guard isSourceWindowFrontmost else {
            loopController.reportIdleError(
                "Porta in primo piano il lettore per mostrare i box."
            )
            return
        }

        regionManager.showVisionDebugBoxes()
        loopController.reportIdleMessage("Box Vision mostrati.")
    }

    private func runVisionDebugScan() {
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

            guard isSourceWindowFrontmost else {
                loopController.reportIdleError(
                    "Porta in primo piano il lettore per eseguire il test OCR."
                )
                return
            }

            do {
                let resolver = WindowResolver()
                let window = try await resolver.resolve(profile: profileStore.profile)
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

                var message = "Test OCR: \(debugItems.count) box Vision su \(sortedRegions.count) regioni"
                if let firstLine {
                    let preview = firstLine.prefix(60)
                    message += " — \"\(preview)\(firstLine.count > 60 ? "…" : "")\""
                }
                loopController.reportIdleMessage(message)
            } catch WindowResolverError.permissionDenied {
                loopController.reportIdleError(
                    "Permesso Registrazione schermo mancante. Usa il menu BookOCR."
                )
                await refreshPermissionStatus()
            } catch WindowResolverError.windowNotFound {
                loopController.reportIdleError("Finestra target non trovata.")
            } catch {
                loopController.reportIdleError(error.localizedDescription)
            }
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

        regionManager.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }
}
