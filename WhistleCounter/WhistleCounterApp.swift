import SwiftUI

@main
struct WhistleCounterApp: App {
    @State private var engine = ListeningEngine.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(engine: engine)
                .task { await InsightsSetup.start(engine) }
                .task {
                    // Test hooks: `-resetlog` clears the event log, `-autostart` starts listening on launch.
                    let args = ProcessInfo.processInfo.arguments
                    if args.contains("-resetlog") { EventRecorder.shared.clear() }
                    if args.contains("-autostart") && !engine.isListening { await engine.start() }
                    #if DEBUG
                    if let i = args.firstIndex(of: "-demo"), i + 1 < args.count { engine.loadDemo(args[i + 1]) }
                    // `-schedulein 30 60`: a schedule starting in 30 s that lasts 60 s.
                    if let i = args.firstIndex(of: "-schedulein"), i + 2 < args.count,
                       let wait = Double(args[i + 1]), let length = Double(args[i + 2]) {
                        let start = Date().addingTimeInterval(wait)
                        await engine.start(schedule: ListenSchedule(start: start, end: start.addingTimeInterval(length)))
                    }
                    #endif
                }
                // iOS may close Earshot while it's away from the screen: save the session first.
                .onChange(of: scenePhase) { _, phase in
                    if phase != .active { engine.saveDraft(force: true) }
                }
        }
    }
}
