import Foundation
import IOKit

/// HID++ 2.0 feature IDs relevant to Logitech presenters.
public enum HIDPPFeatureID: UInt16, CaseIterable, Sendable {
    case root = 0x0000
    case featureSet = 0x0001
    case firmwareInfo = 0x0003
    case deviceName = 0x0005
    case reset = 0x0020
    case batteryStatus = 0x1000
    case unifiedBattery = 0x1004
    case presenterControl = 0x1A00
    case sensor3D = 0x1A01
    case reprogControlsV4 = 0x1B04
    case wirelessDeviceStatus = 0x1D4B
    case swapCancelButton = 0x2005
    case pointerSpeed = 0x2205

    public var name: String {
        switch self {
        case .root: return "Root"
        case .featureSet: return "FeatureSet"
        case .firmwareInfo: return "FirmwareInfo"
        case .deviceName: return "DeviceName"
        case .reset: return "Reset"
        case .batteryStatus: return "BatteryStatus"
        case .unifiedBattery: return "UnifiedBattery"
        case .presenterControl: return "PresenterControl"
        case .sensor3D: return "Sensor3D"
        case .reprogControlsV4: return "ReprogControlsV4"
        case .wirelessDeviceStatus: return "WirelessDeviceStatus"
        case .swapCancelButton: return "SwapCancelButton"
        case .pointerSpeed: return "PointerSpeed"
        }
    }

    public static func describe(_ raw: UInt16) -> String {
        if let f = HIDPPFeatureID(rawValue: raw) { return String(format: "0x%04X %@", raw, f.name) }
        return String(format: "0x%04X", raw)
    }
}

public struct HIDPPFeatureInfo: Sendable, CustomStringConvertible {
    public let index: UInt8
    public let id: UInt16
    public let type: UInt8
    public let version: UInt8

    public var description: String {
        String(format: "[%2d] %@ (type 0x%02X, v%d)", index, HIDPPFeatureID.describe(id), type, version)
    }
}

/// A reprogrammable control (button) as reported by feature 0x1B04.
public struct ReprogControl: Sendable, CustomStringConvertible {
    public let cid: UInt16
    public let tid: UInt16
    public let flags: UInt16
    public let position: UInt8
    public let group: UInt8
    public let groupMask: UInt8

    public var isDivertable: Bool { flags & 0x0020 != 0 }
    public var isPersistentlyDivertable: Bool { flags & 0x0040 != 0 }
    public var isVirtual: Bool { flags & 0x0080 != 0 }
    public var supportsRawXY: Bool { flags & 0x0100 != 0 }

    public var description: String {
        var caps: [String] = []
        if isDivertable { caps.append("divert") }
        if isPersistentlyDivertable { caps.append("persist") }
        if supportsRawXY { caps.append("rawXY") }
        if isVirtual { caps.append("virtual") }
        return String(
            format: "CID 0x%04X  TID 0x%04X  pos %d  group %d  flags 0x%04X  ", cid, tid, position, group, flags)
            + caps.joined(separator: ",")
    }
}

public struct BatteryInfo: Sendable, CustomStringConvertible {
    public enum Charging: Sendable { case discharging, charging, full, error, unknown }
    public let percent: Int?
    public let charging: Charging

    public var description: String {
        let p = percent.map { "\($0)%" } ?? "?"
        return "\(p) (\(charging))"
    }
}

public enum HIDPPError: Error, CustomStringConvertible {
    case timeout
    case sendFailed(IOReturn)
    case protocolError(code: UInt8, hidpp20: Bool)
    case featureNotSupported(UInt16)
    case malformedResponse

    public var description: String {
        switch self {
        case .timeout: return "timeout"
        case .sendFailed(let r): return String(format: "send failed (0x%08X)", r)
        case .protocolError(let c, let v2):
            return String(format: "HID++ %@ error 0x%02X", v2 ? "2.0" : "1.0", c)
        case .featureNotSupported(let f): return "feature \(HIDPPFeatureID.describe(f)) not supported"
        case .malformedResponse: return "malformed response"
        }
    }
}
