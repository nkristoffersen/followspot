import XCTest

@testable import HIDPP

final class ButtonGestureTests: XCTestCase {
    func testHoldShowsWhileHeld() {
        var g = ButtonGesture()
        XCTAssertEqual(g.press(at: 0), [.cancelScheduledHide, .show])
        XCTAssertEqual(g.release(at: 1.0), [.hide])
        XCTAssertFalse(g.isSticky)
    }

    func testSingleTapDefersHide() {
        var g = ButtonGesture()
        _ = g.press(at: 0)
        XCTAssertEqual(g.release(at: 0.1), [.scheduleHide(after: 0.35)])
        XCTAssertFalse(g.isSticky)
    }

    func testDoubleTapTurnsStickyOnThenOff() {
        var g = ButtonGesture()
        _ = g.press(at: 0)
        _ = g.release(at: 0.1)
        XCTAssertEqual(g.press(at: 0.25), [.cancelScheduledHide, .show])
        XCTAssertEqual(g.release(at: 0.35), [])
        XCTAssertTrue(g.isSticky)

        // Holding to reposition while sticky keeps it on.
        _ = g.press(at: 2)
        XCTAssertEqual(g.release(at: 4), [])
        // A single tap while sticky keeps it on.
        _ = g.press(at: 5)
        XCTAssertEqual(g.release(at: 5.1), [])

        // Second tap within the window turns it off.
        _ = g.press(at: 5.3)
        XCTAssertEqual(g.release(at: 5.4), [.hide])
        XCTAssertFalse(g.isSticky)
    }

    func testSlowSecondTapIsNotADoubleTap() {
        var g = ButtonGesture()
        _ = g.press(at: 0)
        _ = g.release(at: 0.1)
        _ = g.press(at: 1.0)
        XCTAssertEqual(g.release(at: 1.1), [.scheduleHide(after: 0.35)])
        XCTAssertFalse(g.isSticky)
    }

    func testTapThenHoldIsNotADoubleTap() {
        var g = ButtonGesture()
        _ = g.press(at: 0)
        _ = g.release(at: 0.1)
        _ = g.press(at: 0.2)
        XCTAssertEqual(g.release(at: 1.5), [.hide])
        XCTAssertFalse(g.isSticky)
    }

    func testTripleTapDoesNotImmediatelyUntoggle() {
        var g = ButtonGesture()
        _ = g.press(at: 0)
        _ = g.release(at: 0.1)
        _ = g.press(at: 0.2)
        _ = g.release(at: 0.3)  // sticky on
        _ = g.press(at: 0.4)
        XCTAssertEqual(g.release(at: 0.5), [])  // 3rd tap starts a new pair
        XCTAssertTrue(g.isSticky)
    }

    func testRepeatedPressReportsAreIgnored() {
        var g = ButtonGesture()
        _ = g.press(at: 0)
        XCTAssertEqual(g.press(at: 0.05), [])
    }

    func testDisabledDoubleTapAlwaysHidesOnRelease() {
        var g = ButtonGesture(doubleTapEnabled: false)
        _ = g.press(at: 0)
        XCTAssertEqual(g.release(at: 0.1), [.hide])
        _ = g.press(at: 0.2)
        XCTAssertEqual(g.release(at: 0.3), [.hide])
        XCTAssertFalse(g.isSticky)
    }

    func testQuickTapDoubleTapTogglesSticky() {
        var g = ButtonGesture()
        XCTAssertEqual(g.tap(at: 0), [.scheduleClick(after: 0.35)])
        XCTAssertEqual(g.tap(at: 0.19), [.cancelScheduledClick, .cancelScheduledHide, .show])
        XCTAssertTrue(g.isSticky)
        // A hold while sticky keeps it on.
        _ = g.press(at: 2)
        XCTAssertEqual(g.release(at: 4), [])
        _ = g.tap(at: 5)
        XCTAssertEqual(g.tap(at: 5.2), [.cancelScheduledClick, .cancelScheduledHide, .hide])
        XCTAssertFalse(g.isSticky)
    }

    func testSlowQuickTapsAreClicks() {
        var g = ButtonGesture()
        XCTAssertEqual(g.tap(at: 0), [.scheduleClick(after: 0.35)])
        XCTAssertEqual(g.tap(at: 1), [.scheduleClick(after: 0.35)])
        XCTAssertFalse(g.isSticky)
    }

    func testQuickTapWithDoubleTapDisabledClicksImmediately() {
        var g = ButtonGesture(doubleTapEnabled: false)
        XCTAssertEqual(g.tap(at: 0), [.scheduleClick(after: 0)])
        XCTAssertEqual(g.tap(at: 0.1), [.scheduleClick(after: 0)])
    }
}
