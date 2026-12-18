import AVFoundation
import UIKit

struct LogEntry: Identifiable {
    let id = UUID()
    let date = Date()
    let text: String
}

/// App state the UI binds to: the trackers, what's being heard, suggestions and alarms.
@Observable @MainActor
final class ListeningEngine {
    /// One engine for the whole app, so Siri commands reach the session on screen.
    static let shared = ListeningEngine()

    private(set) var isListening = false
    private(set) var startedAt: Date?
    /// The listening window, when the session was scheduled ("10 PM to 6 AM").
    private(set) var schedule: ListenSchedule?
    /// The mic is on but a scheduled session hasn't reached its start time.
    private(set) var waitingForStart = false
    /// Finished sessions, newest first.
    private(set) var summaries: [SessionSummary] = SummaryStore.load()
    /// A session that was cut off when Earshot closed, waiting to carry on or be summed up.
    private(set) var interrupted: SessionDraft?
    /// The summary to show when the app is open, set when a session ends.
    var presentedSummary: SessionSummary?
    private(set) var level = LevelReading()
    /// Top sounds the classifier hears right now (raw labels, for logging).
    private(set) var hearingNow: [HeardSound] = []
    /// What's happening right now, as friendly sounds, loudest first.
    private(set) var rightNow: [NowSound] = []
    /// History of what was heard this session, newest first.
    var timeline: [Happening] { surroundings.entries }
    private(set) var log: [LogEntry] = []
    /// Tracker whose alarm is ringing.
    private(set) var ringing: Tracker.ID?
    private(set) var suggestion: CatalogSound?
    /// Last tracker that heard something, for the background flash.
    private(set) var lastFired: Tracker.ID?
    private(set) var fireCount = 0
    var errorMessage: String?

    var trackers: [Tracker] = TrackerStore.load() {
        didSet { TrackerStore.save(trackers); syncLiveActivity() }
    }
    /// Sounds marked "wrong, don't show this". They're left out of everything.
    var mutedSounds: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "mutedSounds") ?? []) {
        didSet {
            UserDefaults.standard.set(Array(mutedSounds), forKey: "mutedSounds")
            surroundings.muted = mutedSounds
        }
    }
    var sensitivityDb: Double = UserDefaults.standard.object(forKey: "sensitivityDb") as? Double ?? 15 {
        didSet { UserDefaults.standard.set(sensitivityDb, forKey: "sensitivityDb"); pushSettings() }
    }
    var minWhistleSeconds: Double = UserDefaults.standard.object(forKey: "minWhistleSeconds") as? Double ?? 0.9 {
        didSet { UserDefaults.standard.set(minWhistleSeconds, forKey: "minWhistleSeconds"); pushSettings() }
    }

    let knownLabels = AudioPipeline.knownSoundLabels()
    /// Cooker mode: dish presets, low-flame timer, spoken counts (ListeningEngine+Cooker.swift).
    let cooker = CookerController()

    @ObservationIgnored let pipeline: AudioPipeline
    @ObservationIgnored private let mic: MicCapture
    @ObservationIgnored private let alarm = AlarmPlayer()
    @ObservationIgnored private let liveActivity = LiveActivityController()
    @ObservationIgnored private var gates: [Tracker.ID: EventGate] = [:]
    @ObservationIgnored private var suggester = Suggester()
    /// Holds each detector whistle until the recognizer has had its say.
    @ObservationIgnored private var whistleVeto = WhistleVeto()
    private var surroundings = SurroundingsLog()
    /// Every time a sound was heard this session, saved with the summary for the sound diary.
    @ObservationIgnored private var diary = EventDiary()
    @ObservationIgnored private var lastActivityPush = Date.distantPast
    @ObservationIgnored private var activityPushPending = false
    @ObservationIgnored private var lastLevelRecord = Date.distantPast
    @ObservationIgnored private var stopObserver: NSObjectProtocol?
    @ObservationIgnored private var scheduleTask: Task<Void, Never>?
    @ObservationIgnored private let health = ListeningHealth()
    /// When each tracker last rang or notified, for its cooldown.
    @ObservationIgnored private var lastAlerts: [Tracker.ID: Date] = [:]
    /// Sound clips, alerts to another phone and loudness (see EventHooks).
    @ObservationIgnored private let hooks = EventHooks()
    @ObservationIgnored private var lastDraftSave = Date.distantPast
    /// Gaps from before Earshot was closed, and the time it was closed, for a carried-on session.
    @ObservationIgnored private var carriedGaps: [ListeningGap] = []
    /// Demo screens fake a session; it must never be saved as a real one.
    @ObservationIgnored private var isDemo = false

    init() {
        let pipeline = AudioPipeline()
        self.pipeline = pipeline
        mic = MicCapture(pipeline: pipeline)
        pipeline.onWhistle = { [weak self] in self?.handleWhistle() }
        pipeline.onLevel = { [weak self] in self?.handleLevel($0) }
        pipeline.onSounds = { [weak self] in self?.handleSounds($0) }
        mic.onResumed = { [weak self] in self?.addLog("Resumed after \($0)"); self?.health.micRestarted() }
        pipeline.onClassifierRestart = { [weak self] in self?.health.recognizerRestarted() }
        health.restartMic = { [weak self] in self?.mic.restart(reason: $0) }
        pipeline.onTaughtSound = { [weak self] in self?.handleTaughtSound($0) }
        pipeline.teachTap.update(models: TaughtSoundStore.shared.models())
        mic.onFailedToResume = { [weak self] reason in
            self?.health.failed()
            self?.isListening = false
            self?.errorMessage = "Listening stopped after \(reason). Tap Start listening to carry on."
            Notifier.shared.post(title: "Earshot stopped listening", body: "Open Earshot to start again.", urgent: true)
        }
        stopObserver = NotificationCenter.default.addObserver(forName: .stopAlarmRequested, object: nil,
                                                              queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopAlarm() }
        }
        surroundings.muted = mutedSounds
        pushSettings()
        liveActivity.endAll()
        connectCooker()
        hooks.attach(to: pipeline) { [weak self] in self?.addLog($0) }
        if let draft = SessionDraftStore.load() {
            if draft.savedAt.timeIntervalSince(draft.startedAt) >= 3 { interrupted = draft } else { SessionDraftStore.clear() }
        }
    }

    // MARK: Listening

    var isActive: Bool { isListening || waitingForStart }

    /// Starts listening now, or, with a schedule, between its start and end times.
    /// Every tracker's count starts from zero.
    func start(schedule: ListenSchedule? = nil, restoring draft: SessionDraft? = nil) async {
        errorMessage = nil
        // Starting afresh: a cut-off session is kept as a summary, not thrown away.
        if draft == nil, interrupted != nil { endInterrupted(present: false) }
        guard await AVAudioApplication.requestRecordPermission() else {
            errorMessage = "Microphone access is off. Turn it on in Settings › Earshot › Microphone."
            return
        }
        if isActive { stop() }
        do {
            // The mic goes on now even for a later start: iOS doesn't let a background app
            // switch it on, so it stays on and the analysis is paused until the start time.
            try mic.start()
        } catch {
            errorMessage = "Couldn't start the microphone: \(error.localizedDescription)"
            return
        }
        self.schedule = schedule
        if let schedule, schedule.startsLater {
            waitingForStart = true
            pipeline.setPaused(true)
            addLog("Scheduled for \(schedule.start.formatted(date: .omitted, time: .shortened))")
            EventRecorder.shared.record("scheduled", ["start": schedule.start.timeIntervalSince1970,
                                                      "end": schedule.end.timeIntervalSince1970])
            liveActivity.start(waitingState(schedule))
        } else {
            beginSession(restoring: draft)
        }
        if let schedule {
            scheduleTask = Task { [weak self] in await self?.follow(schedule) }
        }
        // Asked after listening has started, so the permission prompt never delays anything.
        await Notifier.shared.requestAuthorization()
    }

    /// Starts a session, or with `draft` carries on one that was cut off when Earshot closed:
    /// counts, timeline, diary and the low-flame timer pick up where they were.
    private func beginSession(restoring draft: SessionDraft? = nil) {
        pipeline.setPaused(false)
        waitingForStart = false
        gates = [:]
        lastAlerts = [:]
        whistleVeto.reset()
        if let draft {
            surroundings.restore(draft.timeline)
            diary = EventDiary(restoring: draft.events)
            carriedGaps = draft.gaps + [draft.closedGap()].compactMap { $0 }
            startedAt = draft.startedAt
        } else {
            for i in trackers.indices { trackers[i].resetSession() }
            surroundings.clear()
            diary = EventDiary()
            carriedGaps = []
            startedAt = Date()
        }
        hooks.sessionStarted()
        rightNow = []
        isListening = true
        lastDraftSave = .distantPast
        health.begin()
        cookerSessionStarted()
        if let draft, let start = draft.cookerTimerStart, let end = draft.cookerTimerEnd {
            cooker.resumeTimer(startedAt: start, endsAt: end)
        }
        addLog("Started listening")
        liveActivity.show(activityState)
        EventRecorder.shared.record("start", ["trackers": trackers.map(\.soundID)])
    }

    /// Waits for the schedule's start, then its end.
    private func follow(_ schedule: ListenSchedule) async {
        if waitingForStart {
            try? await Task.sleep(for: .seconds(max(0, schedule.start.timeIntervalSinceNow)))
            guard !Task.isCancelled, waitingForStart else { return }
            beginSession()
            Notifier.shared.post(title: "Earshot started listening",
                                 body: "Until \(schedule.end.formatted(date: .omitted, time: .shortened)).", urgent: false)
        }
        try? await Task.sleep(for: .seconds(max(0, schedule.end.timeIntervalSinceNow)))
        guard !Task.isCancelled, isListening else { return }
        stop()
    }

    /// Stops listening (or cancels a schedule that hasn't started) and, if anything was
    /// listened to, saves a summary and shows it.
    func stop() {
        // A whistle still waiting for the recognizer was heard while listening, so it counts.
        if isListening { settle(whistleVeto.timeUp(at: .distantFuture)) }
        stopAlarm()
        cooker.sessionEnded()
        scheduleTask?.cancel()
        scheduleTask = nil
        guard isActive else { return }
        mic.stop()
        pipeline.setPaused(false)
        let gaps = (carriedGaps + health.end()).sorted { $0.start < $1.start }
        let summary = isListening ? makeSummary(gaps: gaps) : nil
        carriedGaps = []
        SessionDraftStore.clear()
        isListening = false
        waitingForStart = false
        schedule = nil
        level = LevelReading()
        hearingNow = []
        rightNow = []
        suggestion = nil
        addLog("Stopped listening")
        EventRecorder.shared.record("stop", ["summary": summary?.headline ?? ""])
        guard let summary else { return liveActivity.endAll() }

        summaries.insert(summary, at: 0)
        SummaryStore.save(summaries)
        liveActivity.end(showing: summaryState(summary))
        presentedSummary = summary
        if UIApplication.shared.applicationState != .active {
            Notifier.shared.post(title: "Earshot summary, \(summary.spanLine)", body: summary.headline, urgent: false)
        }
    }

    private func makeSummary(gaps: [ListeningGap]) -> SessionSummary? {
        guard let startedAt, Date().timeIntervalSince(startedAt) >= 3 else { return nil }
        var summary = SessionSummary.make(start: startedAt, end: Date(), timeline: timeline, trackers: trackers,
                                          gaps: gaps, clipIDs: hooks.clipIDsByHappening)
        summary.events = diary.events(excluding: mutedSounds)
        return summary
    }

    // MARK: Closed mid-session

    /// Saves the session in progress, at most every 10 s unless `force` (when the app leaves the
    /// screen), so iOS closing Earshot loses at most a few seconds.
    func saveDraft(force: Bool = false) {
        guard isListening, !isDemo, let startedAt else { return }
        let now = Date()
        guard force || now.timeIntervalSince(lastDraftSave) >= 10 else { return }
        lastDraftSave = now
        let timer = cooker.session
        SessionDraftStore.save(SessionDraft(startedAt: startedAt, savedAt: now,
                                            scheduleStart: schedule?.start, scheduleEnd: schedule?.end,
                                            timeline: timeline, events: diary.events, gaps: carriedGaps,
                                            cookerTimerStart: timer.timerStartedAt, cookerTimerEnd: timer.timerEndsAt))
    }

    /// Carries on the session that was cut off, from where it stopped.
    func carryOn() async {
        guard let draft = interrupted else { return }
        interrupted = nil
        await start(schedule: draft.canCarryOn() ? draft.schedule : nil, restoring: draft)
    }

    /// Ends the cut-off session at the moment it stopped, and saves (and shows) its summary.
    func endInterrupted(present: Bool = true) {
        guard let draft = interrupted else { return }
        interrupted = nil
        SessionDraftStore.clear()
        var summary = SessionSummary.make(start: draft.startedAt, end: draft.savedAt, timeline: draft.timeline,
                                          trackers: trackers, gaps: draft.gaps)
        summary.events = draft.events.filter { !mutedSounds.contains($0.soundID) }
        summaries.insert(summary, at: 0)
        SummaryStore.save(summaries)
        if present { presentedSummary = summary }
    }

    /// Saves the tags the user picked for a past session ("alcohol", "window open").
    func setTags(_ tags: [String], for id: SessionSummary.ID) {
        guard let i = summaries.firstIndex(where: { $0.id == id }) else { return }
        summaries[i].tags = tags
        SummaryStore.save(summaries)
    }

    func deleteSummary(_ id: SessionSummary.ID) {
        summaries.removeAll { $0.id == id }
        SummaryStore.save(summaries)
    }

    func stopAlarm() {
        alarm.stop()
        cooker.alarmStopped()
        if let id = ringing, let i = trackers.firstIndex(where: { $0.id == id }) {
            trackers[i].alarmDone = true
        }
        ringing = nil
        syncLiveActivity()
    }

    // MARK: Trackers

    @discardableResult
    func addTracker(_ sound: CatalogSound) -> Tracker {
        if let existing = trackers.first(where: { $0.soundID == sound.id }) { return existing }
        let tracker = Tracker(sound: sound)
        trackers.append(tracker)
        if suggestion == sound { suggestion = nil }
        addLog("Now listening for \(sound.name.lowercased())")
        return tracker
    }

    func removeTracker(_ id: Tracker.ID) {
        if ringing == id { stopAlarm() }
        trackers.removeAll { $0.id == id }
        gates[id] = nil
    }

    func adjust(_ id: Tracker.ID, by delta: Int) {
        guard let i = trackers.firstIndex(where: { $0.id == id }) else { return }
        if delta > 0 {
            record(event: i, manual: true)
        } else if !trackers[i].times.isEmpty {
            trackers[i].times.removeLast()
        }
    }

    /// "Wrong, don't show this": hides a sound from now on and removes it from the timeline.
    func mute(_ soundID: String) {
        mutedSounds.insert(soundID)
        surroundings.remove(soundID)
        rightNow.removeAll { $0.sound.id == soundID }
        if suggestion?.id == soundID { suggestion = nil }
        addLog("Hid \(SoundCatalog.sound(id: soundID).name.lowercased())")
        syncLiveActivity()
    }

    func unmute(_ soundID: String) { mutedSounds.remove(soundID) }

    func happening(_ id: Happening.ID?) -> Happening? { timeline.first { $0.id == id } }

    func dismissSuggestion() {
        if let s = suggestion { suggester.snooze(s.id, now: Date()) }
        suggestion = nil
    }

    func tracker(_ id: Tracker.ID?) -> Tracker? { trackers.first { $0.id == id } }

    var trackedSoundIDs: Set<String> { Set(trackers.map(\.soundID)) }

    /// How close the current sound is to counting as a whistle (0 = background, 1 = loud enough).
    var whistleFill: Double {
        let span = level.thresholdDb - level.floorDb
        guard isListening, span > 0 else { return 0 }
        return Double(max(0, min(1, (level.bandDb - level.floorDb) / span)))
    }

    static var musicAndVoiceLabels: Set<String> { SoundCatalog.musicAndVoiceLabels }

    /// Overall loudness 0...1, drives the moving background.
    var loudness: Double {
        guard isListening else { return 0 }
        return Double(max(0, min(1, (level.totalDb + 75) / 45)))
    }

    // MARK: Events

    /// The detector heard a whistle. It waits a moment for the recognizer, which may say it was
    /// really a baby or a smoke alarm (see WhistleVeto).
    private func handleWhistle() {
        guard !hooks.ignoringPlayback else { return }
        EventRecorder.shared.record("whistle", ["peakHz": Int(level.peakHz)])
        settle(whistleVeto.whistleHeard(at: Date()))
        guard let deadline = whistleVeto.nextDeadline else { return }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(max(0, deadline.timeIntervalSinceNow)))
            guard let self else { return }
            settle(whistleVeto.timeUp(at: Date()))
        }
    }

    private func settle(_ verdicts: [WhistleVerdict]) {
        for verdict in verdicts {
            switch verdict {
            case .count: countWhistle()
            case let .ignore(_, because):
                addLog("Ignored a whistle: \(because)")
                EventRecorder.shared.record("whistleIgnored", ["because": because])
            }
        }
    }

    private func countWhistle() {
        surroundings.note(SoundCatalog.cookerWhistleID, at: Date(), peakDb: hooks.recentPeakDb())
        diary.note(SoundCatalog.cookerWhistleID, at: Date())
        hooks.timelineUpdated(timeline)
        syncLiveActivity()
        if let i = trackers.firstIndex(where: { $0.sound.usesWhistleDetector }) {
            guard cookerShouldCount(i) else { return }
            record(event: i)
        } else if let offer = suggester.whistleHeard(tracked: trackedSoundIDs, at: Date()) {
            offerSuggestion(offer)
        }
    }

    /// A sound the user taught Earshot: logged and counted like a catalog sound.
    private func handleTaughtSound(_ soundID: String) {
        EventRecorder.shared.record("taughtSound", ["sound": soundID])
        guard isListening, !mutedSounds.contains(soundID), !hooks.ignoringPlayback else { return }
        surroundings.note(soundID, at: Date(), peakDb: hooks.recentPeakDb())
        diary.note(soundID, at: Date())
        hooks.timelineUpdated(timeline)
        syncLiveActivity()
        if let i = trackers.firstIndex(where: { $0.soundID == soundID }) { record(event: i) }
    }

    private func handleSounds(_ confidences: [String: Double]) {
        health.soundsArrived()
        guard !hooks.ignoringPlayback else { return }
        settle(whistleVeto.answerArrived(confidences, at: Date()))
        hearingNow = confidences.filter { $0.value >= 0.15 && $0.key != "silence" }
            .sorted { $0.value > $1.value }.prefix(6)
            .map { HeardSound(label: $0.key, confidence: $0.value) }
        if !hearingNow.isEmpty {
            EventRecorder.shared.record("sounds", ["labels": hearingNow.prefix(4).map { "\($0.label):\(Int($0.confidence * 100))" }])
        }
        let now = Date()
        let musicOrVoice = confidences.contains { Self.musicAndVoiceLabels.contains($0.key) && $0.value >= 0.5 }
        let source = musicOrVoice ? level.source : .unknown
        let heardIDs = surroundings.feed(confidences, source: source, at: now, peakDb: hooks.recentPeakDb(at: now))
        diary.note(heardIDs, at: now)
        hooks.timelineUpdated(timeline, at: now)
        saveDraft()
        rightNow = heardIDs.prefix(3).map { id in
            let sound = SoundCatalog.sound(id: id)
            let best = sound.labels.compactMap { label in confidences[label].map { (label, $0) } }
                .max { $0.1 < $1.1 }
            let speakerApplies = sound.labels.contains { Self.musicAndVoiceLabels.contains($0) }
            return NowSound(sound: sound, confidence: best?.1 ?? 0, source: speakerApplies ? source : .unknown,
                            since: surroundings.entries.first { $0.soundID == id }?.started ?? now,
                            label: best?.0 ?? "")
        }
        syncLiveActivity()
        let musicPlaying = confidences.contains { Self.musicAndVoiceLabels.contains($0.key) && $0.value >= 0.6 }
        for i in trackers.indices where !trackers[i].sound.usesWhistleDetector {
            let labels = trackers[i].sound.labels
            var best = labels.compactMap { confidences[$0] }.max() ?? 0
            // Same rule as the timeline: over music, only clear results count.
            if musicPlaying, !labels.contains(where: Self.musicAndVoiceLabels.contains), best < 0.8 { best = 0 }
            var gate = gates[trackers[i].id] ?? EventGate()
            gate.apply(trackers[i].rules)
            let fired = gate.feed(best, at: now)
            gates[trackers[i].id] = gate
            if fired { record(event: i) }
        }
        // Only sounds that made it onto the timeline are suggested, so the same rules apply.
        let listed = Set(heardIDs)
        let listedConfidences = confidences.filter { listed.contains(SoundCatalog.sound(forLabel: $0.key).id) }
        if let offer = suggester.feed(listedConfidences, tracked: trackedSoundIDs.union(mutedSounds), at: now) {
            offerSuggestion(offer)
        }
    }

    /// `manual` for the + button: it counts, but saves no clip and sends no alert.
    private func record(event i: Int, manual: Bool = false) {
        let ringingBefore = ringing
        trackers[i].times.append(Date())
        let tracker = trackers[i]
        let sound = tracker.sound
        lastFired = tracker.id
        fireCount += 1
        addLog("\(sound.name): \(tracker.countLine)")
        EventRecorder.shared.record("event", ["sound": sound.id, "count": tracker.count])
        let decision = AlertDecision.decide(for: tracker, at: Date(), lastAlert: lastAlerts[tracker.id],
                                            alarmBusy: ringing != nil)
        if decision.alerted { lastAlerts[tracker.id] = Date() }
        // Cooker mode handles its own alarms and messages, within the same quiet hours and cooldown.
        if sound.usesWhistleDetector, let target = tracker.mode.target {
            switch decision {
            case .alarmSilenced:
                trackers[i].alarmDone = true
                cooker.counted(count: tracker.count, target: target)
            case .countOnly:
                cooker.counted(count: tracker.count, target: target)
            case .ringAlarm, .notify:
                recordCooker(tracker, target: target)
            }
            return
        }
        switch (decision, tracker.mode) {
        case (.alarmSilenced, _):
            trackers[i].alarmDone = true
        case (.countOnly, _):
            break
        case (.ringAlarm, _):
            ringing = tracker.id
            alarm.start()
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
            liveActivity.update(activityState, alert: "\(sound.name): \(tracker.countLine)")
            Notifier.shared.post(title: "\(sound.name): \(tracker.countLine)",
                                 body: sound.usesWhistleDetector ? "Turn off the stove." : "Tap to stop the alarm.",
                                 urgent: true)
        case (.notify, .alarmAt):
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Notifier.shared.post(title: sound.name, body: tracker.countLine, urgent: false)
        case (.notify, .everyTime):
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            Notifier.shared.post(title: "Heard: \(sound.name.lowercased())", body: tracker.countLine, urgent: true)
        case (.notify, .silent):
            break
        }
        guard !manual else { return }
        hooks.trackerCounted(tracker, alarm: ringing == tracker.id && ringingBefore != tracker.id,
                             happeningID: timeline.first { $0.soundID == tracker.soundID }?.id)
    }

    /// Rings the full alarm outside the count rules: cooker mode's target, ring-again and timer.
    func ringAlarm(for id: Tracker.ID, alert: String, body: String) {
        ringing = id
        alarm.start()
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
        liveActivity.update(activityState, alert: alert)
        Notifier.shared.post(title: alert, body: body, urgent: true)
    }

    private func offerSuggestion(_ sound: CatalogSound) {
        suggestion = sound
        addLog("\(sound.name) heard nearby")
        if UIApplication.shared.applicationState != .active {
            Notifier.shared.post(title: "\(sound.name) heard nearby",
                                 body: "Open Earshot to keep a count of it.", urgent: false)
        }
    }

    private func handleLevel(_ reading: LevelReading) {
        level = reading
        health.audioArrived()
        hooks.levelChanged(reading)
        guard Date().timeIntervalSince(lastLevelRecord) >= 0.5 else { return }
        lastLevelRecord = Date()
        var fields: [String: Any] = ["aboveFloorDb": Int(reading.bandDb - reading.floorDb),
                                     "floorDb": Int(reading.floorDb), "peakHz": Int(reading.peakHz),
                                     "source": reading.source.rawValue]
        if let bass = reading.bassToMidDb { fields["bassToMidDb"] = Int(bass) }
        EventRecorder.shared.record("level", fields)
    }

    // MARK: Helpers

    private var activityState: ListenActivityAttributes.ContentState {
        func item(_ t: Tracker) -> ListenActivityAttributes.Item {
            .init(name: t.sound.name, symbol: t.sound.symbol, tint: t.sound.tint, count: t.count,
                  target: t.mode.target, unit: t.sound.units(t.mode.target ?? t.count), lastHeard: t.lastHeard)
        }
        let nowIDs = Set(rightNow.map(\.sound.id))
        func kind(_ label: String, _ sound: CatalogSound) -> String {
            let name = label.isEmpty ? "" : SoundCatalog.labelName(label)
            return name == sound.name ? "" : name
        }
        let now = rightNow.prefix(3).map {
            ListenActivityAttributes.Heard(name: $0.sound.name, symbol: $0.sound.symbol, tint: $0.sound.tint,
                                           detail: $0.source == .smallSpeaker ? "phone speaker" : "", at: $0.since,
                                           sure: Int($0.confidence * 100), kind: kind($0.label, $0.sound))
        }
        let recent = timeline.filter { !nowIDs.contains($0.soundID) }.prefix(3).map {
            ListenActivityAttributes.Heard(name: $0.sound.name, symbol: $0.sound.symbol, tint: $0.sound.tint,
                                           detail: $0.detail, at: $0.lastHeard, sure: Int($0.peak * 100),
                                           kind: kind($0.labels.max { $0.value < $1.value }?.key ?? "", $0.sound))
        }
        return withCookerInfo(.init(startedAt: startedAt ?? Date(), now: Array(now), recent: Array(recent),
                                    items: Array(trackers.prefix(4).map(item)), alarm: tracker(ringing).map(item),
                                    endsAt: schedule?.end, checkedAt: health.checkedAt ?? Date()))
    }

    private func waitingState(_ schedule: ListenSchedule) -> ListenActivityAttributes.ContentState {
        var state = activityState
        state.startedAt = schedule.start
        state.now = []
        state.recent = []
        state.waitingUntil = schedule.start
        state.endsAt = schedule.end
        return state
    }

    private func summaryState(_ summary: SessionSummary) -> ListenActivityAttributes.ContentState {
        var state = activityState
        state.now = []
        state.alarm = nil
        state.summary = .init(span: summary.spanLine, headline: summary.headline, top: summary.items.prefix(3).map {
            let amount = $0.seconds >= 60 ? SessionSummary.duration($0.seconds)
                       : $0.occurrences == 1 ? "once" : "\($0.occurrences) times"
            return .init(name: $0.sound.name, symbol: $0.sound.symbol, tint: $0.sound.tint, detail: amount, at: $0.last)
        })
        return state
    }

    /// Pushes to the lock screen at most every 2 s; the classifier reports every 0.75 s.
    func syncLiveActivity() {
        guard isListening, !activityPushPending else { return }
        let wait = 2 - Date().timeIntervalSince(lastActivityPush)
        guard wait > 0 else {
            lastActivityPush = Date()
            liveActivity.update(activityState)
            return
        }
        activityPushPending = true
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(wait))
            activityPushPending = false
            syncLiveActivity()
        }
    }

    private func addLog(_ text: String) {
        log.insert(LogEntry(text: text), at: 0)
        if log.count > 80 { log.removeLast() }
    }

    private func pushSettings() {
        var settings = DetectorSettings()
        settings.sensitivityDb = Float(sensitivityDb)
        settings.minWhistleSeconds = minWhistleSeconds
        CookerCalibrationStore.load()?.apply(to: &settings)
        pipeline.update(settings: settings)
    }

    #if DEBUG
    /// Debug builds only: fakes a session so each screen can be screenshotted without a microphone.
    func loadDemo(_ name: String) {
        let now = Date()
        isDemo = true
        trackers = [SoundCatalog.cookerWhistleID, "doorbell", "baby", "dog"].map {
            Tracker(sound: SoundCatalog.sound(id: $0))
        }
        trackers[0].times = [now.addingTimeInterval(-540), now.addingTimeInterval(-252)]
        trackers[1].times = [now.addingTimeInterval(-660)]
        trackers[3].times = [now.addingTimeInterval(-900), now.addingTimeInterval(-420), now.addingTimeInterval(-60)]
        startedAt = now.addingTimeInterval(-14 * 60)
        isListening = true
        level = LevelReading(bandDb: -62, floorDb: -80, thresholdDb: -65, peakHz: 2800, isWhistling: false, totalDb: -45,
                             source: .smallSpeaker, bassToMidDb: -22)
        let feed: [(Double, [String: Double], SoundSource)] = [
            (-900, ["dog_bark": 0.9], .unknown), (-880, ["dog_bark": 0.9], .unknown), (-850, ["dog": 0.8], .unknown),
            (-700, ["water_tap_faucet": 0.9], .unknown), (-660, ["door_bell": 0.92], .unknown),
            (-540, [:], .unknown), (-420, ["dog_bark": 0.9], .unknown), (-252, [:], .unknown),
            (-200, ["speech": 0.9], .smallSpeaker), (-60, ["dog_bark": 0.9], .unknown),
        ]
        surroundings.clear()
        for (offset, confidences, source) in feed {
            if confidences.isEmpty {
                surroundings.note(SoundCatalog.cookerWhistleID, at: now.addingTimeInterval(offset))
            } else {
                surroundings.feed(confidences, source: source, at: now.addingTimeInterval(offset), peakDb: -36)
                surroundings.feed(confidences, source: source, at: now.addingTimeInterval(offset + 0.75), peakDb: -36)
            }
        }
        twiceDemo(["engine_idling": 0.84, "engine": 0.7], at: now.addingTimeInterval(-500))
        for t in stride(from: -400.0, through: -1, by: 0.75) {
            surroundings.feed(["music": 0.88].merging(t > -3 ? ["speech": 0.72] : [:]) { a, _ in a }, source: .smallSpeaker,
                              at: now.addingTimeInterval(t))
        }
        _ = hooks.demoClips(for: timeline)
        hearingNow = [HeardSound(label: "music", confidence: 0.88), HeardSound(label: "speech", confidence: 0.72),
                      HeardSound(label: "television", confidence: 0.41), HeardSound(label: "cat_meow", confidence: 0.22),
                      HeardSound(label: "engine_idling", confidence: 0.17)]
        rightNow = [NowSound(sound: SoundCatalog.sound(forLabel: "music"), confidence: 0.88, source: .smallSpeaker,
                             since: now.addingTimeInterval(-400), label: "music"),
                    NowSound(sound: SoundCatalog.sound(id: "talking"), confidence: 0.72, source: .smallSpeaker, since: now,
                             label: "speech")]
        if name == "quiet" { rightNow = [] }
        if name == "cooker" { loadCookerDemo(now) }
        if name != "idle" { liveActivity.start(activityState) }
        if name == "suggest" { suggestion = SoundCatalog.sound(id: "microwave") }
        if name == "alarm" {
            trackers[0].times.append(now)
            ringing = trackers[0].id
        }
        if name == "idle" || name == "interrupted" { isListening = false; hearingNow = [] }
        if name == "interrupted" {
            interrupted = SessionDraft(startedAt: now.addingTimeInterval(-52 * 60), savedAt: now.addingTimeInterval(-6 * 60),
                                       timeline: timeline, events: [])
            liveActivity.endAll()
        }
        if name == "source" { trackers = [trackers[0], trackers[1]] }
        if name == "waiting" {
            let start = Calendar.current.date(bySettingHour: 22, minute: 0, second: 0, of: now)!
            schedule = ListenSchedule(start: start.addingTimeInterval(start < now ? 86_400 : 0),
                                      end: start.addingTimeInterval((start < now ? 86_400 : 0) + 8 * 3600))
            isListening = false
            waitingForStart = true
            rightNow = []
            surroundings.clear()
            for i in trackers.indices { trackers[i].resetSession() }
            liveActivity.start(waitingState(schedule!))
        }
        if name == "history" { summaries = DemoHistory.make(now: now); isListening = false; rightNow = [] }
        if name == "summary" || name == "ended" || name == "gaps" {
            let night = Self.demoNight(now)
            let summary = SessionSummary.make(start: now.addingTimeInterval(-8 * 3600 + 120), end: now,
                                              timeline: night, trackers: [trackers[0], trackers[3]],
                                              gaps: name == "gaps" ? ListeningGap.demo(end: now) : [],
                                              clipIDs: hooks.demoClips(for: night))
            summaries = [summary] + summaries.filter { $0.headline != summary.headline }
            isListening = false
            rightNow = []
            if name == "summary" || name == "gaps" { presentedSummary = summary }
            liveActivity.end(showing: summaryState(summary))
        }
    }

    private func twiceDemo(_ c: [String: Double], at date: Date) {
        surroundings.feed(c, source: .unknown, at: date, peakDb: -48)
        surroundings.feed(c, source: .unknown, at: date.addingTimeInterval(0.75), peakDb: -48)
    }

    /// A made-up night for screenshots: snoring on and off, a dog, a door, a phone.
    private static func demoNight(_ end: Date) -> [Happening] {
        var log = SurroundingsLog()
        let start = end.addingTimeInterval(-8 * 3600)
        func feed(_ label: String, at minutes: Double, for length: Double = 0) {
            for t in stride(from: 0, through: max(length * 60, 0.75), by: 0.75) {
                log.feed([label: 0.9], source: .unknown, at: start.addingTimeInterval(minutes * 60 + t),
                         peakDb: label == "dog_bark" ? -24 : -55)
            }
        }
        feed("snoring", at: 70, for: 40); feed("snoring", at: 200, for: 32)
        feed("dog_bark", at: 150); feed("dog_bark", at: 150.5); feed("dog_bark", at: 151); feed("dog_bark", at: 330)
        feed("door_bell", at: 15); feed("cough", at: 260); feed("cough", at: 261)
        feed("ringtone", at: 455); feed("speech", at: 470, for: 3)
        return log.entries
    }
    #endif
}

/// Trackers survive app restarts; the cooker whistle is there on first launch.
enum TrackerStore {
    private static let key = "trackers.v2"

    static func load() -> [Tracker] {
        if let data = UserDefaults.standard.data(forKey: key),
           let trackers = try? JSONDecoder().decode([Tracker].self, from: data) {
            return trackers
        }
        return [Tracker(sound: SoundCatalog.sound(id: SoundCatalog.cookerWhistleID))]
    }

    static func save(_ trackers: [Tracker]) {
        UserDefaults.standard.set(try? JSONEncoder().encode(trackers), forKey: key)
    }
}
