import Foundation

/// Starts the features that follow the engine from outside it: widgets, the alert light,
/// calming sounds and the Control Center button.
@MainActor
enum InsightsSetup {
    static func start(_ engine: ListeningEngine) async {
        WidgetSync.shared.start(engine)
        AlertWatcher.shared.start(engine)
        await ListenRequest.install { [weak engine] in
            guard let engine, !engine.isActive else { return }
            await engine.start()
        }
    }
}
