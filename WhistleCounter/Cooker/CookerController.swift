import Foundation
import UserNotifications

/// Cooker mode while listening: the plan, the low-flame timer, the "no whistle yet" warning,
/// spoken counts and system alarms. `ListeningEngine` owns one and calls it from its whistle
/// and alarm paths (see ListeningEngine+Cooker.swift).
@Observable @MainActor
final class CookerController {
    var plan: CookerPlan {
        didSet { CookerPlanStore.save(plan, to: defaults) }
    }
    private(set) var session = CookerSession()

    /// Engine hooks, set once by the engine.
    @ObservationIgnored var onAdjust: ((Int) -> Void)?
    @ObservationIgnored var onStartTimer: (() -> Void)?
    @ObservationIgnored var onTimerDone: (() -> Void)?

    @ObservationIgnored let voice = CookerVoice()
    /// A whistle heard while the phone was talking, waiting to be re-checked.
    @ObservationIgnored var holdingWhistle = false
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var timerTask: Task<Void, Never>?
    @ObservationIgnored private var ringingAlarmIDs: [UUID] = []
    @ObservationIgnored private var timerAlarmID: UUID?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private enum NoticeID {
        static let noWhistle = "cooker.noWhistle"
        static let timerDone = "cooker.timerDone"
    }

    /// `now` and `defaults` are swapped in tests for a fixed clock and a scratch store.
    init(now: @escaping () -> Date = Date.init, defaults: UserDefaults = .standard) {
        self.now = now
        self.defaults = defaults
        plan = CookerPlanStore.load(from: defaults)
        observeLiveActivityButtons()
    }

    var currentTime: Date { now() }
    var isTimerRunning: Bool { session.isTimerRunning(at: now()) }
    var ringReason: CookerRingReason { session.ringReason ?? .target }

    // MARK: Session

    func sessionStarted(whistles: Int) {
        session.start(at: now())
        scheduleNoWhistleWarning(whistles: whistles)
        if plan.useSystemAlarm, SystemAlarm.isSupported {
            Task { await SystemAlarm.requestAccess() }
        }
    }

    func sessionEnded() {
        cancelTimer()
        removeNotices([NoticeID.noWhistle])
        ringingAlarmIDs.forEach(SystemAlarm.cancel)
        ringingAlarmIDs = []
        session.end()
    }

    /// Call after the plan's "no whistle" minutes change mid-session.
    func scheduleNoWhistleWarning(whistles: Int) {
        removeNotices([NoticeID.noWhistle])
        guard let deadline = session.noWhistleDeadline(minutes: plan.noWhistleMinutes, whistles: whistles,
                                                       now: now()) else { return }
        scheduleNotice(id: NoticeID.noWhistle, title: CookerText.noWhistleTitle(plan: plan),
                       body: CookerText.noWhistleBody(minutes: plan.noWhistleMinutes), at: deadline)
    }

    // MARK: Whistles

    /// After each counted whistle (or +1): the warning is no longer needed, and the count is spoken.
    func counted(count: Int, target: Int) {
        if count > 0 { removeNotices([NoticeID.noWhistle]) }
        guard plan.speakCounts else { return }
        let minutes = plan.lowFlameMinutes
        voice.speak({ CookerPhrases.count(count, target: target, lowFlameMinutes: minutes, in: $0) }, in: plan.language)
    }

    /// The notification for a whistle before the target: a gentle "first whistle" nudge, or the count.
    func progressNotice(count: Int, target: Int) -> (title: String, body: String, urgent: Bool) {
        if count == 1, plan.firstWhistleAlert, target > 1 {
            return (CookerText.firstWhistleTitle, CookerText.firstWhistleBody, true)
        }
        return (plan.title, CookerText.progress(plan: plan, count: count, target: target), false)
    }

    func willRingAgain(countBefore: Int, target: Int, alarmDone: Bool, alreadyRinging: Bool) -> Bool {
        CookerSession.ringsAgain(enabled: plan.ringAgain, countBefore: countBefore, target: target,
                                 alarmDone: alarmDone, timerRunning: isTimerRunning, alreadyRinging: alreadyRinging)
    }

    // MARK: Alarm

    /// The app's alarm has started ringing for the cooker; ring the system alarm with it.
    func alarmStarted(_ reason: CookerRingReason, title: String) {
        session.ringReason = reason
        guard plan.useSystemAlarm, reason != .timerDone else { return }
        let id = UUID()
        ringingAlarmIDs.append(id)
        Task { await SystemAlarm.schedule(id: id, title: title, at: now().addingTimeInterval(1)) }
    }

    func alarmStopped() {
        session.ringReason = nil
        ringingAlarmIDs.forEach(SystemAlarm.cancel)
        ringingAlarmIDs = []
        if let timerAlarmID, !isTimerRunning {
            SystemAlarm.cancel(id: timerAlarmID)
            self.timerAlarmID = nil
        }
    }

    // MARK: Low-flame timer

    /// Starts the timer from the plan. Returns false when no timer is set.
    @discardableResult
    func startTimer(title: String) -> Bool {
        guard plan.lowFlameMinutes > 0 else { return false }
        cancelTimer()
        let end = session.startTimer(minutes: plan.lowFlameMinutes, at: now())
        let delay = max(0, end.timeIntervalSince(now()))
        timerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.timerFinished()
        }
        // A backup in case iOS suspends the app before the timer ends; removed when the app rings.
        scheduleNotice(id: NoticeID.timerDone, title: "\(title): timer done",
                       body: CookerText.alarmBody(.timerDone, plan: plan), at: end.addingTimeInterval(5))
        if plan.useSystemAlarm {
            let id = UUID()
            timerAlarmID = id
            Task { await SystemAlarm.schedule(id: id, title: "\(title): timer done", at: end) }
        }
        return true
    }

    /// Carries on a low-flame timer that was running when Earshot was closed. Its backup
    /// notification is still scheduled, so only the in-app countdown needs restarting.
    func resumeTimer(startedAt start: Date, endsAt end: Date) {
        guard end > now() else { return }
        timerTask?.cancel()
        session.resumeTimer(startedAt: start, endsAt: end)
        let delay = end.timeIntervalSince(now())
        timerTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.timerFinished()
        }
    }

    func cancelTimer() {
        timerTask?.cancel()
        timerTask = nil
        session.cancelTimer()
        removeNotices([NoticeID.timerDone])
        if let timerAlarmID { SystemAlarm.cancel(id: timerAlarmID) }
        timerAlarmID = nil
    }

    private func timerFinished() {
        timerTask = nil
        removeNotices([NoticeID.timerDone])
        session.cancelTimer()
        session.ringReason = .timerDone
        onTimerDone?()
        if plan.speakCounts { voice.speak(CookerPhrases.timerDone, in: plan.language) }
    }

    // MARK: Helpers

    private func observeLiveActivityButtons() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: .adjustCookerRequested, object: nil, queue: .main) { [weak self] note in
            let delta = note.userInfo?["delta"] as? Int ?? 0
            MainActor.assumeIsolated { self?.onAdjust?(delta) }
        })
        observers.append(center.addObserver(forName: .startCookerTimerRequested, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.onStartTimer?() }
        })
    }

    private func scheduleNotice(id: String, title: String, body: String, at date: Date) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        // Same key Notifier reads: shown as a banner even while the app is open.
        content.userInfo = ["urgent": true]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, date.timeIntervalSince(now())), repeats: false)
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    private func removeNotices(_ ids: [String]) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ids)
    }

    #if DEBUG
    /// Screenshots only: a timer that started a while ago, without scheduling anything.
    func loadDemoTimer(startedMinutesAgo: Double) {
        session.start(at: now().addingTimeInterval(-25 * 60))
        session.startTimer(minutes: plan.lowFlameMinutes, at: now().addingTimeInterval(-startedMinutesAgo * 60))
    }
    #endif
}
