import Foundation

enum CosmoDeviceModel: String, Codable, CaseIterable, Identifiable {
    case moto
    case bike
    case remote
    case ride
    case rideLite
    case vision

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .moto: return "Cosmo Moto"
        case .bike: return "Cosmo Bike"
        case .remote: return "Télécommande Cosmo"
        case .ride: return "Cosmo Ride"
        case .rideLite: return "Cosmo Ride Lite"
        case .vision: return "Cosmo Vision"
        }
    }

    var isSupported: Bool { self != .vision }

    var companyID: UInt16 {
        switch self {
        case .moto: return 0xBC59
        case .bike: return 0xBC60
        case .remote: return 0xBC61
        case .ride, .rideLite: return 0xBC62
        case .vision: return 0xDAFA
        }
    }

    var family: DeviceFamily {
        switch self {
        case .moto: return .moto
        case .remote: return .remote
        case .bike, .ride, .rideLite: return .bike
        case .vision: return .unsupported
        }
    }

    static func from(companyID: UInt16, manufacturerData: Data) -> CosmoDeviceModel? {
        switch companyID {
        case 0xBC59: return .moto
        case 0xBC60: return .bike
        case 0xBC61: return .remote
        case 0xBC62:
            if manufacturerData.count > 6 {
                let hw = manufacturerData[6]
                return hw >= 0x30 ? .rideLite : .ride
            }
            return .ride
        case 0xDAFA: return .vision
        default: return nil
        }
    }
}

enum DeviceFamily {
    case bike
    case moto
    case remote
    case unsupported
}

enum DeviceConnectionState: String {
    case disconnected
    case connecting
    case connected
    case disconnecting
}

enum TurnSignal: Int {
    case off = 0
    case right = 1
    case left = 2
}

enum BrightnessLevel: Int, CaseIterable, Identifiable {
    case zero = 0
    case twentyFive = 25
    case fifty = 50
    case seventyFive = 75
    case hundred = 100

    var id: Int { rawValue }
    var label: String { "\(rawValue)%" }
}

enum AutoOffDelay: Int, CaseIterable, Identifiable {
    case one = 1
    case two = 2
    case five = 5
    case ten = 10

    var id: Int { rawValue }
    var label: String { "\(rawValue) min" }
}

enum BrakeProfile: Int, CaseIterable, Identifiable {
    case smooth = 1
    case normal = 2
    case sport = 3

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .smooth: return "Souple"
        case .normal: return "Normal"
        case .sport: return "Sport"
        }
    }
}

enum RemoteAction: Int, Equatable {
    case none = 0
    case left = 1
    case right = 2
    case both = 3

    var label: String {
        switch self {
        case .none: return "Aucune"
        case .left: return "Clignotant gauche"
        case .right: return "Clignotant droit"
        case .both: return "Warning (bouton central)"
        }
    }

    /// Label including raw byte when the firmware sends an unmapped opcode.
    func displayLabel(rawByte: UInt8?) -> String {
        if self != .none { return label }
        guard let rawByte, rawByte != 0 else { return label }
        return String(format: "Action 0x%02X", rawByte)
    }

    /// Remote ACTION may send enum values (0–3) or bike opcodes forwarded as-is.
    /// Left=0x12, Right=0x11, Warning on=0x13, Warning off=0x14 (BikeCommand).
    static func fromPayload(_ data: Data) -> RemoteAction {
        guard let value = data.first else { return .none }
        switch value {
        case 0x01, 0x12: return .left
        case 0x02, 0x11: return .right
        case 0x03, 0x13, 0x14: return .both
        case 0x00, 0x10: return .none
        default:
            return RemoteAction(rawValue: Int(value)) ?? .none
        }
    }
}

struct ScannedCosmoDevice: Identifiable, Hashable {
    let id: UUID
    let peripheralID: UUID
    let name: String
    let model: CosmoDeviceModel
    let rssi: Int
    /// Best-guess public BLE MAC (from advertising payload). Required for Remote hardware bind.
    let bluetoothMAC: String?
    /// Alternative MAC endianness candidates extracted from advertising.
    let macCandidates: [String]
    let manufacturerPayloadHex: String?
}

struct SavedCosmoDevice: Identifiable, Codable, Hashable {
    var id: UUID
    var peripheralID: UUID
    var name: String
    var model: CosmoDeviceModel
    var bluetoothMAC: String?
    var firmwareVersion: String?
    var hardwareVersion: String?
    var lastConnectedAt: Date?
    var boundLightPeripheralID: UUID?

    init(
        id: UUID = UUID(),
        peripheralID: UUID,
        name: String,
        model: CosmoDeviceModel,
        bluetoothMAC: String? = nil,
        firmwareVersion: String? = nil,
        hardwareVersion: String? = nil,
        lastConnectedAt: Date? = nil,
        boundLightPeripheralID: UUID? = nil
    ) {
        self.id = id
        self.peripheralID = peripheralID
        self.name = name
        self.model = model
        self.bluetoothMAC = bluetoothMAC
        self.firmwareVersion = firmwareVersion
        self.hardwareVersion = hardwareVersion
        self.lastConnectedAt = lastConnectedAt
        self.boundLightPeripheralID = boundLightPeripheralID
    }
}

struct DeviceLiveState: Equatable {
    var battery: Int = 0
    var isCrash: Bool = false
    var isBraking: Bool = false
    var warningOn: Bool = false
    var positionLightOn: Bool = false
    var turnSignal: TurnSignal = .off
    var name: String = ""
    var firmwareVersion: String = ""
    var hardwareVersion: String = ""
    var brakeEnabled: Bool = true
    var brakeSensitivity: Int = 128
    var autoBrightness: Bool = true
    var brightness: Int = 75
    var sleepDelayMinutes: Int = 5
    var brakeProfile: BrakeProfile = .normal
    var remoteAction: RemoteAction = .none
    /// Raw first byte of last REMOTE_ACTION notification (debug / UI).
    var lastRemoteActionByte: UInt8?
    var isBoundToLight: Bool = false
}

struct ConnectedCosmoDevice: Identifiable, Equatable {
    var id: UUID { peripheralID }
    var peripheralID: UUID
    var model: CosmoDeviceModel
    var connectionState: DeviceConnectionState
    var liveState: DeviceLiveState
    var bluetoothMAC: String?
    var macCandidates: [String] = []
    var manufacturerPayloadHex: String?

    var displayName: String {
        liveState.name.isEmpty ? model.displayName : liveState.name
    }

    var isLight: Bool { model.family == .bike }
    var isRemote: Bool { model.family == .remote }
}

enum MACDiscovery {
    /// Derive the Ride MAC from Cosmo manufacturer data (bytes after company ID `BC62`).
    ///
    /// Confirmed: `<BC62> B3 BA F1 C9 DF C9 21` → MAC `B3:BA:F1:C9:DF:C9`, bind payload
    /// `[11 B3 BA F1 C9 DF C9]` (same octet order, no endian swap).
    static func candidates(from manufacturerPayload: Data) -> (best: String?, all: [String], hex: String) {
        let hex = manufacturerPayload.map { String(format: "%02X", $0) }.joined(separator: " ")
        guard manufacturerPayload.count >= 6 else {
            return (nil, [], hex)
        }

        let six = Array(manufacturerPayload.prefix(6))
        guard isPlausible(six) else {
            return (nil, [], hex)
        }

        let mac = formatMAC(six)
        return (mac, [mac], hex)
    }

    static func formatMAC(_ bytes: [UInt8]) -> String {
        bytes.map { String(format: "%02X", $0) }.joined(separator: ":")
    }

    static func isPlausible(_ bytes: [UInt8]) -> Bool {
        guard bytes.count == 6 else { return false }
        if bytes.allSatisfy({ $0 == 0x00 || $0 == 0xFF }) { return false }
        return true
    }
}

struct GuardianAngel: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var phone: String
    var notifyOnCrash: Bool
    var shareTrip: Bool

    init(
        id: UUID = UUID(),
        name: String,
        phone: String,
        notifyOnCrash: Bool = true,
        shareTrip: Bool = false
    ) {
        self.id = id
        self.name = name
        self.phone = phone
        self.notifyOnCrash = notifyOnCrash
        self.shareTrip = shareTrip
    }
}

struct TripPoint: Codable, Equatable {
    var latitude: Double
    var longitude: Double
    var timestamp: Date
    var speed: Double
}

struct TripRecord: Identifiable, Codable, Equatable {
    var id: UUID
    var startedAt: Date
    var endedAt: Date?
    var distanceMeters: Double
    var durationSeconds: TimeInterval
    var averageSpeedKmh: Double
    var maxSpeedKmh: Double
    var points: [TripPoint]

    init(
        id: UUID = UUID(),
        startedAt: Date = Date(),
        endedAt: Date? = nil,
        distanceMeters: Double = 0,
        durationSeconds: TimeInterval = 0,
        averageSpeedKmh: Double = 0,
        maxSpeedKmh: Double = 0,
        points: [TripPoint] = []
    ) {
        self.id = id
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.distanceMeters = distanceMeters
        self.durationSeconds = durationSeconds
        self.averageSpeedKmh = averageSpeedKmh
        self.maxSpeedKmh = maxSpeedKmh
        self.points = points
    }
}

enum MeasurementUnit: String, Codable, CaseIterable, Identifiable {
    case kilometers
    case miles

    var id: String { rawValue }

    var label: String {
        switch self {
        case .kilometers: return "Kilomètres"
        case .miles: return "Miles"
        }
    }
}

struct AppPreferences: Codable {
    var hasCompletedOnboarding: Bool = false
    var measurementUnit: MeasurementUnit = .kilometers
    var riderName: String = ""
}
