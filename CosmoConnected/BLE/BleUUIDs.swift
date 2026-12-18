import CoreBluetooth
import Foundation

enum BleUUIDs {
    // Bike / Ride / Ride Lite
    static let bikeDVS = CBUUID(string: "B2651550-9379-CF1B-0061-74696B6F794B")
    static let bikeDRX = CBUUID(string: "B2651551-9379-CF1B-0061-74696B6F794B")
    static let bikeDTX = CBUUID(string: "B2651552-9379-CF1B-0061-74696B6F794B")
    static let bikeFirmware = CBUUID(string: "B2650020-9379-CF1B-0061-74696B6F794B")
    static let bikeHardware = CBUUID(string: "B2650010-9379-CF1B-0061-74696B6F794B")
    static let bikeDFU = CBUUID(string: "B2650001-9379-CF1B-0061-74696B6F794B")
    static let bikeState = CBUUID(string: "B2652000-9379-CF1B-0061-74696B6F794B")
    static let bikeBattery = CBUUID(string: "B2651000-9379-CF1B-0061-74696B6F794B")
    static let bikeConfig = CBUUID(string: "B2653000-9379-CF1B-0061-74696B6F794B")
    static let bikeCommand = CBUUID(string: "B2650200-9379-CF1B-0061-74696B6F794B")
    static let bikeName = CBUUID(string: "B2650100-9379-CF1B-0061-74696B6F794B")

    // Remote
    static let remoteDVS = CBUUID(string: "B3651550-9379-CF1B-0061-74696B6F794B")
    static let remoteDRX = CBUUID(string: "B3651551-9379-CF1B-0061-74696B6F794B")
    static let remoteDTX = CBUUID(string: "B3651552-9379-CF1B-0061-74696B6F794B")
    static let remoteFirmware = CBUUID(string: "B3650020-9379-CF1B-0061-74696B6F794B")
    static let remoteHardware = CBUUID(string: "B3650010-9379-CF1B-0061-74696B6F794B")
    static let remoteDFU = CBUUID(string: "B3650001-9379-CF1B-0061-74696B6F794B")
    static let remoteBattery = CBUUID(string: "B3651000-9379-CF1B-0061-74696B6F794B")
    static let remoteAction = CBUUID(string: "B3652000-9379-CF1B-0061-74696B6F794B")
    static let remoteCommand = CBUUID(string: "B3650200-9379-CF1B-0061-74696B6F794B")
    static let remoteName = CBUUID(string: "B3650100-9379-CF1B-0061-74696B6F794B")

    // Moto
    static let motoCustom = CBUUID(string: "B1651550-9379-CF1B-B299-58593A6A721D")
    static let motoBatteryService = CBUUID(string: "180F")
    static let motoDeviceInfo = CBUUID(string: "180A")
    static let motoCommand = CBUUID(string: "B1651234-9379-CF1B-B299-58593A6A721D")
    static let motoName = CBUUID(string: "B1654321-9379-CF1B-B299-58593A6A721D")
    static let motoDFU = CBUUID(string: "B1650001-9379-CF1B-B299-58593A6A721D")
    static let motoConfig = CBUUID(string: "B1651557-9379-CF1B-B299-58593A6A721D")
    static let motoBattery = CBUUID(string: "2A19")
    static let motoFirmware = CBUUID(string: "2A26")
    static let motoHardware = CBUUID(string: "2A27")

    static let knownCompanyIDs: Set<UInt16> = [0xBC59, 0xBC60, 0xBC61, 0xBC62, 0xDAFA]
}
