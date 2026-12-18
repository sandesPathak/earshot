import Foundation
import Observation
import WidgetKit

extension SessionSummary.Item {
    /// "1 h 12 min", "once", "4 times".
    var amount: String {
        seconds >= 60 ? SessionSummary.duration(seconds) : occurrences == 1 ? "once" : "\(occurrences) times"
    }
}

extension WidgetSnapshot {
    /// Builds what the widgets show from the engine's state.
    static func make(isListening: Bool, startedAt: Date?, waitingUntil: Date?, endsAt: Date?,
                     trackers: [Tracker], timeline: [Happening], lastSummary: SessionSummary?,
                     now: Date = Date()) -> WidgetSnapshot {
        let cooker = trackers.first { $0.sound.usesWhistleDetector }.map { tracker in
            Counter(name: tracker.sound.name, symbol: tracker.sound.symbol, tint: tracker.sound.tint,
                    count: tracker.count, target: tracker.mode.target,
                    unit: tracker.sound.units(tracker.mode.target ?? tracker.count))
        }
        let items = isListening
            ? SessionSummary.make(start: startedAt ?? now, end: now, timeline: timeline, trackers: []).items
            : lastSummary?.items ?? []
        let top = items.prefix(3).map {
            Sound(name: $0.sound.name, symbol: $0.sound.symbol, tint: $0.sound.tint, detail: $0.amount)
        }
        return WidgetSnapshot(isListening: isListening, startedAt: isListening ? startedAt : nil,
                              waitingUntil: waitingUntil, endsAt: endsAt, cooker: cooker,
                              lastSummary: lastSummary.map { Summary(headline: $0.headline, end: $0.end) },
                              top: Array(top))
    }

    /// Changes people notice straight away: listening started or stopped, a count, a new summary.
    func differsNoticeably(from other: WidgetSnapshot?) -> Bool {
        guard let other else { return true }
        return isListening != other.isListening || waitingUntil != other.waitingUntil
            || cooker?.count != other.cooker?.count || cooker?.target != other.cooker?.target
            || lastSummary != other.lastSummary
    }
}

/// Keeps the widgets in step with the app. iOS gives each app a daily budget of widget
/// reloads, so only noticeable changes reload straight away; the rest wait `quietGap`.
@MainActor
final class WidgetSync {
    static let shared = WidgetSync()

    static let quietGap: TimeInterval = 5 * 60

    private weak var engine: ListeningEngine?
    private var written: WidgetSnapshot?
    private var lastReload = Date.distantPast
    private var trailingReload: Task<Void, Never>?

    /// Starts following the engine. Safe to call more than once.
    func start(_ engine: ListeningEngine) {
        guard self.engine == nil else { return }
        self.engine = engine
        push()
        observe()
    }

    /// Re-arms after every change; the short wait folds the classifier's rapid updates together.
    private func observe() {
        guard let engine else { return }
        withObservationTracking {
            _ = (engine.isListening, engine.waitingForStart, engine.trackers, engine.summaries.first?.id,
                 engine.timeline.count, engine.timeline.first?.lastHeard)
        } onChange: {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(1))
                self?.push()
                self?.observe()
            }
        }
    }

    private func push() {
        guard let engine else { return }
        let snapshot = WidgetSnapshot.make(
            isListening: engine.isListening, startedAt: engine.startedAt,
            waitingUntil: engine.waitingForStart ? engine.schedule?.start : nil, endsAt: engine.schedule?.end,
            trackers: engine.trackers, timeline: engine.timeline, lastSummary: engine.summaries.first)
        guard snapshot != written else { return }
        let noticeable = snapshot.differsNoticeably(from: written)
        snapshot.save()
        written = snapshot
        if noticeable || Date().timeIntervalSince(lastReload) >= Self.quietGap {
            reload()
        } else if trailingReload == nil {
            let wait = Self.quietGap - Date().timeIntervalSince(lastReload)
            trailingReload = Task { [weak self] in
                try? await Task.sleep(for: .seconds(wait))
                self?.reload()
            }
        }
    }

    private func reload() {
        trailingReload?.cancel()
        trailingReload = nil
        lastReload = Date()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetSnapshot.widgetKind)
    }
}
