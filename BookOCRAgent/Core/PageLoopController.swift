import AppKit
import Foundation
import ScreenCaptureKit

@MainActor
final class PageLoopController: ObservableObject {
    @Published private(set) var state: LoopState = .idle
    @Published private(set) var isRunning = false
    @Published private(set) var lastOutputPath: String?

    private let windowResolver = WindowResolver()
    private let captureService = CaptureService()
    private let textExtractor = TextExtractor()
    private let keySimulator = KeySimulator()
    private let endDetector = EndDetector()

    private var loopTask: Task<Void, Never>?
    private var textStore: TextStore?

    var onScan: ((CGRect, [OCRRegion]) -> Void)?

    func start(profile: ReaderProfile) {
        guard !isRunning else { return }
        guard !profile.regions.isEmpty else {
            state = .error("Aggiungi almeno una regione OCR.")
            return
        }

        isRunning = true
        endDetector.reset()

        loopTask = Task { [weak self] in
            await self?.runLoop(profile: profile)
        }
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
        isRunning = false
        textStore?.close()
        textStore = nil
        if case .finished = state { return }
        state = .idle
    }

    func reportIdleError(_ message: String) {
        guard !isRunning else { return }
        state = .error(message)
    }

    func reportIdleMessage(_ message: String) {
        guard !isRunning else { return }
        state = .message(message)
    }

    private func runLoop(profile: ReaderProfile) async {
        do {
            if textStore == nil {
                let window = try await windowResolver.resolve(profile: profile)
                textStore = try TextStore(
                    sessionName: window.displayName,
                    outputDirectory: profile.outputDirectory
                )
                lastOutputPath = textStore?.outputPath
            }

            while !Task.isCancelled {
                let window = try await windowResolver.resolve(profile: profile)

                state = .capturing
                onScan?(window.frame, profile.sortedRegions)
                let fullImage = try await captureService.captureWindow(window.scWindow)

                var regionTexts: [String] = []
                let sortedRegions = profile.sortedRegions

                for (index, region) in sortedRegions.enumerated() {
                    if Task.isCancelled { break }
                    state = .scanningRegion(index: index + 1, total: sortedRegions.count)

                    let crop = try captureService.crop(
                        image: fullImage,
                        normalizedRect: region.rect
                    )

                    do {
                        let text = try await textExtractor.extractText(
                            from: crop,
                            configuration: profile.ocrConfiguration
                        )
                        regionTexts.append(text)
                    } catch TextExtractorError.noTextFound {
                        regionTexts.append("")
                    }
                }

                if Task.isCancelled { break }

                state = .savingPage
                let pageText = regionTexts.joined(separator: "\n\n")

                switch endDetector.recordPage(pageText) {
                case .end(let reason):
                    finish(reason: reasonDescription(reason))
                    return
                case .duplicate(let attempt):
                    // Pagina non girata: non salvare il testo duplicato, ritenta il voltapagina.
                    state = .retryingPageTurn(
                        attempt: attempt,
                        maxAttempts: EndDetector.duplicateThreshold
                    )
                case .newPage:
                    try textStore?.appendPage(regionTexts: regionTexts)
                    state = .turningPage
                }

                await ensureTargetWindowFrontmost(window)
                try keySimulator.pressKey(profile.pageTurnKey)

                let pageTurnDelay = UInt64(profile.pageTurnDelayMs) * 1_000_000
                try await Task.sleep(nanoseconds: pageTurnDelay)

                let totalWait = profile.scanDelaySeconds
                let step: Double = 0.1
                var remaining = totalWait

                while remaining > 0, !Task.isCancelled {
                    state = .waiting(secondsRemaining: remaining)
                    let sleepTime = min(step, remaining)
                    try await Task.sleep(nanoseconds: UInt64(sleepTime * 1_000_000_000))
                    remaining -= sleepTime
                }
            }
        } catch is CancellationError {
            state = .idle
        } catch WindowResolverError.windowNotFound {
            finish(reason: "Finestra target non trovata.")
        } catch KeySimulatorError.permissionDenied {
            isRunning = false
            textStore?.close()
            textStore = nil
            state = .error("Permesso Accessibilità mancante. Usa il menu BookOCR.")
        } catch {
            state = .error(error.localizedDescription)
            isRunning = false
            textStore?.close()
            textStore = nil
        }
    }

    private func ensureTargetWindowFrontmost(_ window: WindowInfo) async {
        guard WindowResolver.frontmostWindowIDs().first != window.id else { return }

        guard let app = window.scWindow.owningApplication,
              let running = NSRunningApplication(processIdentifier: app.processID) else {
            return
        }

        running.activate()
        try? await Task.sleep(nanoseconds: 300_000_000)
    }

    private func finish(reason: String) {
        textStore?.close()
        textStore = nil
        isRunning = false
        state = .finished(reason: reason)
    }

    private func reasonDescription(_ reason: EndReason) -> String {
        switch reason {
        case .duplicatePage: return "Pagina duplicata rilevata."
        case .maxPagesReached: return "Limite pagine raggiunto."
        case .windowClosed: return "Finestra chiusa."
        }
    }
}
