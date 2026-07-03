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
    var ocrSensitivity: Double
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
        ocrSensitivity: 0.5,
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

    var ocrConfiguration: OCRConfiguration {
        OCRConfiguration(languages: ocrLanguages, sensitivity: ocrSensitivity)
    }

    enum CodingKeys: String, CodingKey {
        case targetWindowID
        case targetWindowBundleID
        case targetWindowTitle
        case regions
        case pageTurnKey
        case scanDelaySeconds
        case pageTurnDelayMs
        case ocrLanguages
        case ocrSensitivity
        case outputDirectoryPath
    }

    init(
        targetWindowID: UInt32?,
        targetWindowBundleID: String?,
        targetWindowTitle: String?,
        regions: [OCRRegion],
        pageTurnKey: KeyBinding,
        scanDelaySeconds: Double,
        pageTurnDelayMs: Int,
        ocrLanguages: [String],
        ocrSensitivity: Double,
        outputDirectoryPath: String
    ) {
        self.targetWindowID = targetWindowID
        self.targetWindowBundleID = targetWindowBundleID
        self.targetWindowTitle = targetWindowTitle
        self.regions = regions
        self.pageTurnKey = pageTurnKey
        self.scanDelaySeconds = scanDelaySeconds
        self.pageTurnDelayMs = pageTurnDelayMs
        self.ocrLanguages = ocrLanguages
        self.ocrSensitivity = ocrSensitivity
        self.outputDirectoryPath = outputDirectoryPath
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        targetWindowID = try container.decodeIfPresent(UInt32.self, forKey: .targetWindowID)
        targetWindowBundleID = try container.decodeIfPresent(String.self, forKey: .targetWindowBundleID)
        targetWindowTitle = try container.decodeIfPresent(String.self, forKey: .targetWindowTitle)
        regions = try container.decode([OCRRegion].self, forKey: .regions)
        pageTurnKey = try container.decode(KeyBinding.self, forKey: .pageTurnKey)
        scanDelaySeconds = try container.decode(Double.self, forKey: .scanDelaySeconds)
        pageTurnDelayMs = try container.decode(Int.self, forKey: .pageTurnDelayMs)
        ocrLanguages = try container.decode([String].self, forKey: .ocrLanguages)
        ocrSensitivity = try container.decodeIfPresent(Double.self, forKey: .ocrSensitivity) ?? 0.5
        outputDirectoryPath = try container.decode(String.self, forKey: .outputDirectoryPath)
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
    case message(String)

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
        case .message(let message):
            return message
        }
    }
}
