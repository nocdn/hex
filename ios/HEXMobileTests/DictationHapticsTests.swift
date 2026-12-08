import UIKit
import XCTest
@testable import HEX

/// While the microphone starts the keyboard taps quickly, stopping once it listens; a
/// dictation that goes in by itself ends on iOS's success haptic.
@MainActor
final class DictationHapticsTests: XCTestCase {
    private final class CountingDriver: DictationHapticDriver {
        var pulses = 0
        var successes = 0
        var preparedSuccess = 0
        func prepareStart() {}
        func prepareSuccess() { preparedSuccess += 1 }
        func pulse() { pulses += 1 }
        func success() { successes += 1 }
    }

    private func wait(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    func testItTapsQuicklyWhileStartingAndStopsOnceRecording() {
        let driver = CountingDriver()
        let haptics = DictationHaptics(driver: driver)
        haptics.allowsHaptics = { true }

        haptics.update(phase: .idle)
        XCTAssertEqual(driver.pulses, 0)
        haptics.update(phase: .starting)
        XCTAssertEqual(driver.pulses, 1, "the first tap at once")
        wait(0.4)
        let started = driver.pulses
        XCTAssertGreaterThanOrEqual(started, 4, "about 13 a second")
        XCTAssertLessThanOrEqual(started, 7)
        haptics.update(phase: .starting)
        XCTAssertEqual(driver.pulses, started, "the same start doesn't start over")

        haptics.update(phase: .recording)
        XCTAssertFalse(haptics.isPulsing)
        wait(0.2)
        XCTAssertEqual(driver.pulses, started, "quiet once it listens")
        XCTAssertEqual(driver.successes, 0)

        haptics.update(phase: .transcribing)
        XCTAssertEqual(driver.preparedSuccess, 1, "readied while the words come")
        haptics.dictationInserted()
        XCTAssertEqual(driver.successes, 1)
        XCTAssertEqual(driver.pulses, started)
    }

    func testAFailedOrHiddenStartStopsTapping() {
        let driver = CountingDriver()
        let haptics = DictationHaptics(driver: driver)
        haptics.allowsHaptics = { true }

        haptics.update(phase: .starting)
        haptics.update(phase: .failed)
        wait(0.2)
        XCTAssertEqual(driver.pulses, 1)

        haptics.update(phase: .starting)
        haptics.stop()
        wait(0.2)
        XCTAssertEqual(driver.pulses, 2, "the keyboard hid")
    }

    func testAStartThatHangsGoesQuietUntilTheNextOne() {
        let driver = CountingDriver()
        let haptics = DictationHaptics(driver: driver)
        haptics.allowsHaptics = { true }
        haptics.longestStart = 0.2

        haptics.update(phase: .starting)
        wait(0.45)
        let hung = driver.pulses
        XCTAssertFalse(haptics.isPulsing)
        XCTAssertLessThanOrEqual(hung, 4)
        haptics.update(phase: .starting)
        wait(0.1)
        XCTAssertEqual(driver.pulses, hung, "still the same start")

        haptics.update(phase: .idle)
        haptics.update(phase: .starting)
        XCTAssertEqual(driver.pulses, hung + 1, "a new start taps again")
        haptics.stop()
    }

    func testNothingWithoutHaptics() {
        let driver = CountingDriver()
        let haptics = DictationHaptics(driver: driver)
        var allowed = false
        haptics.allowsHaptics = { allowed }

        haptics.update(phase: .starting)
        wait(0.2)
        haptics.update(phase: .transcribing)
        haptics.dictationInserted()
        XCTAssertEqual(driver.pulses, 0)
        XCTAssertEqual(driver.successes, 0)
        XCTAssertEqual(driver.preparedSuccess, 0)

        // Haptics turned off mid-start: the taps stop.
        allowed = true
        haptics.update(phase: .idle)
        haptics.update(phase: .starting)
        allowed = false
        wait(0.2)
        XCTAssertEqual(driver.pulses, 1)
        XCTAssertFalse(haptics.isPulsing)
    }
}
