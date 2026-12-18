import Foundation

/// What happens when a tracked sound is heard.
enum AlertMode: Codable, Hashable {
    /// Count, and ring a full alarm when the count reaches the number.
    case alarmAt(Int)
    /// A notification each time.
    case everyTime
    /// Just keep a count.
    case silent

    var target: Int? {
        if case let .alarmAt(n) = self { return n }
        return nil
    }
}

/// One sound being listened for, with its count for the current listening session.
struct Tracker: Identifiable, Codable, Hashable {
    var id = UUID()
    var soundID: String
    var mode: AlertMode
    var times: [Date] = []
    /// Set once its alarm has rung, so it doesn't ring again this session.
    var alarmDone = false
    /// Saved alert rules; nil (as in data saved before rules existed) means the standard ones. Use `rules`.
    var alertRules: AlertRules?

    var sound: CatalogSound { SoundCatalog.sound(id: soundID) }
    var count: Int { times.count }
    var lastHeard: Date? { times.last }

    init(sound: CatalogSound) {
        soundID = sound.id
        mode = sound.defaultMode
    }

    /// "2 of 3 whistles", "4 rings", "Not heard yet".
    var countLine: String {
        if let target = mode.target {
            return "\(count) of \(target) \(sound.units(target))"
        }
        return count == 0 ? "Not heard yet" : "\(count) \(sound.units(count))"
    }

    mutating func resetSession() {
        times = []
        alarmDone = false
    }
}

/// Lets a tracker's id drive `.sheet(item:)`.
extension UUID: @retroactive Identifiable {
    public var id: UUID { self }
}
