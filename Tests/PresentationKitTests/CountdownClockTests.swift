import XCTest

@testable import PresentationKit

final class CountdownClockTests: XCTestCase {
    func testIdleShowsFullDuration() {
        let c = CountdownClock(duration: 20 * 60)
        XCTAssertFalse(c.hasStarted)
        XCTAssertEqual(c.phase(at: 100, warnBefore: 120), .idle)
        XCTAssertEqual(c.display(at: 100), "20:00")
    }

    func testCountsDownRoundingUp() {
        var c = CountdownClock(duration: 60)
        c.start(at: 10)
        XCTAssertEqual(c.display(at: 10), "1:00")
        XCTAssertEqual(c.display(at: 10.4), "1:00")
        XCTAssertEqual(c.display(at: 11.0), "0:59")
        XCTAssertEqual(c.display(at: 69.5), "0:01")
        XCTAssertEqual(c.display(at: 70), "+0:00")
    }

    func testPauseAndResume() {
        var c = CountdownClock(duration: 100)
        c.start(at: 0)
        c.pause(at: 30)
        XCTAssertFalse(c.isRunning)
        XCTAssertTrue(c.hasStarted)
        XCTAssertEqual(c.remaining(at: 500), 70)  // frozen while paused
        c.start(at: 500)
        XCTAssertEqual(c.remaining(at: 510), 60, accuracy: 1e-9)
    }

    func testRepeatedStartDoesNotResetStartTime() {
        var c = CountdownClock(duration: 100)
        c.start(at: 0)
        c.start(at: 50)
        XCTAssertEqual(c.elapsed(at: 60), 60)
    }

    func testPhases() {
        var c = CountdownClock(duration: 600)
        c.start(at: 0)
        XCTAssertEqual(c.phase(at: 100, warnBefore: 120), .running)
        XCTAssertEqual(c.phase(at: 480, warnBefore: 120), .warning)
        XCTAssertEqual(c.phase(at: 600, warnBefore: 120), .overtime)
        XCTAssertEqual(c.display(at: 665), "+1:05")
    }

    func testCountUpAndHours() {
        var c = CountdownClock(duration: 2 * 3600)
        c.start(at: 0)
        XCTAssertEqual(c.display(at: 3725.9, countUp: true), "1:02:05")
        XCTAssertEqual(c.display(at: 0.5, countUp: false), "2:00:00")  // 1:59:59.5 rounds up
    }

    func testChangingDurationWhileRunning() {
        var c = CountdownClock(duration: 60)
        c.start(at: 0)
        c.duration = 120
        XCTAssertEqual(c.display(at: 30), "1:30")
    }

    func testReset() {
        var c = CountdownClock(duration: 60)
        c.start(at: 0)
        c.pause(at: 10)
        c.reset()
        XCTAssertFalse(c.hasStarted)
        XCTAssertEqual(c.display(at: 99), "1:00")
    }
}
