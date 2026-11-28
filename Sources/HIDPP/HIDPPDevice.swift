import Foundation

/// A HID++ 2.0 device reachable on a channel at a given device index
/// (1...6 behind a receiver, 0xFF when connected directly).
public final class HIDPPDevice: @unchecked Sendable {
    public let channel: HIDPPChannel
    public let deviceIndex: UInt8
    private var featureIndexCache: [UInt16: UInt8] = [:]
    private let cacheLock = NSLock()

    public init(channel: HIDPPChannel, deviceIndex: UInt8) {
        self.channel = channel
        self.deviceIndex = deviceIndex
    }

    func call(_ featureIndex: UInt8, _ function: UInt8, _ params: [UInt8] = [], timeout: TimeInterval = 1.0) throws
        -> [UInt8]
    {
        let msg = HIDPPMessage(
            deviceIndex: deviceIndex, featureIndex: featureIndex, function: function,
            softwareID: 0, params: params)
        return try channel.request(msg, timeout: timeout).params
    }

    func call(feature: HIDPPFeatureID, _ function: UInt8, _ params: [UInt8] = []) throws -> [UInt8] {
        guard let idx = try featureIndex(feature.rawValue) else {
            throw HIDPPError.featureNotSupported(feature.rawValue)
        }
        return try call(idx, function, params)
    }

    /// Root.ping — returns the HID++ protocol version. Throws if the device is not connected.
    public func ping(timeout: TimeInterval = 0.5) throws -> (major: UInt8, minor: UInt8) {
        let p = try call(0x00, 0x1, [0, 0, 0x5A], timeout: timeout)
        guard p.count >= 2 else { throw HIDPPError.malformedResponse }
        return (p[0], p[1])
    }

    /// Root.getFeature — returns the feature's index, or nil if the device lacks it.
    public func featureIndex(_ id: UInt16) throws -> UInt8? {
        cacheLock.lock()
        if let cached = featureIndexCache[id] {
            cacheLock.unlock()
            return cached
        }
        cacheLock.unlock()
        let p = try call(0x00, 0x0, be16Bytes(id))
        guard let idx = p.first else { throw HIDPPError.malformedResponse }
        if idx == 0 && id != 0 { return nil }
        cacheLock.lock()
        featureIndexCache[id] = idx
        cacheLock.unlock()
        return idx
    }

    public func hasFeature(_ id: HIDPPFeatureID) -> Bool {
        ((try? featureIndex(id.rawValue)) ?? nil) != nil
    }

    public func features() throws -> [HIDPPFeatureInfo] {
        guard let fs = try featureIndex(HIDPPFeatureID.featureSet.rawValue) else {
            throw HIDPPError.featureNotSupported(HIDPPFeatureID.featureSet.rawValue)
        }
        let count = try call(fs, 0x0).first ?? 0
        var result = [HIDPPFeatureInfo(index: 0, id: 0, type: 0, version: 0)]
        for i in 1...max(1, Int(count)) where count > 0 {
            let p = try call(fs, 0x1, [UInt8(i)])
            guard p.count >= 4 else { continue }
            result.append(HIDPPFeatureInfo(index: UInt8(i), id: be16(p[0], p[1]), type: p[2], version: p[3]))
        }
        return result
    }

    public func name() throws -> String {
        let length = Int(try call(feature: .deviceName, 0x0).first ?? 0)
        var data: [UInt8] = []
        while data.count < length {
            let chunk = try call(feature: .deviceName, 0x1, [UInt8(data.count)])
            data.append(contentsOf: chunk.prefix(length - data.count))
            if chunk.isEmpty { break }
        }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .controlCharacters)
    }

    // MARK: Battery

    public func battery() throws -> BatteryInfo {
        if let idx = try featureIndex(HIDPPFeatureID.unifiedBattery.rawValue) {
            // getStatus: [stateOfCharge%, level bitmask, chargingStatus, externalPower]
            let p = try call(idx, 0x1)
            guard p.count >= 3 else { throw HIDPPError.malformedResponse }
            let charging: BatteryInfo.Charging
            switch p[2] {
            case 0: charging = .discharging
            case 1, 2: charging = .charging
            case 3: charging = .full
            default: charging = .error
            }
            return BatteryInfo(percent: p[0] == 0 ? nil : Int(p[0]), charging: charging)
        }
        if let idx = try featureIndex(HIDPPFeatureID.batteryStatus.rawValue) {
            // getBatteryLevelStatus: [level%, nextLevel%, status]
            let p = try call(idx, 0x0)
            guard p.count >= 3 else { throw HIDPPError.malformedResponse }
            let charging: BatteryInfo.Charging
            switch p[2] {
            case 0: charging = .discharging
            case 1, 2: charging = .charging
            case 3: charging = .full
            default: charging = .error
            }
            return BatteryInfo(percent: Int(p[0]), charging: charging)
        }
        throw HIDPPError.featureNotSupported(HIDPPFeatureID.batteryStatus.rawValue)
    }

    // MARK: Presenter control (vibration)

    /// Vibrates the presenter. `length` is roughly 0...10, `intensity` 25...255.
    /// Layout follows what Projecteur sends for the original Spotlight.
    public func vibrate(length: UInt8 = 3, intensity: UInt8 = 128) throws {
        _ = try call(feature: .presenterControl, 0x1, [min(length, 10), 0xE8, intensity])
    }

    // MARK: Reprogrammable controls

    public func reprogControls() throws -> [ReprogControl] {
        guard let idx = try featureIndex(HIDPPFeatureID.reprogControlsV4.rawValue) else {
            throw HIDPPError.featureNotSupported(HIDPPFeatureID.reprogControlsV4.rawValue)
        }
        let count = try call(idx, 0x0).first ?? 0
        var controls: [ReprogControl] = []
        for i in 0..<count {
            let p = try call(idx, 0x1, [i])
            guard p.count >= 9 else { continue }
            let flags = UInt16(p[4]) | (UInt16(p[8]) << 8)
            controls.append(
                ReprogControl(
                    cid: be16(p[0], p[1]), tid: be16(p[2], p[3]), flags: flags,
                    position: p[5], group: p[6], groupMask: p[7]))
        }
        return controls
    }

    /// Divert (or undivert) a control so presses arrive as HID++ notifications.
    /// With `rawXY`, pointer motion while the control is held is also diverted.
    public func setDiverted(cid: UInt16, divert: Bool, rawXY: Bool = false) throws {
        guard let idx = try featureIndex(HIDPPFeatureID.reprogControlsV4.rawValue) else {
            throw HIDPPError.featureNotSupported(HIDPPFeatureID.reprogControlsV4.rawValue)
        }
        // flags byte: bit0 divert, bit1 dvalid, bit4 rawXY, bit5 rvalid
        var flags: UInt8 = 0x02 | (divert ? 0x01 : 0)
        flags |= 0x20 | (rawXY && divert ? 0x10 : 0)
        _ = try call(idx, 0x3, be16Bytes(cid) + [flags, 0x00, 0x00])
    }

    /// The feature index of ReprogControlsV4, for decoding notifications.
    public var reprogFeatureIndex: UInt8? { try? featureIndex(HIDPPFeatureID.reprogControlsV4.rawValue) }
}

/// Decoded ReprogControlsV4 notifications.
public enum ReprogEvent: Sendable, Equatable {
    /// Currently held diverted controls (empty when all released).
    case buttons([UInt16])
    /// Raw relative motion while a rawXY-diverted control is held.
    case rawXY(dx: Int16, dy: Int16)

    public init?(message: HIDPPMessage, reprogFeatureIndex: UInt8) {
        guard message.featureIndex == reprogFeatureIndex, message.softwareID == 0 else { return nil }
        let p = message.params
        switch message.function {
        case 0x0:
            var cids: [UInt16] = []
            var i = 0
            while i + 1 < min(p.count, 8) {
                let cid = be16(p[i], p[i + 1])
                if cid != 0 { cids.append(cid) }
                i += 2
            }
            self = .buttons(cids)
        case 0x1:
            guard p.count >= 4 else { return nil }
            self = .rawXY(dx: Int16(bitPattern: be16(p[0], p[1])), dy: Int16(bitPattern: be16(p[2], p[3])))
        default:
            return nil
        }
    }
}
