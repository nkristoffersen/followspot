import Foundation

/// HID++ 1.0 register access to a Logi Bolt / Unifying receiver (device index 0xFF).
public struct HIDPPReceiver: Sendable {
    public let channel: HIDPPChannel
    public init(channel: HIDPPChannel) { self.channel = channel }

    public struct PairedDevice: Sendable, CustomStringConvertible {
        public let slot: UInt8
        public let wirelessPID: UInt16?
        public let name: String?
        public var description: String {
            "slot \(slot): \(name ?? "?")" + (wirelessPID.map { String(format: " (WPID 0x%04X)", $0) } ?? "")
        }
    }

    /// Read long register 0xB5 (pairing information) with the given sub-page.
    public func readPairingRegister(_ subpage: UInt8, _ arg: UInt8 = 0) throws -> [UInt8] {
        // [0x10, 0xFF, 0x83 (get long register), 0xB5, subpage, arg, 0]
        let msg = HIDPPMessage(reportID: .short, deviceIndex: 0xFF, featureIndex: 0x83,
                               function: 0xB, softwareID: 0x5, params: [subpage, arg, 0])
        return try channel.request(msg, timeout: 0.5, assignSoftwareID: false).params
    }

    /// Bolt receivers: sub-page 0x50+n is device info, 0x60+n the device name.
    public func boltPairedDevice(slot: UInt8) -> PairedDevice? {
        guard let info = try? readPairingRegister(0x50 + slot) else { return nil }
        // info: [subpage, ?, wpid lo/hi ...]; layout differs by receiver, keep it best effort.
        let wpid: UInt16? = info.count >= 4 ? (UInt16(info[3]) << 8 | UInt16(info[2])) : nil
        var name: String?
        if let n = try? readPairingRegister(0x60 + slot, 0x01), n.count >= 3 {
            let len = Int(n[2])
            let chars = n.dropFirst(3).prefix(len)
            name = String(decoding: chars, as: UTF8.self)
        }
        return PairedDevice(slot: slot, wirelessPID: wpid, name: name)
    }

    public func boltPairedDevices() -> [PairedDevice] {
        (1...6).compactMap { boltPairedDevice(slot: $0) }
    }
}
