import Foundation

enum LocalStore {
    private static let devicesKey = "cosmo.savedDevices"
    private static let angelsKey = "cosmo.angels"
    private static let tripsKey = "cosmo.trips"
    private static let preferencesKey = "cosmo.preferences"

    static func loadDevices() -> [SavedCosmoDevice] {
        decode([SavedCosmoDevice].self, key: devicesKey) ?? []
    }

    static func saveDevices(_ devices: [SavedCosmoDevice]) {
        encode(devices, key: devicesKey)
    }

    static func loadAngels() -> [GuardianAngel] {
        decode([GuardianAngel].self, key: angelsKey) ?? []
    }

    static func saveAngels(_ angels: [GuardianAngel]) {
        encode(angels, key: angelsKey)
    }

    static func loadTrips() -> [TripRecord] {
        decode([TripRecord].self, key: tripsKey) ?? []
    }

    static func saveTrips(_ trips: [TripRecord]) {
        encode(trips, key: tripsKey)
    }

    static func loadPreferences() -> AppPreferences {
        decode(AppPreferences.self, key: preferencesKey) ?? AppPreferences()
    }

    static func savePreferences(_ preferences: AppPreferences) {
        encode(preferences, key: preferencesKey)
    }

    private static func encode<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    private static func decode<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }
}
