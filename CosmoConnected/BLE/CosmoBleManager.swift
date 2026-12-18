import CoreBluetooth
import Foundation
import Combine

@MainActor
final class CosmoBleManager: NSObject, ObservableObject {
    static let maxConnections = 2

    @Published private(set) var bluetoothReady = false
    @Published private(set) var isScanning = false
    @Published private(set) var scannedDevices: [ScannedCosmoDevice] = []
    @Published private(set) var connections: [ConnectedCosmoDevice] = []
    @Published var selectedPeripheralID: UUID?
    @Published var lastError: String?
    @Published var lastStatusMessage: String?

    private var central: CBCentralManager!
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var characteristicsByPeripheral: [UUID: [CBUUID: CBCharacteristic]] = [:]
    private var pendingModels: [UUID: CosmoDeviceModel] = [:]
    private var pendingMACs: [UUID: String] = [:]
    private var reconnectTargets: [UUID: SavedCosmoDevice] = [:]
    private var knownPeripherals: [UUID: CBPeripheral] = [:]
    private var lastBikeStateRaw: [UInt8]?
    private var keepaliveTimer: Timer?
    /// Opportunistic advertising sniff to recover Ride MAC when reconnecting without a prior scan.
    private var macHarvestActive = false
    /// True when scan was started only to recover MAC (safe to auto-stop).
    private var macHarvestScanOwned = false
    private var macHarvestTimeout: Timer?
    /// Remote peripheral awaiting bind write confirmation, then forced disconnect.
    private var pendingBindRemoteID: UUID?
    private var pendingBindPayloadHex: String?
    private var pendingBindDisconnectRideID: UUID?

    var connectedCount: Int {
        connections.filter { $0.connectionState == .connected || $0.connectionState == .connecting }.count
    }

    var hasConnectedDevice: Bool {
        connections.contains { $0.connectionState == .connected }
    }

    var selectedConnection: ConnectedCosmoDevice? {
        if let selectedPeripheralID,
           let match = connections.first(where: { $0.peripheralID == selectedPeripheralID }) {
            return match
        }
        return connections.first { $0.connectionState == .connected }
    }

    var anyCrashPeripheralID: UUID? {
        connections.first(where: { $0.liveState.isCrash })?.peripheralID
    }

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    func startScan() {
        startScan(clearResults: true, macHarvest: false)
    }

    func stopScan() {
        macHarvestTimeout?.invalidate()
        macHarvestTimeout = nil
        macHarvestActive = false
        macHarvestScanOwned = false
        isScanning = false
        central.stopScan()
    }

    /// Scan pairing UI: clear list, allow duplicate adv packets so manufacturer data (MAC) arrives reliably.
    private func startScan(clearResults: Bool, macHarvest: Bool) {
        guard bluetoothReady else {
            lastError = "Bluetooth indisponible. Activez-le dans Réglages."
            return
        }
        if clearResults {
            scannedDevices.removeAll()
        }
        macHarvestActive = macHarvest
        macHarvestScanOwned = macHarvest
        isScanning = true
        // Duplicates help: iOS often delivers the company ID / MAC only on a later advertising event.
        central.scanForPeripherals(
            withServices: nil,
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: true]
        )
    }

    /// If a connected Ride/Bike has no MAC yet, sniff advertising until Manufacturer Data yields one.
    func harvestMACFromAdvertisingIfNeeded() {
        let missing = connectedLights.contains { $0.bluetoothMAC == nil }
            || connections.contains {
                $0.isLight
                    && ($0.connectionState == .connected || $0.connectionState == .connecting)
                    && $0.bluetoothMAC == nil
                    && pendingMACs[$0.peripheralID] == nil
            }
        guard missing, bluetoothReady else { return }
        if isScanning {
            // Pairing scan already running: mark harvest so MAC is applied when adv arrives.
            macHarvestActive = true
        } else {
            startScan(clearResults: false, macHarvest: true)
        }
        lastStatusMessage = "Lecture de la MAC Ride depuis le Manufacturer Data BLE…"
        macHarvestTimeout?.invalidate()
        macHarvestTimeout = Timer.scheduledTimer(withTimeInterval: 12, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.macHarvestActive else { return }
                self.macHarvestActive = false
                self.macHarvestTimeout = nil
                if self.macHarvestScanOwned {
                    self.stopScan()
                }
                if self.connectedLights.contains(where: { $0.bluetoothMAC == nil }) {
                    self.lastError = "MAC Ride introuvable dans l’advertising. Approchez le Ride allumé, ou saisissez la MAC manuellement."
                }
            }
        }
    }

    private func stopMACHarvestIfComplete() {
        guard macHarvestActive else { return }
        let stillMissing = connections.contains {
            $0.isLight
                && ($0.connectionState == .connected || $0.connectionState == .connecting)
                && $0.bluetoothMAC == nil
                && pendingMACs[$0.peripheralID] == nil
        }
        guard !stillMissing else { return }

        let owned = macHarvestScanOwned
        macHarvestActive = false
        macHarvestTimeout?.invalidate()
        macHarvestTimeout = nil
        lastStatusMessage = "MAC Ride récupérée depuis le Manufacturer Data."
        if owned {
            stopScan()
        }
    }

    /// Apply Manufacturer Data → MAC onto scan list, pending map, and any live connection.
    private func applyManufacturerMAC(
        peripheralID: UUID,
        best: String?,
        candidates: [String],
        hex: String
    ) {
        guard let best else { return }
        pendingMACs[peripheralID] = best

        if let index = scannedDevices.firstIndex(where: { $0.peripheralID == peripheralID }) {
            let previous = scannedDevices[index]
            scannedDevices[index] = ScannedCosmoDevice(
                id: previous.id,
                peripheralID: previous.peripheralID,
                name: previous.name,
                model: previous.model,
                rssi: previous.rssi,
                bluetoothMAC: best,
                macCandidates: candidates.isEmpty ? previous.macCandidates : candidates,
                manufacturerPayloadHex: hex
            )
        }

        if connections.contains(where: { $0.peripheralID == peripheralID }) {
            updateConnection(peripheralID: peripheralID) { connection in
                connection.bluetoothMAC = best
                if !candidates.isEmpty {
                    connection.macCandidates = candidates
                }
                connection.manufacturerPayloadHex = hex
            }
        }

        stopMACHarvestIfComplete()
    }

    func connect(to device: ScannedCosmoDevice) {
        guard canAcceptNewConnection(peripheralID: device.peripheralID) else { return }
        guard let peripheral = knownPeripherals[device.peripheralID] else {
            lastError = "Périphérique introuvable."
            return
        }
        stopScan()
        beginConnect(
            peripheral: peripheral,
            model: device.model,
            displayName: device.name,
            bluetoothMAC: device.bluetoothMAC,
            macCandidates: device.macCandidates,
            manufacturerPayloadHex: device.manufacturerPayloadHex
        )
    }

    func connect(saved: SavedCosmoDevice) {
        guard canAcceptNewConnection(peripheralID: saved.peripheralID) else { return }

        if let existing = connections.first(where: { $0.peripheralID == saved.peripheralID }),
           existing.connectionState == .connected || existing.connectionState == .connecting {
            selectedPeripheralID = saved.peripheralID
            return
        }

        reconnectTargets[saved.peripheralID] = saved
        pendingModels[saved.peripheralID] = saved.model
        if let mac = saved.bluetoothMAC {
            pendingMACs[saved.peripheralID] = mac
        }

        if let peripheral = knownPeripherals[saved.peripheralID] {
            beginConnect(peripheral: peripheral, model: saved.model, displayName: saved.name, bluetoothMAC: saved.bluetoothMAC)
            return
        }

        let retrieved = central.retrievePeripherals(withIdentifiers: [saved.peripheralID])
        if let peripheral = retrieved.first {
            knownPeripherals[peripheral.identifier] = peripheral
            beginConnect(peripheral: peripheral, model: saved.model, displayName: saved.name, bluetoothMAC: saved.bluetoothMAC)
        } else {
            upsertConnection(
                ConnectedCosmoDevice(
                    peripheralID: saved.peripheralID,
                    model: saved.model,
                    connectionState: .connecting,
                    liveState: DeviceLiveState(name: saved.name),
                    bluetoothMAC: saved.bluetoothMAC
                )
            )
            // Reconnect via advertising; manufacturer data will also refill a missing MAC.
            startScan(clearResults: false, macHarvest: saved.model.family == .bike && saved.bluetoothMAC == nil)
        }
    }

    func disconnect(_ peripheralID: UUID? = nil) {
        let targetID = peripheralID ?? selectedPeripheralID ?? connections.first?.peripheralID
        guard let targetID, let peripheral = peripherals[targetID] ?? knownPeripherals[targetID] else { return }
        updateConnection(peripheralID: targetID) { $0.connectionState = .disconnecting }
        central.cancelPeripheralConnection(peripheral)
    }

    func disconnectAll() {
        connections.map(\.peripheralID).forEach { disconnect($0) }
    }

    func select(_ peripheralID: UUID) {
        guard connections.contains(where: { $0.peripheralID == peripheralID }) else { return }
        selectedPeripheralID = peripheralID
    }

    func setTurnSignal(_ signal: TurnSignal, for peripheralID: UUID? = nil) {
        guard let session = session(for: peripheralID), session.model.family == .bike else { return }
        switch signal {
        case .off: sendBikeCommand(CosmoCommands.Bike.turnSignalOff, to: session.peripheralID)
        case .right: sendBikeCommand(CosmoCommands.Bike.turnSignalRight, to: session.peripheralID)
        case .left: sendBikeCommand(CosmoCommands.Bike.turnSignalLeft, to: session.peripheralID)
        }
    }

    func setWarning(_ on: Bool, for peripheralID: UUID? = nil) {
        guard let session = session(for: peripheralID) else { return }
        switch session.model.family {
        case .bike:
            sendBikeCommand(CosmoCommands.Bike.setWarning(on), to: session.peripheralID)
        case .moto:
            sendMotoCommand(on ? CosmoCommands.Moto.warningOn : CosmoCommands.Moto.warningOff, to: session.peripheralID)
        default:
            break
        }
    }

    func setPositionLight(_ on: Bool, for peripheralID: UUID? = nil) {
        guard let session = session(for: peripheralID) else { return }
        switch session.model.family {
        case .bike:
            sendBikeCommand(CosmoCommands.Bike.setPositionLight(on), to: session.peripheralID)
        case .moto:
            sendMotoCommand(on ? CosmoCommands.Moto.positionOn : CosmoCommands.Moto.positionOff, to: session.peripheralID)
        default:
            break
        }
    }

    func setBrightness(_ percent: Int, for peripheralID: UUID? = nil) {
        guard let session = session(for: peripheralID), session.model.family == .bike else { return }
        sendBikeCommand(CosmoCommands.Bike.setBrightness(UInt8(clamping: percent)), to: session.peripheralID)
    }

    func setAutoBrightness(_ on: Bool, for peripheralID: UUID? = nil) {
        guard let session = session(for: peripheralID), session.model.family == .bike else { return }
        sendBikeCommand(CosmoCommands.Bike.setAutoBrightness(on), to: session.peripheralID)
    }

    func setBrakeEnabled(_ on: Bool, for peripheralID: UUID? = nil) {
        guard let session = session(for: peripheralID), session.model.family == .bike else { return }
        sendBikeCommand(CosmoCommands.Bike.setBrakeEnabled(on), to: session.peripheralID)
    }

    func setBrakeSensitivity(_ value: Int, for peripheralID: UUID? = nil) {
        guard let session = session(for: peripheralID), session.model.family == .bike else { return }
        sendBikeCommand(CosmoCommands.Bike.setBrakeSensitivity(UInt8(clamping: value)), to: session.peripheralID)
    }

    func setBrakeProfile(_ profile: BrakeProfile, for peripheralID: UUID? = nil) {
        guard let session = session(for: peripheralID), session.model.family == .moto else { return }
        sendMotoCommand(CosmoCommands.Moto.setBrakeProfile(UInt8(profile.rawValue)), to: session.peripheralID)
    }

    func setSleepDelay(minutes: Int, for peripheralID: UUID? = nil) {
        guard let session = session(for: peripheralID), session.model.family == .bike else { return }
        sendBikeCommand(CosmoCommands.Bike.setSleepDelay(minutes: UInt8(clamping: minutes)), to: session.peripheralID)
    }

    func stopCrash(for peripheralID: UUID? = nil) {
        let targets: [UUID] = {
            if let peripheralID { return [peripheralID] }
            let crashing = connections.filter(\.liveState.isCrash).map(\.peripheralID)
            if !crashing.isEmpty { return crashing }
            if let selected = selectedConnection?.peripheralID { return [selected] }
            return []
        }()

        for id in targets {
            guard let session = connections.first(where: { $0.peripheralID == id }) else { continue }
            switch session.model.family {
            case .bike:
                sendBikeCommand(CosmoCommands.Bike.stopCrash, to: id)
            case .moto:
                sendMotoCommand(CosmoCommands.Moto.warningOff, to: id)
                updateConnection(peripheralID: id) { $0.liveState.isCrash = false }
            default:
                updateConnection(peripheralID: id) { $0.liveState.isCrash = false }
            }
        }
    }

    func powerOff(for peripheralID: UUID? = nil) {
        guard let session = session(for: peripheralID) else { return }
        switch session.model.family {
        case .bike:
            sendBikeCommand(CosmoCommands.Bike.powerOff, to: session.peripheralID)
        case .moto:
            sendMotoCommand(CosmoCommands.Moto.powerOff, to: session.peripheralID)
        case .remote:
            sendRemoteCommand(CosmoCommands.Remote.powerOff, to: session.peripheralID)
        default:
            break
        }
    }

    func rename(_ name: String, for peripheralID: UUID? = nil) {
        guard let session = session(for: peripheralID) else { return }
        let data = Data(name.prefix(20).utf8)
        switch session.model.family {
        case .bike: write(data, uuid: BleUUIDs.bikeName, to: session.peripheralID)
        case .moto: write(data, uuid: BleUUIDs.motoName, to: session.peripheralID)
        case .remote: write(data, uuid: BleUUIDs.remoteName, to: session.peripheralID)
        default: break
        }
        updateConnection(peripheralID: session.peripheralID) { $0.liveState.name = name }
    }

    /// Writes the Ride/Bike MAC into the Remote bind slot (SDK opcode 0x11).
    /// - Parameter disconnectAfter: when true (pairing flow), disconnect remote + Ride after ACK
    ///   so the remote can talk to the Ride directly. When false, keep both connected (phone bridge).
    @discardableResult
    func bindRemoteToLight(
        remoteID: UUID? = nil,
        lightID: UUID? = nil,
        lightMACOverride: String? = nil,
        disconnectAfter: Bool = true
    ) -> Bool {
        guard let remote = session(for: remoteID), remote.isRemote else {
            lastError = "Connectez d’abord la télécommande Cosmo."
            return false
        }

        let light = lightID.flatMap { session(for: $0) }
            ?? connections.first(where: { $0.isLight && $0.connectionState == .connected })

        let mac = CosmoCommands.Remote.normalizeMAC(
            lightMACOverride
                ?? light?.bluetoothMAC
                ?? ""
        )

        guard let mac, let payload = CosmoCommands.Remote.bindSlot1(mac: mac) else {
            harvestMACFromAdvertisingIfNeeded()
            lastError = "Adresse MAC du Cosmo Ride introuvable. Scan Manufacturer Data en cours, ou saisissez AA:BB:CC:DD:EE:FF."
            return false
        }

        let payloadHex = payload.map { String(format: "%02X", $0) }.joined(separator: " ")
        reconnectTargets.removeValue(forKey: remote.peripheralID)

        // Prefer write-with-response like the Android SDK — withoutResponse can drop the bind.
        write(Data(payload), uuid: BleUUIDs.remoteCommand, to: remote.peripheralID, preferResponse: true)
        updateConnection(peripheralID: remote.peripheralID) { $0.liveState.isBoundToLight = true }
        lastError = nil

        if disconnectAfter {
            pendingBindRemoteID = remote.peripheralID
            pendingBindPayloadHex = payloadHex
            pendingBindDisconnectRideID = light?.peripheralID
            if let lightID = light?.peripheralID {
                reconnectTargets.removeValue(forKey: lightID)
            }
            lastStatusMessage = "Bind 0x11 en cours → MAC \(mac) · [\(payloadHex)]. Après ACK : déconnexion pour lien direct remote↔Ride."
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { [weak self] in
                guard let self, self.pendingBindRemoteID == remote.peripheralID else { return }
                self.finishBindByDisconnecting(remoteID: remote.peripheralID, reason: "timeout écriture")
            }
        } else {
            pendingBindRemoteID = nil
            pendingBindPayloadHex = nil
            pendingBindDisconnectRideID = nil
            lastStatusMessage = "Bind 0x11 envoyé → MAC \(mac) · [\(payloadHex)]. Les deux restent connectés (relais app)."
        }
        return true
    }

    private func finishBindByDisconnecting(remoteID: UUID, reason: String) {
        guard pendingBindRemoteID == remoteID else { return }
        let payloadHex = pendingBindPayloadHex ?? "?"
        let rideID = pendingBindDisconnectRideID
        pendingBindRemoteID = nil
        pendingBindPayloadHex = nil
        pendingBindDisconnectRideID = nil

        if let peripheral = peripherals[remoteID] {
            central.cancelPeripheralConnection(peripheral)
        }
        if let rideID, let ride = peripherals[rideID] {
            // Ride must advertise again so the remote can connect as central.
            central.cancelPeripheralConnection(ride)
        }

        lastStatusMessage = "Bind appliqué (\(reason)) [\(payloadHex)]. Remote + Ride déconnectés. Ride allumé seul → un bouton remote. 3 LED = échec ; sinon lien direct OK. Vous pourrez ensuite reconnecter les deux à l’app."
    }

    func updateBluetoothMAC(_ mac: String, for peripheralID: UUID) {
        guard let normalized = CosmoCommands.Remote.normalizeMAC(mac) else {
            lastError = "Format MAC invalide (attendu XX:XX:XX:XX:XX:XX)."
            return
        }
        pendingMACs[peripheralID] = normalized
        updateConnection(peripheralID: peripheralID) { $0.bluetoothMAC = normalized }
    }

    func isConnected(_ peripheralID: UUID) -> Bool {
        connections.contains { $0.peripheralID == peripheralID && $0.connectionState == .connected }
    }

    func connection(for peripheralID: UUID) -> ConnectedCosmoDevice? {
        connections.first { $0.peripheralID == peripheralID }
    }

    var connectedLights: [ConnectedCosmoDevice] {
        connections.filter { $0.isLight && $0.connectionState == .connected }
    }

    var connectedRemotes: [ConnectedCosmoDevice] {
        connections.filter { $0.isRemote && $0.connectionState == .connected }
    }

    // MARK: - Private

    private func canAcceptNewConnection(peripheralID: UUID) -> Bool {
        if connections.contains(where: {
            $0.peripheralID == peripheralID && ($0.connectionState == .connected || $0.connectionState == .connecting)
        }) {
            return true
        }
        if connectedCount >= Self.maxConnections {
            lastError = "Deux appareils Cosmo maximum. Déconnectez-en un pour en ajouter un autre."
            return false
        }
        return true
    }

    private func beginConnect(
        peripheral: CBPeripheral,
        model: CosmoDeviceModel,
        displayName: String,
        bluetoothMAC: String?,
        macCandidates: [String] = [],
        manufacturerPayloadHex: String? = nil
    ) {
        pendingModels[peripheral.identifier] = model
        if let bluetoothMAC {
            pendingMACs[peripheral.identifier] = bluetoothMAC
        }
        peripherals[peripheral.identifier] = peripheral
        peripheral.delegate = self
        let scanned = scannedDevices.first(where: { $0.peripheralID == peripheral.identifier })
        upsertConnection(
            ConnectedCosmoDevice(
                peripheralID: peripheral.identifier,
                model: model,
                connectionState: .connecting,
                liveState: DeviceLiveState(name: displayName),
                bluetoothMAC: bluetoothMAC ?? pendingMACs[peripheral.identifier] ?? scanned?.bluetoothMAC,
                macCandidates: macCandidates.isEmpty ? (scanned?.macCandidates ?? []) : macCandidates,
                manufacturerPayloadHex: manufacturerPayloadHex ?? scanned?.manufacturerPayloadHex
            )
        )
        selectedPeripheralID = peripheral.identifier
        central.connect(peripheral, options: nil)
    }

    private func session(for peripheralID: UUID?) -> ConnectedCosmoDevice? {
        if let peripheralID {
            return connections.first { $0.peripheralID == peripheralID && $0.connectionState == .connected }
        }
        return selectedConnection.flatMap { $0.connectionState == .connected ? $0 : nil }
    }

    private func sendBikeCommand(_ bytes: [UInt8], to peripheralID: UUID) {
        write(bytes, uuid: BleUUIDs.bikeCommand, to: peripheralID)
    }

    private func sendMotoCommand(_ bytes: [UInt8], to peripheralID: UUID) {
        write(bytes, uuid: BleUUIDs.motoCommand, to: peripheralID)
    }

    private func sendRemoteCommand(_ bytes: [UInt8], to peripheralID: UUID) {
        write(bytes, uuid: BleUUIDs.remoteCommand, to: peripheralID)
    }

    private func write(_ bytes: [UInt8], uuid: CBUUID, to peripheralID: UUID) {
        write(Data(bytes), uuid: uuid, to: peripheralID)
    }

    private func write(
        _ data: Data,
        uuid: CBUUID,
        to peripheralID: UUID,
        preferResponse: Bool = false
    ) {
        guard let peripheral = peripherals[peripheralID],
              let characteristic = characteristicsByPeripheral[peripheralID]?[uuid] else {
            lastError = "Caractéristique BLE indisponible."
            return
        }
        let type: CBCharacteristicWriteType
        if preferResponse, characteristic.properties.contains(.write) {
            // Android SDK defaults to WithResponse for commands (critical for bind 0x11).
            type = .withResponse
        } else if characteristic.properties.contains(.writeWithoutResponse) {
            type = .withoutResponse
        } else {
            type = .withResponse
        }
        peripheral.writeValue(data, for: characteristic, type: type)
    }

    private func discoverServices(for peripheral: CBPeripheral, model: CosmoDeviceModel) {
        switch model.family {
        case .bike:
            peripheral.discoverServices([BleUUIDs.bikeDVS, BleUUIDs.bikeDRX, BleUUIDs.bikeDTX])
        case .remote:
            peripheral.discoverServices([BleUUIDs.remoteDVS, BleUUIDs.remoteDRX, BleUUIDs.remoteDTX])
        case .moto:
            peripheral.discoverServices([BleUUIDs.motoCustom, BleUUIDs.motoBatteryService, BleUUIDs.motoDeviceInfo])
        case .unsupported:
            lastError = "Cosmo Vision n’est pas pris en charge dans cette application."
            disconnect(peripheral.identifier)
        }
    }

    private func upsertScanned(_ device: ScannedCosmoDevice) {
        if let index = scannedDevices.firstIndex(where: { $0.peripheralID == device.peripheralID }) {
            scannedDevices[index] = device
        } else {
            scannedDevices.append(device)
        }
        scannedDevices.sort { $0.rssi > $1.rssi }
    }

    private func upsertConnection(_ connection: ConnectedCosmoDevice) {
        if let index = connections.firstIndex(where: { $0.peripheralID == connection.peripheralID }) {
            connections[index] = connection
        } else {
            connections.append(connection)
        }
        if selectedPeripheralID == nil {
            selectedPeripheralID = connection.peripheralID
        }
    }

    private func updateConnection(peripheralID: UUID, mutate: (inout ConnectedCosmoDevice) -> Void) {
        guard let index = connections.firstIndex(where: { $0.peripheralID == peripheralID }) else { return }
        var updated = connections[index]
        mutate(&updated)
        connections[index] = updated
    }

    private func removeConnection(peripheralID: UUID) {
        connections.removeAll { $0.peripheralID == peripheralID }
        peripherals.removeValue(forKey: peripheralID)
        characteristicsByPeripheral.removeValue(forKey: peripheralID)
        pendingModels.removeValue(forKey: peripheralID)
        reconnectTargets.removeValue(forKey: peripheralID)
        if selectedPeripheralID == peripheralID {
            selectedPeripheralID = connections.first(where: { $0.connectionState == .connected })?.peripheralID
                ?? connections.first?.peripheralID
        }
        evaluateKeepalive()
    }

    private func parseManufacturerData(_ data: Data) -> (companyID: UInt16, payload: Data)? {
        guard data.count >= 2 else { return nil }
        let companyID = UInt16(data[0]) | (UInt16(data[1]) << 8)
        return (companyID, data.dropFirst(2))
    }

    private func extractMACInfo(from manufacturerPayload: Data) -> (best: String?, candidates: [String], hex: String) {
        let info = MACDiscovery.candidates(from: manufacturerPayload)
        return (info.best, info.all, info.hex)
    }

    private func bridgeRemoteActionToLights(rawData: Data) {
        let lights = connectedLights
        guard !lights.isEmpty else {
            for remote in connectedRemotes {
                sendRemoteCommand(CosmoCommands.Remote.noBikeAvailable, to: remote.peripheralID)
            }
            return
        }
        let bytes = Array(rawData)
        for light in lights {
            sendBikeCommand(bytes, to: light.peripheralID)
        }
    }

    private func bridgeBikeStateToRemotes(rawData: Data) {
        let bytes = Array(rawData)
        lastBikeStateRaw = bytes
        let remotes = connectedRemotes
        guard !remotes.isEmpty else { return }
        let payload = CosmoCommands.Remote.transmitBikeState(bytes)
        for remote in remotes {
            sendRemoteCommand(payload, to: remote.peripheralID)
        }
        evaluateKeepalive()
    }

    private func evaluateKeepalive() {
        let shouldRun = !connectedLights.isEmpty && !connectedRemotes.isEmpty
        if shouldRun {
            guard keepaliveTimer == nil else { return }
            keepaliveTimer = Timer.scheduledTimer(withTimeInterval: 150, repeats: true) { [weak self] _ in
                Task { @MainActor in
                    guard let self, let state = self.lastBikeStateRaw else { return }
                    let payload = CosmoCommands.Remote.transmitBikeState(state)
                    for remote in self.connectedRemotes {
                        self.sendRemoteCommand(payload, to: remote.peripheralID)
                    }
                }
            }
        } else {
            keepaliveTimer?.invalidate()
            keepaliveTimer = nil
            if connectedRemotes.isEmpty || connectedLights.isEmpty {
                lastBikeStateRaw = nil
            }
        }
    }

    private func parseBikeState(_ data: Data, into state: inout DeviceLiveState) {
        guard !data.isEmpty else { return }
        state.isCrash = data[0] == 2
        if data.count > 1 { state.isBraking = data[1] != 0 }
        if data.count > 2 { state.warningOn = data[2] != 0 }
        if data.count > 3 { state.positionLightOn = data[3] != 0 }
        if data.count > 4 {
            switch Int8(bitPattern: data[4]) {
            case 1: state.turnSignal = .right
            case 2: state.turnSignal = .left
            default: state.turnSignal = .off
            }
        }
    }

    private func parseBikeConfig(_ data: Data, into state: inout DeviceLiveState) {
        if data.count > 4 { state.brakeEnabled = data[4] != 0 }
        if data.count > 5 { state.brakeSensitivity = Int(data[5]) }
        if data.count > 7 { state.autoBrightness = data[7] != 0 }
        if data.count > 8 { state.brightness = Int(data[8]) }
        if data.count > 9 { state.sleepDelayMinutes = Int(data[9]) }
    }

    private func parseMotoState(_ data: Data, into state: inout DeviceLiveState) {
        guard !data.isEmpty else { return }
        let code = data[0]
        state.isCrash = code == 7
        state.isBraking = code == 8
        state.warningOn = code == 5 || code == 6
        if data.count > 1 {
            state.positionLightOn = data[1] > 0
        }
    }

    private func handleValueUpdate(peripheralID: UUID, uuid: CBUUID, data: Data) {
        var shouldBridgeBikeState = false
        var shouldBridgeRemoteAction = false
        var bridgedData = data

        updateConnection(peripheralID: peripheralID) { connection in
            switch uuid {
            case BleUUIDs.bikeBattery, BleUUIDs.remoteBattery, BleUUIDs.motoBattery:
                if let value = data.first { connection.liveState.battery = Int(value) }
            case BleUUIDs.bikeState:
                parseBikeState(data, into: &connection.liveState)
                shouldBridgeBikeState = true
                bridgedData = data
            case BleUUIDs.bikeConfig:
                parseBikeConfig(data, into: &connection.liveState)
            case BleUUIDs.remoteAction:
                connection.liveState.remoteAction = RemoteAction.fromPayload(data)
                connection.liveState.lastRemoteActionByte = data.first
                shouldBridgeRemoteAction = true
                bridgedData = data
            case BleUUIDs.motoCommand:
                parseMotoState(data, into: &connection.liveState)
            case BleUUIDs.bikeName, BleUUIDs.remoteName, BleUUIDs.motoName:
                connection.liveState.name = String(data: data, encoding: .utf8) ?? connection.liveState.name
            case BleUUIDs.bikeFirmware, BleUUIDs.remoteFirmware, BleUUIDs.motoFirmware:
                connection.liveState.firmwareVersion = String(data: data, encoding: .utf8) ?? ""
            case BleUUIDs.bikeHardware, BleUUIDs.remoteHardware, BleUUIDs.motoHardware:
                connection.liveState.hardwareVersion = String(data: data, encoding: .utf8) ?? ""
            case BleUUIDs.motoConfig:
                if data.count > 13, let profile = BrakeProfile(rawValue: Int(data[13])) {
                    connection.liveState.brakeProfile = profile
                }
            default:
                break
            }
        }

        if shouldBridgeBikeState {
            bridgeBikeStateToRemotes(rawData: bridgedData)
        }
        if shouldBridgeRemoteAction {
            bridgeRemoteActionToLights(rawData: bridgedData)
        }
    }
}

extension CosmoBleManager: CBCentralManagerDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        Task { @MainActor in
            bluetoothReady = central.state == .poweredOn
            if !bluetoothReady {
                isScanning = false
                connections = connections.map { connection in
                    var copy = connection
                    copy.connectionState = .disconnected
                    return copy
                }
            }
        }
    }

    nonisolated func centralManager(
        _ central: CBCentralManager,
        didDiscover peripheral: CBPeripheral,
        advertisementData: [String: Any],
        rssi RSSI: NSNumber
    ) {
        Task { @MainActor in
            knownPeripherals[peripheral.identifier] = peripheral

            // Always try Manufacturer Data first — it carries the public MAC iOS cannot read otherwise.
            var discoveredMAC: String?
            var discoveredCandidates: [String] = []
            var discoveredHex: String?
            var discoveredModel: CosmoDeviceModel?

            if let raw = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data,
               let parsed = parseManufacturerData(raw),
               BleUUIDs.knownCompanyIDs.contains(parsed.companyID),
               let model = CosmoDeviceModel.from(companyID: parsed.companyID, manufacturerData: Data(parsed.payload)) {
                discoveredModel = model
                let macInfo = extractMACInfo(from: Data(parsed.payload))
                discoveredMAC = macInfo.best
                discoveredCandidates = macInfo.candidates
                discoveredHex = macInfo.hex

                if model.family == .bike {
                    applyManufacturerMAC(
                        peripheralID: peripheral.identifier,
                        best: macInfo.best,
                        candidates: macInfo.candidates,
                        hex: macInfo.hex
                    )
                }
            }

            if let target = reconnectTargets[peripheral.identifier] {
                reconnectTargets.removeValue(forKey: peripheral.identifier)
                if reconnectTargets.isEmpty, !macHarvestActive {
                    stopScan()
                }
                beginConnect(
                    peripheral: peripheral,
                    model: target.model,
                    displayName: target.name,
                    bluetoothMAC: discoveredMAC ?? target.bluetoothMAC ?? pendingMACs[peripheral.identifier],
                    macCandidates: discoveredCandidates,
                    manufacturerPayloadHex: discoveredHex
                )
                return
            }

            guard let model = discoveredModel else { return }

            let localName = (advertisementData[CBAdvertisementDataLocalNameKey] as? String)
                ?? peripheral.name
                ?? model.displayName

            upsertScanned(
                ScannedCosmoDevice(
                    id: peripheral.identifier,
                    peripheralID: peripheral.identifier,
                    name: localName,
                    model: model,
                    rssi: RSSI.intValue,
                    bluetoothMAC: discoveredMAC ?? pendingMACs[peripheral.identifier],
                    macCandidates: discoveredCandidates,
                    manufacturerPayloadHex: discoveredHex
                )
            )
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        Task { @MainActor in
            peripherals[peripheral.identifier] = peripheral
            let model = pendingModels[peripheral.identifier]
                ?? reconnectTargets[peripheral.identifier]?.model
                ?? connections.first(where: { $0.peripheralID == peripheral.identifier })?.model
                ?? .ride
            let name = peripheral.name
                ?? reconnectTargets[peripheral.identifier]?.name
                ?? connections.first(where: { $0.peripheralID == peripheral.identifier })?.liveState.name
                ?? model.displayName
            let existing = connections.first(where: { $0.peripheralID == peripheral.identifier })
            let scanned = scannedDevices.first(where: { $0.peripheralID == peripheral.identifier })
            let mac = pendingMACs[peripheral.identifier]
                ?? reconnectTargets[peripheral.identifier]?.bluetoothMAC
                ?? existing?.bluetoothMAC
                ?? scanned?.bluetoothMAC

            upsertConnection(
                ConnectedCosmoDevice(
                    peripheralID: peripheral.identifier,
                    model: model,
                    connectionState: .connected,
                    liveState: DeviceLiveState(name: name),
                    bluetoothMAC: mac,
                    macCandidates: existing?.macCandidates.isEmpty == false
                        ? (existing?.macCandidates ?? [])
                        : (scanned?.macCandidates ?? []),
                    manufacturerPayloadHex: existing?.manufacturerPayloadHex ?? scanned?.manufacturerPayloadHex
                )
            )
            selectedPeripheralID = peripheral.identifier
            discoverServices(for: peripheral, model: model)
            evaluateKeepalive()

            if model.family == .bike, mac == nil {
                harvestMACFromAdvertisingIfNeeded()
            }

            // Do NOT auto-bind on connect: that forced disconnect every time both were linked.
            // Hardware bind is manual via « Appairer maintenant » (disconnects to apply direct link).
            if model.family == .remote {
                lastStatusMessage = "Remote connectée. Relais app actif si un Ride est aussi connecté. Lien direct : bouton « Appairer » (une seule fois)."
            }
        }
    }

    /// Restore UI flag when a previously paired remote reconnects (no re-bind).
    func markRemoteAlreadyBound(_ peripheralID: UUID) {
        updateConnection(peripheralID: peripheralID) { $0.liveState.isBoundToLight = true }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            lastError = error?.localizedDescription ?? "Échec de connexion."
            removeConnection(peripheralID: peripheral.identifier)
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        Task { @MainActor in
            removeConnection(peripheralID: peripheral.identifier)
            if let error {
                lastError = error.localizedDescription
            }
        }
    }
}

extension CosmoBleManager: CBPeripheralDelegate {
    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        Task { @MainActor in
            if let error {
                lastError = error.localizedDescription
                return
            }
            peripheral.services?.forEach { service in
                peripheral.discoverCharacteristics(nil, for: service)
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        Task { @MainActor in
            if let error {
                lastError = error.localizedDescription
                return
            }
            var map = characteristicsByPeripheral[peripheral.identifier] ?? [:]
            service.characteristics?.forEach { characteristic in
                map[characteristic.uuid] = characteristic
                if characteristic.properties.contains(.notify) || characteristic.properties.contains(.indicate) {
                    peripheral.setNotifyValue(true, for: characteristic)
                }
                if characteristic.properties.contains(.read) {
                    peripheral.readValue(for: characteristic)
                }
            }
            characteristicsByPeripheral[peripheral.identifier] = map
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        Task { @MainActor in
            if let error {
                lastError = error.localizedDescription
                return
            }
            guard let data = characteristic.value else { return }
            handleValueUpdate(peripheralID: peripheral.identifier, uuid: characteristic.uuid, data: data)
        }
    }

    nonisolated func peripheral(
        _ peripheral: CBPeripheral,
        didWriteValueFor characteristic: CBCharacteristic,
        error: Error?
    ) {
        Task { @MainActor in
            if let error {
                if pendingBindRemoteID == peripheral.identifier {
                    pendingBindRemoteID = nil
                    pendingBindPayloadHex = nil
                    pendingBindDisconnectRideID = nil
                    lastError = "Échec écriture bind : \(error.localizedDescription)"
                } else {
                    lastError = error.localizedDescription
                }
                return
            }
            guard characteristic.uuid == BleUUIDs.remoteCommand,
                  pendingBindRemoteID == peripheral.identifier else { return }
            finishBindByDisconnecting(remoteID: peripheral.identifier, reason: "ACK BLE")
        }
    }
}
