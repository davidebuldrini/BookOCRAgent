import Foundation

struct ReaderProfile: Codable {
    var targetWindowID: UInt32?
    var targetWindowBundleID: String?
    var targetWindowTitle: String?
    var regions: [OCRRegion]
    var pageTurnKey: KeyBinding
    var scanDelaySeconds: Double
    var pageTurnDelayMs: Int
    var ocrLanguages: [String]
    var outputDirectoryPath: String

    static let `default` = ReaderProfile(
        targetWindowID: nil,
        targetWindowBundleID: nil,
        targetWindowTitle: nil,
        regions: [],
        pageTurnKey: .rightArrow,
        scanDelaySeconds: 2.0,
        pageTurnDelayMs: 1000,
        ocrLanguages: ["it-IT", "en-US"],
        outputDirectoryPath: defaultOutputPath
    )

    private static var defaultOutputPath: String {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return docs.appendingPathComponent("BookOCR", isDirectory: true).path
    }

    var outputDirectory: URL {
        URL(fileURLWithPath: outputDirectoryPath, isDirectory: true)
    }

    var sortedRegions: [OCRRegion] {
        regions.sorted { $0.order < $1.order }
    }
}

enum LoopState: Equatable {
    case idle
    case capturing
    case scanningRegion(index: Int, total: Int)
    case savingPage
    case turningPage
    case retryingPageTurn(attempt: Int, maxAttempts: Int)
    case waiting(secondsRemaining: Double)
    case finished(reason: String)
    case error(String)

    var statusText: String {
        switch self {
        case .idle:
            return "Inattivo"
        case .capturing:
            return "Cattura schermo..."
        case .scanningRegion(let index, let total):
            return "Scansione colonna \(index)/\(total)"
        case .savingPage:
            return "Salvataggio pagina..."
        case .turningPage:
            return "Voltapagina..."
        case .retryingPageTurn(let attempt, let maxAttempts):
            return "Pagina non girata, ritento (\(attempt)/\(maxAttempts))"
        case .waiting(let seconds):
            return String(format: "Attesa %.1fs", seconds)
        case .finished(let reason):
            return "Fine: \(reason)"
        case .error(let message):
            return "Errore: \(message)"
        }
    }
}
