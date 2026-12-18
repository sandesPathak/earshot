import Foundation
import Observation

/// Reacts to the engine's alerts without the engine knowing: flashes the HomeKit light and
/// plays a dog's calming sound. Watching `fireCount` and `ringing` keeps both features out
/// of the engine's event code.
@MainActor
final class AlertWatcher {
    static let shared = AlertWatcher()

    private weak var engine: ListeningEngine?
    private var seenFireCount = 0
    private var wasRinging = false

    func start(_ engine: ListeningEngine) {
        guard self.engine == nil else { return }
        self.engine = engine
        seenFireCount = engine.fireCount
        wasRinging = engine.ringing != nil
        observe()
    }

    private func observe() {
        guard let engine else { return }
        withObservationTracking {
            _ = (engine.fireCount, engine.ringing)
        } onChange: {
            // onChange runs before the new value is stored; read it on the next turn.
            Task { @MainActor [weak self] in
                self?.check()
                self?.observe()
            }
        }
    }

    private func check() {
        guard let engine else { return }
        let ringing = engine.ringing != nil
        if ringing && !wasRinging {
            CalmingSound.shared.stop()
            AlertLight.shared.flash()
        }
        wasRinging = ringing

        guard engine.fireCount > seenFireCount else { return }
        seenFireCount = engine.fireCount
        guard let tracker = engine.tracker(engine.lastFired) else { return }
        if tracker.mode == .everyTime { AlertLight.shared.flash() }
        CalmingSound.shared.trackerFired(tracker, alarmRinging: ringing)
    }
}
