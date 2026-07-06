import Foundation

struct ReaderProfile: Codable {
    var targetWindowID: UInt32?
    var targetWindowBundleID: String?
    var targetWindowTitle: String?
    var regions: [OCRRegion]
    var pageTurnKey: KeyBinding
    var pageTurnDelayMs: Int
    /// Fraction of image height (Vision `minimumTextHeight`), range 0...1.
    var minimumTextHeight: Double

    static let defaultMinimumTextHeight: Double = 0.20

    static let `default` = ReaderProfile(
        targetWindowID: nil,
        targetWindowBundleID: nil,
        targetWindowTitle: nil,
        regions: [.default],
        pageTurnKey: .rightArrow,
        pageTurnDelayMs: 200,
        minimumTextHeight: defaultMinimumTextHeight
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

    var sortedRegions: [OCRRegion] {
        regions.sorted { $0.order < $1.order }
    }

    var ocrConfiguration: OCRConfiguration {
        OCRConfiguration(minimumTextHeight: Float(minimumTextHeight))
    }

    enum CodingKeys: String, CodingKey {
        case targetWindowID
        case targetWindowBundleID
        case targetWindowTitle
        case regions
        case pageTurnKey
        case pageTurnDelayMs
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
        pageTurnDelayMs: Int,
        minimumTextHeight: Double
    ) {
        self.targetWindowID = targetWindowID
        self.targetWindowBundleID = targetWindowBundleID
        self.targetWindowTitle = targetWindowTitle
        self.regions = regions
        self.pageTurnKey = pageTurnKey
        self.pageTurnDelayMs = Self.clampedPageTurnDelayMs(pageTurnDelayMs)
        self.minimumTextHeight = Self.clampedMinimumTextHeight(minimumTextHeight)
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        targetWindowID = try container.decodeIfPresent(UInt32.self, forKey: .targetWindowID)
        targetWindowBundleID = try container.decodeIfPresent(String.self, forKey: .targetWindowBundleID)
        targetWindowTitle = try container.decodeIfPresent(String.self, forKey: .targetWindowTitle)
        regions = try container.decode([OCRRegion].self, forKey: .regions)
        pageTurnKey = try container.decode(KeyBinding.self, forKey: .pageTurnKey)
        pageTurnDelayMs = Self.clampedPageTurnDelayMs(
            try container.decode(Int.self, forKey: .pageTurnDelayMs)
        )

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
        try container.encode(pageTurnDelayMs, forKey: .pageTurnDelayMs)
        try container.encode(minimumTextHeight, forKey: .minimumTextHeight)
    }

    static func clampedMinimumTextHeight(_ value: Double) -> Double {
        min(max(value, 0), 1)
    }

    static func clampedPageTurnDelayMs(_ value: Int) -> Int {
        min(max(value, 0), 60_000)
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
    case paused
    case finished(reason: String)
    case error(String)
    case message(String)

    var statusText: String {
        switch self {
        case .idle:
            return "Idle"
        case .capturing:
            return "Capturing screen..."
        case .scanningRegion(let index, let total):
            return "Scanning column \(index)/\(total)"
        case .savingPage:
            return "Appending text..."
        case .turningPage:
            return "Turning page..."
        case .retryingPageTurn(let attempt, let maxAttempts):
            return "Page did not turn, retrying (\(attempt)/\(maxAttempts))"
        case .paused:
            return "Paused"
        case .finished(let reason):
            return "Finished: \(reason)"
        case .error(let message):
            return "Error: \(message)"
        case .message(let message):
            return message
        }
    }
}
