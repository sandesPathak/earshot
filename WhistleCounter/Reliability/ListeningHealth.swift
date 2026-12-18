import AVFoundation
import UserNotifications

/// Keeps an eye on a listening session: pushes back the "stopped listening" notification
/// while audio flows, restarts a mic that goes quiet, and records the gaps for the summary.
/// The engine reports what happens; this decides what it means.
@MainActor
final class ListeningHealth {
    /// Restarts the microphone. MicCapture reports success or failure through its own callbacks.
    var restartMic: ((String) -> Void)?

    private var watchdog = ListeningWatchdog()
    private var gaps = GapRecorder()
    /// When the recognizer last produced a result: the last moment listening provably worked.
    private(set) var lastSound: Date?
    /// A call or Siri has the mic. Restarting then would fail and end the session, and
    /// MicCapture already restarts it when the interruption ends.
    private var interrupted = false
    private var ticker: Task<Void, Never>?
    private var observer: NSObjectProtocol?

    init() {
        // A notice left over from a previous run is moot once the app is open again.
        Notifier.shared.cancelWatchdog()
        observer = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification,
                                                          object: nil, queue: .main) { [weak self] note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let began = raw.flatMap(AVAudioSession.InterruptionType.init) == .began
            MainActor.assumeIsolated { self?.interruption(began: began) }
        }
    }

    /// Time to show as "Checked 12:03" on the lock screen.
    var checkedAt: Date? { lastSound }

    func begin() {
        gaps.reset()
        interrupted = false
        lastSound = Date()
        Notifier.shared.scheduleWatchdog(at: watchdog.start())
        ticker?.cancel()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                self?.check()
            }
        }
    }

    /// Ends the session and returns its gaps.
    func end() -> [ListeningGap] {
        guard watchdog.isRunning else { return [] }
        stopWatching()
        return gaps.finish(at: Date())
    }

    /// Listening stopped for good and the user was already told, so the pending notice would repeat it.
    func failed() {
        stopWatching()
        gaps.reset()
    }

    /// A mic buffer reached the analysis queue (about 12 times a second).
    func audioArrived() {
        interrupted = false
        if let deadline = watchdog.audioArrived() { Notifier.shared.scheduleWatchdog(at: deadline) }
    }

    /// The recognizer produced a result, so any gap is over.
    func soundsArrived() {
        guard watchdog.isRunning else { return }
        let now = Date()
        lastSound = now
        gaps.close(at: now)
    }

    func recognizerRestarted() { openGap(.recognizerRestart) }

    func micRestarted() { openGap(.micRestart) }

    private func interruption(began: Bool) {
        interrupted = began
        if began { openGap(.interruption) }
    }

    private func check() {
        guard !interrupted, watchdog.check() == .restartMic else { return }
        openGap(.noAudio)
        EventRecorder.shared.record("watchdogRestart")
        restartMic?("no sound from the microphone")
    }

    private func openGap(_ reason: ListeningGap.Reason) {
        guard watchdog.isRunning else { return }
        gaps.begin(reason, since: lastSound ?? Date())
    }

    private func stopWatching() {
        ticker?.cancel()
        ticker = nil
        watchdog.stop()
        Notifier.shared.cancelWatchdog()
    }
}

extension Notifier {
    private static let watchdogID = "earshot.watchdog"

    /// One notification, replaced on every call because it reuses the same identifier.
    func scheduleWatchdog(at date: Date) {
        let content = UNMutableNotificationContent()
        content.title = "Earshot stopped listening"
        content.body = "Open it to start again."
        content.sound = .default
        content.userInfo = [Self.urgentKey: true]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSinceNow), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: Self.watchdogID, content: content,
                                                                     trigger: trigger))
    }

    func cancelWatchdog() {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [Self.watchdogID])
    }
}
