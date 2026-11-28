import XCTest

@testable import HIDPP

final class HIDPPMessageTests: XCTestCase {
    func testEncodesLongReportPadded() {
        let m = HIDPPMessage(
            deviceIndex: 4, featureIndex: 0x0B, function: 3, softwareID: 0xA, params: [0x00, 0xD8, 0x33])
        XCTAssertEqual(m.bytes.count, 20)
        XCTAssertEqual(Array(m.bytes.prefix(7)), [0x11, 0x04, 0x0B, 0x3A, 0x00, 0xD8, 0x33])
        XCTAssertTrue(m.bytes.dropFirst(7).allSatisfy { $0 == 0 })
    }

    func testRoundTrip() {
        let bytes: [UInt8] = [0x11, 0x04, 0x0B, 0x3A, 0x00, 0xD8, 0x33] + Array(repeating: 0, count: 13)
        XCTAssertEqual(HIDPPMessage(bytes: bytes)?.bytes, bytes)
    }

    func testMatchesReply() {
        let req = HIDPPMessage(deviceIndex: 4, featureIndex: 0, function: 1, softwareID: 1, params: [0, 0, 0x5A])
        let reply = HIDPPMessage(bytes: [0x11, 0x04, 0x00, 0x11, 0x04, 0x05, 0x5A])!
        XCTAssertTrue(req.isAnswered(by: reply))
        let otherDevice = HIDPPMessage(bytes: [0x11, 0x03, 0x00, 0x11, 0x04, 0x05, 0x5A])!
        XCTAssertFalse(req.isAnswered(by: otherDevice))
    }

    /// Captured from a Bolt receiver: ping to a sleeping device returns HID++ 1.0 error 0x04.
    func testMatchesHIDPP10Error() {
        let req = HIDPPMessage(deviceIndex: 4, featureIndex: 0, function: 1, softwareID: 4)
        let err = HIDPPMessage(bytes: [0x10, 0x04, 0x8F, 0x00, 0x14, 0x04, 0x00])!
        XCTAssertTrue(req.isAnswered(by: err))
        XCTAssertEqual(err.errorCode, 0x04)
        XCTAssertTrue(err.isError10)
    }

    func testMatchesRegisterReply() {
        let req = HIDPPMessage(
            reportID: .short, deviceIndex: 0xFF, featureIndex: 0x83, function: 0xB, softwareID: 5, params: [0x54, 0, 0])
        let reply = HIDPPMessage(bytes: [0x11, 0xFF, 0x83, 0xB5, 0x54, 0x44, 0x06, 0xB5])!
        XCTAssertTrue(req.isAnswered(by: reply))
        let err = HIDPPMessage(bytes: [0x10, 0xFF, 0x8F, 0x83, 0xB5, 0x08, 0x00])!
        XCTAssertTrue(req.isAnswered(by: err))
    }

    func testDecodesDivertedButtons() {
        let m = HIDPPMessage(bytes: [0x11, 0x04, 0x0B, 0x00, 0x00, 0xD8, 0, 0, 0, 0, 0, 0])!
        XCTAssertEqual(ReprogEvent(message: m, reprogFeatureIndex: 0x0B), .buttons([0x00D8]))
        let released = HIDPPMessage(bytes: [0x11, 0x04, 0x0B, 0x00, 0, 0, 0, 0])!
        XCTAssertEqual(ReprogEvent(message: released, reprogFeatureIndex: 0x0B), .buttons([]))
    }

    func testDecodesRawXY() {
        let m = HIDPPMessage(bytes: [0x11, 0x04, 0x0B, 0x10, 0x00, 0x7F, 0xFF, 0x81])!
        XCTAssertEqual(ReprogEvent(message: m, reprogFeatureIndex: 0x0B), .rawXY(dx: 127, dy: -127))
    }

    func testIgnoresRepliesToOurRequests() {
        // Replies carry our non-zero software ID; only notifications (swID 0) are events.
        let m = HIDPPMessage(bytes: [0x11, 0x04, 0x0B, 0x03, 0x00, 0xD8, 0x33])!
        XCTAssertNil(ReprogEvent(message: m, reprogFeatureIndex: 0x0B))
    }
}
