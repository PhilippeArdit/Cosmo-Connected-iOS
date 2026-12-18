import Foundation

enum CosmoCommands {
    enum Bike {
        static let turnSignalOff: [UInt8] = [0x10]
        static let turnSignalRight: [UInt8] = [0x11]
        static let turnSignalLeft: [UInt8] = [0x12]
        static func setWarning(_ on: Bool) -> [UInt8] { [on ? 0x13 : 0x14] }
        static func setPositionLight(_ on: Bool) -> [UInt8] { [on ? 0x15 : 0x16] }
        static let stopCrash: [UInt8] = [0x20]
        static func setSleepDelay(minutes: UInt8) -> [UInt8] { [0x40, minutes] }
        static func setBrakeEnabled(_ on: Bool) -> [UInt8] { [0x52, on ? 1 : 0] }
        static func setBrakeSensitivity(_ value: UInt8) -> [UInt8] { [0x53, value] }
        static func setAutoBrightness(_ on: Bool) -> [UInt8] { [0x55, on ? 1 : 0] }
        static func setBrightness(_ percent: UInt8) -> [UInt8] { [0x56, percent] }
        static let disconnectBattery: [UInt8] = [0xFC]
        static let reset: [UInt8] = [0xFD]
        static let powerOff: [UInt8] = [0xFE]
        static let enterDFU: [UInt8] = [0x01]
    }

    enum Moto {
        static let warningOff: [UInt8] = [0x04]
        static let warningOn: [UInt8] = [0x06]
        static let positionOn: [UInt8] = [0x0F]
        static let positionOff: [UInt8] = [0x10]
        static func setBrakeProfile(_ profile: UInt8) -> [UInt8] { [0x16, profile] }
        static let powerOff: [UInt8] = [0x00]
        static let enterDFU: [UInt8] = [0x01]
    }

    enum Remote {
        static func bindSlot1(mac: String) -> [UInt8]? { bindCommand(opcode: 0x11, mac: mac) }
        static func bindSlot2(mac: String) -> [UInt8]? { bindCommand(opcode: 0x12, mac: mac) }
        static func bindBoth(mac1: String, mac2: String) -> [UInt8]? {
            guard let a = macBytes(mac1), let b = macBytes(mac2) else { return nil }
            return [0x13] + a + b
        }
        static let unbindSlot1: [UInt8] = [0x14]
        static let unbindSlot2: [UInt8] = [0x15]
        static func transmitBikeState(_ state: [UInt8]) -> [UInt8] { [0x16] + state }
        static let noBikeAvailable: [UInt8] = [0x17]
        static let reset: [UInt8] = [0xFD]
        static let powerOff: [UInt8] = [0xFE]
        static let enterDFU: [UInt8] = [0x01]

        static func bindCommand(opcode: UInt8, mac: String) -> [UInt8]? {
            guard let bytes = macBytes(mac) else { return nil }
            return [opcode] + bytes
        }

        /// Bind wire format confirmed on device: `11 B3 BA F1 C9 DF C9` for Manufacturer Data
        /// `B3 BA F1 C9 DF C9 …` — octets in the same order as the MAC string (no endian swap).
        static func macBytes(_ mac: String) -> [UInt8]? {
            guard let normalized = normalizeMAC(mac) else { return nil }
            let parts = normalized.split(separator: ":").map(String.init)
            let bytes = parts.compactMap { UInt8($0, radix: 16) }
            guard bytes.count == 6 else { return nil }
            return bytes
        }

        static func normalizeMAC(_ mac: String) -> String? {
            let hex = mac.uppercased().filter { $0.isHexDigit }
            guard hex.count == 12 else { return nil }
            var parts: [String] = []
            var index = hex.startIndex
            for _ in 0..<6 {
                let next = hex.index(index, offsetBy: 2)
                parts.append(String(hex[index..<next]))
                index = next
            }
            return parts.joined(separator: ":")
        }
    }
}
