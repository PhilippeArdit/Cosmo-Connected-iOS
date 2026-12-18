import Foundation
import Combine
import MessageUI

@MainActor
final class AppModel: ObservableObject {
    let ble = CosmoBleManager()
    let tripTracker = TripTracker()

    @Published var savedDevices: [SavedCosmoDevice] = []
    @Published var angels: [GuardianAngel] = []
    @Published var trips: [TripRecord] = []
    @Published var preferences = AppPreferences()
    @Published var showCrashAlert = false
    @Published var crashSourcePeripheralID: UUID?
    @Published var selectedTab: AppTab = .home

    private var cancellables = Set<AnyCancellable>()
    private var previousCrashIDs: Set<UUID> = []

    enum AppTab: Hashable {
        case home, devices, go, angels, more
    }

    init() {
        savedDevices = LocalStore.loadDevices()
        angels = LocalStore.loadAngels()
        trips = LocalStore.loadTrips().sorted { $0.startedAt > $1.startedAt }
        preferences = LocalStore.loadPreferences()

        ble.$connections
            .receive(on: RunLoop.main)
            .sink { [weak self] connections in
                self?.handleConnections(connections)
            }
            .store(in: &cancellables)
    }

    func completeOnboarding() {
        preferences.hasCompletedOnboarding = true
        LocalStore.savePreferences(preferences)
    }

    func savePreferences() {
        LocalStore.savePreferences(preferences)
    }

    func addOrUpdateDevice(from scanned: ScannedCosmoDevice) {
        if let index = savedDevices.firstIndex(where: { $0.peripheralID == scanned.peripheralID }) {
            savedDevices[index].name = scanned.name
            savedDevices[index].model = scanned.model
            if let mac = scanned.bluetoothMAC {
                savedDevices[index].bluetoothMAC = mac
            }
            savedDevices[index].lastConnectedAt = Date()
        } else {
            savedDevices.append(
                SavedCosmoDevice(
                    peripheralID: scanned.peripheralID,
                    name: scanned.name,
                    model: scanned.model,
                    bluetoothMAC: scanned.bluetoothMAC,
                    lastConnectedAt: Date()
                )
            )
        }
        LocalStore.saveDevices(savedDevices)
    }

    func updateSavedMAC(_ mac: String, for peripheralID: UUID) {
        guard let normalized = CosmoCommands.Remote.normalizeMAC(mac) else { return }
        if let index = savedDevices.firstIndex(where: { $0.peripheralID == peripheralID }) {
            savedDevices[index].bluetoothMAC = normalized
            LocalStore.saveDevices(savedDevices)
        }
        ble.updateBluetoothMAC(normalized, for: peripheralID)
    }

    func removeDevice(_ device: SavedCosmoDevice) {
        savedDevices.removeAll { $0.id == device.id }
        LocalStore.saveDevices(savedDevices)
        if ble.isConnected(device.peripheralID) {
            ble.disconnect(device.peripheralID)
        }
    }

    func saveAngel(_ angel: GuardianAngel) {
        if let index = angels.firstIndex(where: { $0.id == angel.id }) {
            angels[index] = angel
        } else if angels.count < 3 {
            angels.append(angel)
        }
        LocalStore.saveAngels(angels)
    }

    func deleteAngel(_ angel: GuardianAngel) {
        angels.removeAll { $0.id == angel.id }
        LocalStore.saveAngels(angels)
    }

    func finishTrip() {
        guard let trip = tripTracker.stop() else { return }
        trips.insert(trip, at: 0)
        LocalStore.saveTrips(trips)
    }

    func deleteTrip(_ trip: TripRecord) {
        trips.removeAll { $0.id == trip.id }
        LocalStore.saveTrips(trips)
    }

    func dismissCrash(stopDevice: Bool) {
        showCrashAlert = false
        if stopDevice {
            ble.stopCrash(for: crashSourcePeripheralID)
        }
        crashSourcePeripheralID = nil
        previousCrashIDs = Set(ble.connections.filter(\.liveState.isCrash).map(\.peripheralID))
    }

    func crashSMSBody(latitude: Double?, longitude: Double?) -> String {
        let name = preferences.riderName.isEmpty ? "Un proche" : preferences.riderName
        if let latitude, let longitude {
            return "\(name) a peut‑être eu un accident Cosmo. Position : https://maps.apple.com/?ll=\(latitude),\(longitude)"
        }
        return "\(name) a peut‑être eu un accident Cosmo. Merci de le/la contacter rapidement."
    }

    private func handleConnections(_ connections: [ConnectedCosmoDevice]) {
        let crashingIDs = Set(connections.filter(\.liveState.isCrash).map(\.peripheralID))
        if let newCrash = crashingIDs.subtracting(previousCrashIDs).first {
            crashSourcePeripheralID = newCrash
            showCrashAlert = true
        }
        previousCrashIDs = crashingIDs

        for connection in connections where connection.connectionState == .connected {
            persistConnectedDevice(connection)
            if connection.isRemote,
               savedDevices.contains(where: {
                   $0.peripheralID == connection.peripheralID && $0.boundLightPeripheralID != nil
               }),
               !connection.liveState.isBoundToLight {
                ble.markRemoteAlreadyBound(connection.peripheralID)
            }
        }
    }

    private func persistConnectedDevice(_ connection: ConnectedCosmoDevice) {
        if let index = savedDevices.firstIndex(where: { $0.peripheralID == connection.peripheralID }) {
            if !connection.liveState.name.isEmpty {
                savedDevices[index].name = connection.liveState.name
            }
            if !connection.liveState.firmwareVersion.isEmpty {
                savedDevices[index].firmwareVersion = connection.liveState.firmwareVersion
            }
            if !connection.liveState.hardwareVersion.isEmpty {
                savedDevices[index].hardwareVersion = connection.liveState.hardwareVersion
            }
            if let mac = connection.bluetoothMAC {
                savedDevices[index].bluetoothMAC = mac
            }
            savedDevices[index].lastConnectedAt = Date()
            LocalStore.saveDevices(savedDevices)
            return
        }

        savedDevices.append(
            SavedCosmoDevice(
                peripheralID: connection.peripheralID,
                name: connection.displayName,
                model: connection.model,
                bluetoothMAC: connection.bluetoothMAC,
                firmwareVersion: connection.liveState.firmwareVersion.isEmpty ? nil : connection.liveState.firmwareVersion,
                hardwareVersion: connection.liveState.hardwareVersion.isEmpty ? nil : connection.liveState.hardwareVersion,
                lastConnectedAt: Date()
            )
        )
        LocalStore.saveDevices(savedDevices)
    }
}
