import UIKit

/// What plays the dictation haptics; tests count them instead.
@MainActor
protocol DictationHapticDriver: AnyObject {
    func prepareStart()
    func prepareSuccess()
    func pulse()
    func success()
}

@MainActor
final class UIKitDictationHapticDriver: DictationHapticDriver {
    private let pulses = UIImpactFeedbackGenerator(style: .medium)
    private let notifications = UINotificationFeedbackGenerator()

    func prepareStart() { pulses.prepare() }
    func prepareSuccess() { notifications.prepare() }

    func pulse() {
        pulses.impactOccurred(intensity: DictationHaptics.pulseIntensity)
        pulses.prepare()
    }

    func success() { notifications.notificationOccurred(.success) }
}

/// The keyboard's dictation haptics: a quick run of light-to-medium taps while the microphone
/// starts, stopping the moment it's ready to listen, then iOS's success notification once the
/// words go into the field. Like the keys' ticks they need Full Access and
/// Settings › Keyboard › Haptics (`allowsHaptics`).
@MainActor
final class DictationHaptics {
    /// About 13 taps a second: a quick "da-da-da-da", not a buzz.
    static let pulseInterval: TimeInterval = 0.075
    static let pulseIntensity: CGFloat = 0.55
    /// A start that hangs stops tapping after this long; the bar still shows it starting.
    static let longestStart: TimeInterval = 5

    var allowsHaptics: () -> Bool = { false }
    var longestStart = DictationHaptics.longestStart
    private let driver: DictationHapticDriver
    private var timer: Timer?
    private var startedAt: Date?

    init(driver: DictationHapticDriver? = nil) {
        self.driver = driver ?? UIKitDictationHapticDriver()
    }

    var isPulsing: Bool { timer != nil }

    /// Follows the keyboard's dictation phase: taps through `.starting`, and readies the success
    /// haptic while the words are transcribed.
    func update(phase: KeyboardViewModel.StagePhase) {
        if phase == .starting {
            startPulsing()
        } else {
            stop()
        }
        if phase == .transcribing, allowsHaptics() { driver.prepareSuccess() }
    }

    /// A finished dictation went into the field.
    func dictationInserted() {
        stop()
        guard allowsHaptics() else { return }
        driver.success()
    }

    /// The keyboard hid, or the start is over.
    func stop() {
        timer?.invalidate()
        timer = nil
        startedAt = nil
    }

    private func startPulsing() {
        // Once per start: a start that hung stays quiet until the phase moves on.
        guard startedAt == nil, allowsHaptics() else { return }
        driver.prepareStart()
        startedAt = Date()
        driver.pulse()
        let timer = Timer(timeInterval: Self.pulseInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func tick() {
        guard let startedAt, allowsHaptics(), Date().timeIntervalSince(startedAt) < longestStart else {
            timer?.invalidate()
            timer = nil
            return
        }
        driver.pulse()
    }
}
