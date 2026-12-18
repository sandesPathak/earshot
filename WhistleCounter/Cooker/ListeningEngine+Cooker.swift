import UIKit

/// Cooker mode's hooks into the engine. The engine calls these from a handful of single-line
/// hooks, so the cooker logic stays here and in `CookerController`.
extension ListeningEngine {
    var cookerTrackerIndex: Int? { trackers.firstIndex { $0.sound.usesWhistleDetector } }
    var cookerTracker: Tracker? { cookerTrackerIndex.map { trackers[$0] } }

    /// Lock-screen buttons and the timer reach the engine through these. Called once from init.
    func connectCooker() {
        cooker.onAdjust = { [weak self] delta in self?.adjustCooker(by: delta) }
        cooker.onStartTimer = { [weak self] in self?.startCookerTimer() }
        cooker.onTimerDone = { [weak self] in self?.ringCookerTimerDone() }
    }

    func cookerSessionStarted() {
        guard cookerTracker?.mode.target != nil else { return cooker.sessionEnded() }
        cooker.sessionStarted(whistles: cookerTracker?.count ?? 0)
    }

    // MARK: Plan

    /// Picks a dish: sets the cooker's alarm target and the low-flame timer.
    func chooseCookerDish(_ dish: CookerPreset.Dish) {
        let target = cooker.plan.choose(dish)
        setCookerTarget(target)
    }

    /// Saves an edited count or timer; the target follows when it's the dish being cooked.
    func editCookerDish(_ dish: CookerPreset.Dish, whistles: Int? = nil, lowFlameMinutes: Int? = nil) {
        guard let target = cooker.plan.edit(dish, whistles: whistles, lowFlameMinutes: lowFlameMinutes) else { return }
        setCookerTarget(target)
    }

    private func setCookerTarget(_ target: Int) {
        guard let i = cookerTrackerIndex else { return }
        trackers[i].mode = .alarmAt(target)
    }

    // MARK: Whistles

    /// Before a detected whistle is counted. Returns false when it's held because the phone
    /// was talking; it's counted later if the whistle is still sounding.
    func cookerShouldCount(_ i: Int) -> Bool {
        guard cooker.voice.isQuiet(at: cooker.currentTime) else {
            holdWhistleUntilQuiet()
            return false
        }
        let tracker = trackers[i]
        if let target = tracker.mode.target,
           cooker.willRingAgain(countBefore: tracker.count, target: target, alarmDone: tracker.alarmDone,
                                alreadyRinging: ringing != nil) {
            trackers[i].alarmDone = false
        }
        return true
    }

    /// The cooker's part of counting, in alarm mode: ring at the target (or again, if it's
    /// still whistling), otherwise a progress notification, then the spoken count.
    func recordCooker(_ tracker: Tracker, target: Int) {
        let plan = cooker.plan
        if tracker.count >= target && !tracker.alarmDone && ringing == nil {
            let reason: CookerRingReason = tracker.count > target ? .stillWhistling : .target
            let title = CookerText.progress(plan: plan, count: tracker.count, target: target)
            cooker.alarmStarted(reason, title: title)
            ringAlarm(for: tracker.id, alert: title, body: CookerText.alarmBody(reason, plan: plan))
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            let notice = cooker.progressNotice(count: tracker.count, target: target)
            Notifier.shared.post(title: notice.title, body: notice.body, urgent: notice.urgent)
        }
        cooker.counted(count: tracker.count, target: target)
    }

    func adjustCooker(by delta: Int) {
        guard let id = cookerTracker?.id else { return }
        adjust(id, by: delta)
    }

    /// Re-checks a held whistle every quarter second until the phone stops talking.
    private func holdWhistleUntilQuiet() {
        guard !cooker.holdingWhistle else { return }
        cooker.holdingWhistle = true
        Task { @MainActor [weak self] in
            for _ in 0..<60 {
                guard let self, !self.cooker.voice.isQuiet(at: self.cooker.currentTime) else { break }
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard let self else { return }
            self.cooker.holdingWhistle = false
            guard self.level.isWhistling, let i = self.cookerTrackerIndex else {
                EventRecorder.shared.record("whistleIgnoredWhileSpeaking")
                return
            }
            if self.cookerShouldCount(i) { self.adjust(self.trackers[i].id, by: 1) }
        }
    }

    // MARK: Low-flame timer

    func startCookerTimer() {
        if let id = cookerTracker?.id, ringing == id { stopAlarm() }
        cooker.startTimer(title: cooker.plan.title)
        syncLiveActivity()
    }

    func cancelCookerTimer() {
        cooker.cancelTimer()
        syncLiveActivity()
    }

    private func ringCookerTimerDone() {
        let title = "\(cooker.plan.title): timer done"
        let body = CookerText.alarmBody(.timerDone, plan: cooker.plan)
        guard let tracker = cookerTracker else {
            return Notifier.shared.post(title: title, body: body, urgent: true)
        }
        ringAlarm(for: tracker.id, alert: title, body: body)
    }

    // MARK: Alarm screen and lock screen

    /// Headline and detail for the alarm screen while the cooker rings.
    var cookerAlarmLines: (headline: String, detail: String)? {
        guard let tracker = cookerTracker, let target = tracker.mode.target else { return nil }
        let reason = cooker.ringReason
        let detail = reason == .timerDone ? CookerText.alarmBody(.timerDone, plan: cooker.plan)
            : CookerText.progress(plan: cooker.plan, count: tracker.count, target: target)
        return (CookerText.alarmHeadline(reason, plan: cooker.plan), detail)
    }

    /// The "Start N-min low-flame timer" offer, when the cooker rings at its target.
    var cookerTimerOffer: Int? {
        guard let id = cookerTracker?.id, ringing == id, cooker.ringReason == .target,
              cooker.plan.lowFlameMinutes > 0 else { return nil }
        return cooker.plan.lowFlameMinutes
    }

    /// Adds the cooker's progress, timer and buttons to the lock screen state, once cooking
    /// has begun (a dish picked, a whistle heard or a timer set).
    func withCookerInfo(_ state: ListenActivityAttributes.ContentState) -> ListenActivityAttributes.ContentState {
        guard let tracker = cookerTracker, let target = tracker.mode.target else { return state }
        let plan = cooker.plan
        let session = cooker.session
        let isRinging = ringing == tracker.id
        guard plan.dish != nil || tracker.count > 0 || session.timerEndsAt != nil || isRinging else { return state }

        var info = CookerActivityInfo(progress: CookerText.progress(plan: plan, count: tracker.count, target: target))
        info.timerStartedAt = session.timerStartedAt
        info.timerEndsAt = session.timerEndsAt
        if isRinging {
            let reason = cooker.ringReason
            info.alarmTitle = reason == .timerDone ? "\(plan.title): timer done" : info.progress
            info.alarmDetail = CookerText.alarmBody(reason, plan: plan)
            info.timerMinutes = cookerTimerOffer ?? 0
        }
        var state = state
        state.cooker = info
        return state
    }

    #if DEBUG
    /// `-demo cooker`: rajma at its sixth whistle, with the low-flame timer counting down.
    func loadCookerDemo(_ now: Date) {
        guard let i = cookerTrackerIndex else { return }
        let target = cooker.plan.choose(.rajmaChole)
        cooker.plan.edit(.rajmaChole, lowFlameMinutes: 10)
        trackers[i].mode = .alarmAt(target)
        trackers[i].times = (0..<target).map { now.addingTimeInterval(Double($0 - target) * 150 - 150) }
        trackers[i].alarmDone = true
        cooker.loadDemoTimer(startedMinutesAgo: 2.5)
    }
    #endif
}
