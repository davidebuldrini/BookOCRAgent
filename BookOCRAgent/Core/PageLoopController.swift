import AppKit
import Foundation
import ScreenCaptureKit

@MainActor
final class PageLoopController: ObservableObject {
    @Published private(set) var state: LoopState = .idle
    @Published private(set) var isRunning = false
    @Published private(set) var hasOpenSession = false
    @Published private(set) var savedPageCount = 0

    private let windowResolver = WindowResolver()
    private let captureService = CaptureService()
    private let textExtractor = TextExtractor()
    private let keySimulator = KeySimulator()
    private let endDetector = EndDetector()

    private var loopTask: Task<Void, Never>?
    private var stepNeedsPageTurnBeforeScan = false
    weak var textSession: ScanTextSession?

    var onScan: ((CGRect, [OCRRegion]) -> Void)?

    private enum RunMode {
        case continuous
        case singleStep
    }

    private enum PageCycleResult {
        case continueLoop
        case finished
        case cancelled
    }

    func start(profile: ReaderProfile) {
        guard !isRunning else { return }

        isRunning = true
        if !hasOpenSession {
            endDetector.reset()
            savedPageCount = textSession?.pageCount ?? 0
        }

        loopTask = Task { [weak self] in
            await self?.runLoop(profile: profile, mode: .continuous)
        }
    }

    func step(profile: ReaderProfile) {
        guard !isRunning else { return }

        isRunning = true
        if !hasOpenSession {
            endDetector.reset()
            savedPageCount = textSession?.pageCount ?? 0
            stepNeedsPageTurnBeforeScan = false
        }

        loopTask = Task { [weak self] in
            await self?.runLoop(profile: profile, mode: .singleStep)
        }
    }

    func pause() {
        guard isRunning else { return }
        loopTask?.cancel()
        handleLoopInterruption()
    }

    func resetPageTracking() {
        endDetector.reset()
        savedPageCount = 0
        stepNeedsPageTurnBeforeScan = false
    }

    func reportIdleError(_ message: String) {
        guard !isRunning else { return }
        state = .error(message)
    }

    func reportIdleMessage(_ message: String) {
        guard !isRunning else { return }
        state = .message(message)
    }

    private func runLoop(profile: ReaderProfile, mode: RunMode) async {
        do {
            beginSession()

            // Page-turn keys must reach the reader, not the control panel.
            let targetWindow = try await windowResolver.resolve(profile: profile)
            await ensureTargetWindowFrontmost(targetWindow)

            switch mode {
            case .continuous:
                while !Task.isCancelled {
                    let result = try await processOnePage(profile: profile, mode: .continuous)
                    switch result {
                    case .continueLoop:
                        continue
                    case .finished:
                        return
                    case .cancelled:
                        handleLoopInterruption()
                        return
                    }
                }
                if Task.isCancelled {
                    handleLoopInterruption()
                }
            case .singleStep:
                let result = try await processOnePage(profile: profile, mode: .singleStep)
                switch result {
                case .continueLoop:
                    isRunning = false
                    loopTask = nil
                    let count = textSession?.pageCount ?? savedPageCount
                    state = .message(
                        count == 1
                            ? "Pagina scansionata."
                            : "Pagina scansionata. (\(count) pagine)"
                    )
                case .finished:
                    return
                case .cancelled:
                    handleLoopInterruption()
                }
            }
        } catch is CancellationError {
            handleLoopInterruption()
        } catch WindowResolverError.windowNotFound {
            finish(reason: "Finestra target non trovata.")
        } catch KeySimulatorError.permissionDenied {
            isRunning = false
            closeSession()
            state = .error("Permesso Accessibilità mancante. Abilita i permessi nel pannello controlli.")
        } catch {
            state = .error(error.localizedDescription)
            isRunning = false
            closeSession()
        }
    }

    private func beginSession() {
        guard !hasOpenSession else { return }
        hasOpenSession = true
    }

    private func processOnePage(profile: ReaderProfile, mode: RunMode) async throws -> PageCycleResult {
        let window = try await windowResolver.resolve(profile: profile)

        if mode == .singleStep, stepNeedsPageTurnBeforeScan {
            state = .turningPage
            try await performPageTurn(profile: profile, window: window)
            if Task.isCancelled { return .cancelled }
        }

        state = .capturing
        onScan?(window.frame, profile.sortedRegions)
        let fullImage = try await captureService.captureWindow(window.scWindow)

        var regionTexts: [String] = []
        let sortedRegions = profile.sortedRegions

        for (index, region) in sortedRegions.enumerated() {
            if Task.isCancelled { return .cancelled }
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

        if Task.isCancelled { return .cancelled }

        state = .savingPage
        let pageText = regionTexts.joined(separator: "\n\n")

        let pageObservation = endDetector.recordPage(pageText)
        switch pageObservation {
        case .end(let reason):
            finish(reason: reasonDescription(reason))
            return .finished
        case .duplicate(let attempt):
            // Pagina non girata: non aggiungere il testo duplicato, ritenta il voltapagina.
            state = .retryingPageTurn(
                attempt: attempt,
                maxAttempts: EndDetector.duplicateThreshold
            )
        case .newPage:
            if textSession?.appendPage(regionTexts: regionTexts) == true {
                savedPageCount = textSession?.pageCount ?? savedPageCount
            }
        }

        switch mode {
        case .continuous:
            if case .newPage = pageObservation {
                state = .turningPage
            }
            try await performPageTurn(profile: profile, window: window)
        case .singleStep:
            if case .newPage = pageObservation {
                stepNeedsPageTurnBeforeScan = true
            }
        }

        if Task.isCancelled { return .cancelled }
        return .continueLoop
    }

    private func performPageTurn(profile: ReaderProfile, window: WindowInfo) async throws {
        await ensureTargetWindowFrontmost(window)
        try keySimulator.pressKey(profile.pageTurnKey)
        let pageTurnDelay = UInt64(profile.pageTurnDelayMs) * 1_000_000
        try await Task.sleep(nanoseconds: pageTurnDelay)
    }

    private func ensureTargetWindowFrontmost(_ window: WindowInfo) async {
        guard let app = window.scWindow.owningApplication,
              let running = NSRunningApplication(processIdentifier: app.processID) else {
            return
        }

        let frontmost = NSWorkspace.shared.frontmostApplication
        let alreadyFrontmostApp = frontmost?.processIdentifier == running.processIdentifier
        let alreadyFrontmostWindow = WindowResolver.frontmostWindowIDs().first == window.id
        if alreadyFrontmostApp && alreadyFrontmostWindow {
            return
        }

        // Control panel may be key while the reader is still the top layer-0 window;
        // activate the reader so page-turn key events are delivered there.
        _ = running.activate(from: .current)
        try? await Task.sleep(nanoseconds: 300_000_000)
    }

    private func handleLoopInterruption() {
        isRunning = false
        loopTask = nil
        guard hasOpenSession else {
            state = .idle
            return
        }
        if case .finished = state { return }
        state = .paused
    }

    private func finish(reason: String) {
        closeSession()
        isRunning = false
        loopTask = nil
        state = .finished(reason: reason)
    }

    private func closeSession() {
        hasOpenSession = false
        stepNeedsPageTurnBeforeScan = false
    }

    private func reasonDescription(_ reason: EndReason) -> String {
        switch reason {
        case .duplicatePage: return "Pagina duplicata rilevata."
        case .maxPagesReached: return "Limite pagine raggiunto."
        case .windowClosed: return "Finestra chiusa."
        }
    }
}
