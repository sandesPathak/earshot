import Foundation
#if canImport(AlarmKit)
import AlarmKit
import SwiftUI
#endif

/// The system alarm (AlarmKit, iOS 26 and later), which rings through silent mode and Focus
/// and shows on the lock screen like the Clock app's alarms. On older iOS every call does
/// nothing and the app's own alarm rings as before.
///
/// Alarms are scheduled for a fixed time, never as countdowns: a countdown would need an
/// extra AlarmKit widget, and the low-flame countdown already shows in Earshot's own card.
enum SystemAlarm {
    static var isSupported: Bool {
        if #available(iOS 26.0, *) { return true }
        return false
    }

    /// Asks once, the first time it's needed. Returns true when alarms are allowed.
    @discardableResult
    static func requestAccess() async -> Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            let manager = AlarmManager.shared
            switch manager.authorizationState {
            case .authorized: return true
            case .denied: return false
            case .notDetermined: return (try? await manager.requestAuthorization()) == .authorized
            @unknown default: return false
            }
        }
        #endif
        return false
    }

    static var isAuthorized: Bool {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) { return AlarmManager.shared.authorizationState == .authorized }
        #endif
        return false
    }

    /// Rings at `date` with `title`. Stopping it runs `StopAlarmIntent`, which stops the
    /// app's own alarm too, so one tap silences both.
    static func schedule(id: UUID, title: String, at date: Date) async {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            guard isAuthorized else { return }
            let configuration = AlarmManager.AlarmConfiguration<CookerAlarmMetadata>.alarm(
                schedule: .fixed(date), attributes: attributes(title: title), stopIntent: StopAlarmIntent())
            do {
                _ = try await AlarmManager.shared.schedule(id: id, configuration: configuration)
            } catch {
                EventRecorder.shared.record("systemAlarmFailed", ["message": error.localizedDescription])
            }
        }
        #endif
    }

    /// Stops it if it's ringing and removes it if it's still waiting.
    static func cancel(id: UUID) {
        #if canImport(AlarmKit)
        if #available(iOS 26.0, *) {
            try? AlarmManager.shared.stop(id: id)
            try? AlarmManager.shared.cancel(id: id)
        }
        #endif
    }
}

#if canImport(AlarmKit)
@available(iOS 26.0, *)
struct CookerAlarmMetadata: AlarmMetadata {}

@available(iOS 26.0, *)
private func attributes(title: String) -> AlarmAttributes<CookerAlarmMetadata> {
    let resource = LocalizedStringResource(stringLiteral: title)
    let alert: AlarmPresentation.Alert
    if #available(iOS 26.1, *) {
        alert = AlarmPresentation.Alert(title: resource)
    } else {
        alert = AlarmPresentation.Alert(title: resource,
                                        stopButton: AlarmButton(text: "Stop", textColor: .white, systemImageName: "stop.fill"))
    }
    return AlarmAttributes(presentation: AlarmPresentation(alert: alert), metadata: CookerAlarmMetadata(),
                           tintColor: Color(hex: 0xFF9500))
}
#endif
