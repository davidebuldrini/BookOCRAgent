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
    /// Fraction of image height (Vision `minimumTextHeight`), range 0...1.
    var minimumTextHeight: Double
    var outputDirectoryPath: String

    static let defaultMinimumTextHeight: Double = 0.03125

    static let `default` = ReaderProfile(
        targetWindowID: nil,
        targetWindowBundleID: nil,
        targetWindowTitle: nil,
        regions: [.default],
        pageTurnKey: .rightArrow,
        scanDelaySeconds: 2.0,
        pageTurnDelayMs: 1000,
        ocrLanguages: ["it-IT", "en-US"],
        minimumTextHeight: defaultMinimumTextHeight,
        outputDirectoryPath: defaultOutputPath
    )

    /// Ensures the profile has exactly one OCR region (default if empty, first by order if many).
    static func normalizedRegions(_ regions: [OCRRegion]) -> [OCRRegion] {
        if regions.isEmpty {
            return [.default]
        }
        if let first = regions.sorted(by: { $0.order < $1.order }).first, regions.count > 1 {
            return [first]
        }
        return regions
    }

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
        OCRConfiguration(
            languages: ocrLanguages,
            minimumTextHeight: Float(minimumTextHeight)
        )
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
        case minimumTextHeight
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
        minimumTextHeight: Double,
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
        self.minimumTextHeight = Self.clampedMinimumTextHeight(minimumTextHeight)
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
        outputDirectoryPath = try container.decode(String.self, forKey: .outputDirectoryPath)

        if let height = try container.decodeIfPresent(Double.self, forKey: .minimumTextHeight) {
            minimumTextHeight = Self.clampedMinimumTextHeight(height)
        } else if let sensitivity = try container.decodeIfPresent(Double.self, forKey: .ocrSensitivity) {
            minimumTextHeight = Self.minimumTextHeight(fromLegacySensitivity: sensitivity)
        } else {
            minimumTextHeight = Self.defaultMinimumTextHeight
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(targetWindowID, forKey: .targetWindowID)
        try container.encodeIfPresent(targetWindowBundleID, forKey: .targetWindowBundleID)
        try container.encodeIfPresent(targetWindowTitle, forKey: .targetWindowTitle)
        try container.encode(regions, forKey: .regions)
        try container.encode(pageTurnKey, forKey: .pageTurnKey)
        try container.encode(scanDelaySeconds, forKey: .scanDelaySeconds)
        try container.encode(pageTurnDelayMs, forKey: .pageTurnDelayMs)
        try container.encode(ocrLanguages, forKey: .ocrLanguages)
        try container.encode(minimumTextHeight, forKey: .minimumTextHeight)
        try container.encode(outputDirectoryPath, forKey: .outputDirectoryPath)
    }

    static func clampedMinimumTextHeight(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    /// Maps legacy `ocrSensitivity` (0...1) to `minimumTextHeight`.
    private static func minimumTextHeight(fromLegacySensitivity sensitivity: Double) -> Double {
        let clamped = min(max(sensitivity, 0), 1)
        let low = 0.05
        let standard = defaultMinimumTextHeight
        let high = 0.005

        if clamped <= 0.5 {
            let t = clamped / 0.5
            return low + t * (standard - low)
        }

        let t = (clamped - 0.5) / 0.5
        return standard + t * (high - standard)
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
