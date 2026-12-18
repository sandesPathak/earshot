import Foundation

/// Decides when to push back the "Earshot stopped listening" notification and when to
/// restart a microphone that has gone quiet. Pure logic with an injectable clock, so the
/// timing can be tested without waiting; `ListeningHealth` does the actual work.
///
/// The notification is a dead man's switch: it is always scheduled a couple of minutes
/// ahead and pushed back only while audio really arrives. If the app is killed or hangs,
/// nothing pushes it back and it fires.
struct ListeningWatchdog {
    /// How far ahead the notification is scheduled.
    var deadlineSeconds: TimeInterval = 120
    /// How often it is pushed back while audio flows. Rescheduling on every buffer
    /// (about 12 a second) would be wasted work.
    var rescheduleSeconds: TimeInterval = 30
    /// No audio for this long means the mic is stuck.
    var silenceSeconds: TimeInterval = 10
    /// Restarts tried per stall before leaving it to the notification.
    var maxRestarts = 3

    enum Action: Equatable {
        case none
        case restartMic
    }

    private let now: () -> Date
    private(set) var isRunning = false
    /// When the last audio buffer arrived (or listening started).
    private(set) var lastAudio: Date?
    /// When the notification is currently due to fire.
    private(set) var deadline: Date?
    private var lastScheduled: Date?
    private var restarts = 0
    private var lastRestart: Date?

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    /// Starts watching. Returns the first deadline to schedule: it goes up before any audio
    /// arrives, so a mic that never starts is reported too.
    mutating func start() -> Date {
        let time = now()
        isRunning = true
        lastAudio = time
        restarts = 0
        lastRestart = nil
        return schedule(at: time)
    }

    mutating func stop() {
        isRunning = false
        deadline = nil
        lastScheduled = nil
        lastAudio = nil
    }

    /// Audio arrived. Returns a new deadline when it's time to push the notification back.
    mutating func audioArrived() -> Date? {
        guard isRunning else { return nil }
        let time = now()
        lastAudio = time
        restarts = 0
        lastRestart = nil
        if let lastScheduled, time.timeIntervalSince(lastScheduled) < rescheduleSeconds { return nil }
        return schedule(at: time)
    }

    /// Call every few seconds. Asks for a mic restart after `silenceSeconds` without audio,
    /// then again every `silenceSeconds` up to `maxRestarts` times.
    mutating func check() -> Action {
        guard isRunning, let lastAudio else { return .none }
        let time = now()
        guard time.timeIntervalSince(lastAudio) >= silenceSeconds, restarts < maxRestarts else { return .none }
        if let lastRestart, time.timeIntervalSince(lastRestart) < silenceSeconds { return .none }
        restarts += 1
        lastRestart = time
        return .restartMic
    }

    /// True once no audio has arrived for `silenceSeconds`.
    var isSilent: Bool {
        guard isRunning, let lastAudio else { return false }
        return now().timeIntervalSince(lastAudio) >= silenceSeconds
    }

    private mutating func schedule(at time: Date) -> Date {
        lastScheduled = time
        let due = time.addingTimeInterval(deadlineSeconds)
        deadline = due
        return due
    }
}
