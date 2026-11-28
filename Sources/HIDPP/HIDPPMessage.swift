import Foundation

/// HID++ report IDs and their total lengths (including the report ID byte).
public enum HIDPPReportID: UInt8, Sendable {
    case short = 0x10
    case long = 0x11
    case veryLong = 0x12

    public var length: Int {
        switch self {
        case .short: return 7
        case .long: return 20
        case .veryLong: return 64
        }
    }
}

/// A single HID++ 1.0 / 2.0 message.
///
/// Wire layout: `[reportID, deviceIndex, featureIndex, (function << 4) | softwareID, params...]`
public struct HIDPPMessage: Equatable, Sendable, CustomStringConvertible {
    /// Device index used when talking to a device directly (USB / Bluetooth), not via a receiver.
    public static let directDeviceIndex: UInt8 = 0xFF
    /// Feature index used by HID++ 2.0 error responses.
    public static let error20FeatureIndex: UInt8 = 0xFF
    /// Sub-ID used by HID++ 1.0 error responses.
    public static let error10SubID: UInt8 = 0x8F

    public var reportID: HIDPPReportID
    public var deviceIndex: UInt8
    public var featureIndex: UInt8
    public var function: UInt8
    public var softwareID: UInt8
    public var params: [UInt8]

    public init(
        reportID: HIDPPReportID = .long,
        deviceIndex: UInt8,
        featureIndex: UInt8,
        function: UInt8,
        softwareID: UInt8,
        params: [UInt8] = []
    ) {
        self.reportID = reportID
        self.deviceIndex = deviceIndex
        self.featureIndex = featureIndex
        self.function = function & 0x0F
        self.softwareID = softwareID & 0x0F
        self.params = params
    }

    /// Parse raw bytes (first byte is the report ID). Returns nil for non HID++ reports.
    public init?(bytes: [UInt8]) {
        guard bytes.count >= 4, let rid = HIDPPReportID(rawValue: bytes[0]) else { return nil }
        reportID = rid
        deviceIndex = bytes[1]
        featureIndex = bytes[2]
        function = bytes[3] >> 4
        softwareID = bytes[3] & 0x0F
        params = Array(bytes.dropFirst(4))
    }

    /// Encoded bytes padded (or truncated) to the report's fixed length.
    public var bytes: [UInt8] {
        var out: [UInt8] = [reportID.rawValue, deviceIndex, featureIndex, (function << 4) | softwareID]
        out.append(contentsOf: params.prefix(reportID.length - 4))
        if out.count < reportID.length {
            out.append(contentsOf: [UInt8](repeating: 0, count: reportID.length - out.count))
        }
        return out
    }

    public var isError20: Bool { featureIndex == Self.error20FeatureIndex }
    public var isError10: Bool { featureIndex == Self.error10SubID }

    /// For an error response, the feature index and function byte the error refers to.
    public var errorTarget: (featureIndex: UInt8, functionByte: UInt8)? {
        guard (isError20 || isError10), params.count >= 2 else { return nil }
        // Error layout: [.., 0xFF|0x8F, origFeatureIndex, origFunctionByte, errorCode]
        // Here the "function" nibble pair holds origFeatureIndex, params[0] origFunctionByte.
        return ((function << 4) | softwareID, params[0])
    }

    public var errorCode: UInt8? {
        guard isError20 || isError10, params.count >= 2 else { return nil }
        return params[1]
    }

    /// Whether `response` answers `self` (same device, feature, function and software ID),
    /// or is an error pointing at `self`.
    public func isAnswered(by response: HIDPPMessage) -> Bool {
        guard response.deviceIndex == deviceIndex else { return false }
        if let target = response.errorTarget {
            return target.featureIndex == featureIndex && target.functionByte == ((function << 4) | softwareID)
        }
        return response.featureIndex == featureIndex
            && response.function == function
            && response.softwareID == softwareID
    }

    public var description: String {
        bytes.map { String(format: "%02x", $0) }.joined(separator: " ")
    }
}

public extension Array where Element == UInt8 {
    var hex: String { map { String(format: "%02x", $0) }.joined(separator: " ") }
}

func be16(_ hi: UInt8, _ lo: UInt8) -> UInt16 { (UInt16(hi) << 8) | UInt16(lo) }
func be16Bytes(_ v: UInt16) -> [UInt8] { [UInt8(v >> 8), UInt8(v & 0xFF)] }
