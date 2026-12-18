import Foundation
import Observation
import UIKit
#if EARSHOT_HOMEKIT
import HomeKit
#endif

/// The order of on/off writes for a flash. It always ends where the light started,
/// so a light that was on is left on and one that was off is left off.
enum FlashPattern {
    static func steps(startingOn: Bool, flashes: Int = 3) -> [Bool] {
        (0..<max(0, flashes)).flatMap { _ in [!startingOn, startingOn] }
    }
}

/// A light the user can pick.
struct LightChoice: Identifiable, Equatable {
    let id: UUID
    let name: String
    /// "Living room, Home"
    let place: String
}

/// Flashes a HomeKit light when an alarm rings or a "notify" sound is heard. Off by default.
///
/// HomeKit only lets apps control accessories while they're in the foreground: writes from a
/// backgrounded app are refused, even one kept running by background audio. So the light
/// flashes only while Earshot is open, and the settings say so.
@Observable @MainActor
final class AlertLight: NSObject {
    static let shared = AlertLight()

    /// Off unless the user turns it on. HomeKit isn't touched (and its permission isn't asked) until then.
    var isEnabled = UserDefaults.standard.bool(forKey: "alertLight.enabled") {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "alertLight.enabled")
            if isEnabled { connect() }
        }
    }
    var lightID: UUID? = UserDefaults.standard.string(forKey: "alertLight.id").flatMap(UUID.init) {
        didSet { UserDefaults.standard.set(lightID?.uuidString, forKey: "alertLight.id") }
    }
    private(set) var lights: [LightChoice] = []
    private(set) var isFlashing = false
    /// Shown under the picker: no permission, no lights found, or why the last flash was skipped.
    private(set) var note: String?

    static let available: Bool = {
        #if EARSHOT_HOMEKIT
        return true
        #else
        return false
        #endif
    }()

    /// Flashes the chosen light three times, then puts it back as it was.
    func flash() {
        guard isEnabled, !isFlashing, lightID != nil else { return }
        guard UIApplication.shared.applicationState == .active else {
            note = "Skipped a flash while Earshot was in the background."
            return
        }
        #if EARSHOT_HOMEKIT
        guard let power = powerCharacteristic() else {
            note = "Couldn't find that light. Pick it again."
            return
        }
        isFlashing = true
        Task {
            defer { isFlashing = false }
            do {
                try await power.readValue()
                let startedOn = (power.value as? Bool) ?? ((power.value as? NSNumber)?.boolValue ?? false)
                for on in FlashPattern.steps(startingOn: startedOn) {
                    try await power.writeValue(on)
                    try await Task.sleep(for: .milliseconds(600))
                }
                note = nil
            } catch {
                note = "The light didn't respond: \(error.localizedDescription)"
            }
        }
        #endif
    }

    #if EARSHOT_HOMEKIT
    private var homeManager: HMHomeManager?

    private func connect() {
        guard homeManager == nil else { return refreshLights() }
        let manager = HMHomeManager()
        manager.delegate = self
        homeManager = manager
    }

    private func refreshLights() {
        guard let homeManager else { return }
        if homeManager.authorizationStatus.contains(.determined), !homeManager.authorizationStatus.contains(.authorized) {
            lights = []
            note = "Earshot isn't allowed to use Home. Turn it on in Settings › Earshot › Home Data."
            return
        }
        lights = homeManager.homes.flatMap { home in
            home.accessories.filter { $0.services.contains(where: Self.isLight) }.map {
                LightChoice(id: $0.uniqueIdentifier, name: $0.name,
                            place: [$0.room?.name, home.name].compactMap { $0 }.joined(separator: ", "))
            }
        }
        note = lights.isEmpty ? "No lights found in the Home app." : nil
    }

    private static func isLight(_ service: HMService) -> Bool { service.serviceType == HMServiceTypeLightbulb }

    private func powerCharacteristic() -> HMCharacteristic? {
        connect()
        let accessory = homeManager?.homes.flatMap(\.accessories).first { $0.uniqueIdentifier == lightID }
        return accessory?.services.first(where: Self.isLight)?.characteristics
            .first { $0.characteristicType == HMCharacteristicTypePowerState }
    }
    #else
    private func connect() {}
    #endif

    override init() {
        super.init()
        if isEnabled { connect() }
    }
}

#if EARSHOT_HOMEKIT
extension AlertLight: HMHomeManagerDelegate {
    nonisolated func homeManagerDidUpdateHomes(_ manager: HMHomeManager) {
        Task { @MainActor in self.refreshLights() }
    }

    nonisolated func homeManager(_ manager: HMHomeManager, didUpdate status: HMHomeManagerAuthorizationStatus) {
        Task { @MainActor in self.refreshLights() }
    }
}
#endif
