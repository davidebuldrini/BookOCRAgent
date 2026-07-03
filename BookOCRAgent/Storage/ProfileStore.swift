import Foundation

@MainActor
final class ProfileStore: ObservableObject {
    @Published var profile: ReaderProfile {
        didSet { save() }
    }

    private let storageKey = "com.bookocragent.readerProfile"

    init() {
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(ReaderProfile.self, from: data) {
            profile = decoded
        } else {
            profile = .default
        }
    }

    func save() {
        guard let data = try? JSONEncoder().encode(profile) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    func addRegion(_ rect: CGRect) {
        let nextOrder = (profile.regions.map(\.order).max() ?? 0) + 1
        let region = OCRRegion(order: nextOrder, normalizedRect: rect)
        profile.regions.append(region)
    }

    func updateRegion(id: UUID, rect: CGRect) {
        guard let index = profile.regions.firstIndex(where: { $0.id == id }) else { return }
        profile.regions[index].normalizedRect = CodableRect(rect: rect)
    }

    func removeLastRegion() {
        guard !profile.regions.isEmpty else { return }
        let maxOrder = profile.regions.map(\.order).max() ?? 0
        profile.regions.removeAll { $0.order == maxOrder }
    }

    func clearRegions() {
        profile.regions.removeAll()
    }
}
