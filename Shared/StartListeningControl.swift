import AppIntents
import Foundation

/// The Control Center button. iOS only lets an app turn the microphone on from the
/// foreground, so the intent opens Earshot and the app starts listening.
/// Compiled into the app and the widget extension: the control needs the type, the app runs it.
struct StartListeningControlIntent: AppIntent {
    static var title: LocalizedStringResource = "Start Earshot"
    static var description = IntentDescription("Opens Earshot and starts listening.")
    static var openAppWhenRun = true
    /// Siri and Shortcuts already have "Start listening"; this one is only for the control.
    static var isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        await ListenRequest.deliver()
        return .result()
    }
}

/// Hands the control's request to the app, which registers `handler` as it launches.
@MainActor
enum ListenRequest {
    static var handler: (() async -> Void)?

    private static let pendingKey = "startListeningRequested"

    static func deliver() async {
        // A cold launch may run the intent before the app's first screen has registered.
        for _ in 0..<30 where handler == nil {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if let handler {
            await handler()
        } else {
            UserDefaults.standard.set(true, forKey: pendingKey)
        }
    }

    /// Called by the app once it's ready: runs a request that arrived before it was.
    static func install(_ handler: @escaping () async -> Void) async {
        self.handler = handler
        guard UserDefaults.standard.bool(forKey: pendingKey) else { return }
        UserDefaults.standard.set(false, forKey: pendingKey)
        await handler()
    }
}
