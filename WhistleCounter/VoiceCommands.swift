import AppIntents

/// Hands-free control through Siri, for when your hands are full.
/// iOS only lets an app start the microphone from the foreground, so "start" opens the app.
struct StartListeningIntent: AppIntent {
    static var title: LocalizedStringResource = "Start listening"
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let engine = ListeningEngine.shared
        if !engine.isListening { await engine.start() }
        let names = engine.trackers.map { $0.sound.name.lowercased() }
        return .result(dialog: "Listening for \(names.formatted(.list(type: .and))).")
    }
}

struct CheckCountsIntent: AppIntent {
    static var title: LocalizedStringResource = "Check what Earshot heard"

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let engine = ListeningEngine.shared
        guard engine.isListening else { return .result(dialog: "Earshot isn't listening right now.") }
        let lines = engine.trackers.map { "\($0.sound.name): \($0.countLine)" }
        return .result(dialog: "\(lines.joined(separator: ". ")).")
    }
}

struct StopListeningIntent: AppIntent {
    static var title: LocalizedStringResource = "Stop listening"

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        ListeningEngine.shared.stop()
        return .result(dialog: "Stopped listening.")
    }
}

struct EarshotShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartListeningIntent(),
                    phrases: ["Start \(.applicationName)", "Start listening with \(.applicationName)"],
                    shortTitle: "Start listening", systemImageName: "ear")
        AppShortcut(intent: CheckCountsIntent(),
                    phrases: ["Check \(.applicationName)", "What did \(.applicationName) hear"],
                    shortTitle: "Check counts", systemImageName: "number")
        AppShortcut(intent: StopListeningIntent(),
                    phrases: ["Stop \(.applicationName)", "Stop the alarm in \(.applicationName)"],
                    shortTitle: "Stop", systemImageName: "stop.fill")
    }
}
