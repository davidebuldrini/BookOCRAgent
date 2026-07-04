import Foundation

@MainActor
final class ProfileStore: ObservableObject {
    @Published var profile: ReaderProfile {
        didSet { save() }
    }

    private let storageKey = "com.bookocragent.readerProfile"

    init() {
        var loaded: ReaderProfile
        if let data = UserDefaults.standard.data(forKey: storageKey),
           let decoded = try? JSONDecoder().decode(ReaderProfile.self, from: data) {
            loaded = decoded
        } else {
            loaded = .default
        }
        loaded.regions = ReaderProfile.normalizedRegions(loaded.regions)
        profile = loaded
    }

    func save() {
        guard let data = try? JSONEncoder().encode(profile) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    func updateRegion(id: UUID, rect: CGRect) {
        guard let index = profile.regions.firstIndex(where: { $0.id == id }) else { return }
        profile.regions[index].normalizedRect = CodableRect(rect: rect)
    }
}
