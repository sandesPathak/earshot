import Foundation

/// Sounds the recognizer reports by mistake while another sound is going on, found on the real
/// recordings in TestSounds/real: a crying baby also comes back as a cat (cat_meow 93% against
/// baby_crying 81%), and a microwave's beeps as a truck reversing (reverse_beeps 96%).
///
/// The mistaken sound is dropped while the real one is heard, and for `memory` seconds after:
/// the recognizer keeps calling the end of a cry a cat after it stops calling it a baby.
struct LabelConfusions {
    /// Sound heard → sounds it gets mistaken for.
    static let rules: [String: Set<String>] = ["baby": ["cat"], "microwave": ["truck"]]

    var memory: TimeInterval = 6
    private var lastHeard: [String: Date] = [:]

    /// Removes from `passed` (sound ID → its labels) the sounds that are likely a mix-up.
    mutating func filter(_ passed: inout [String: [String: Double]], at now: Date) {
        for (sound, mistakenFor) in Self.rules {
            if passed[sound] != nil { lastHeard[sound] = now }
            guard let heard = lastHeard[sound], now.timeIntervalSince(heard) <= memory else { continue }
            for mistaken in mistakenFor { passed[mistaken] = nil }
        }
    }

    mutating func reset() {
        lastHeard = [:]
    }
}

/// An idling car or passing traffic often comes back split between several vehicle labels, none
/// of them sure (bus 48%, traffic noise 46%, engine revving 34%). Together they are.
enum VehicleSum {
    static let engineLabels: Set<String> = [
        "engine", "engine_idling", "engine_starting", "engine_accelerating_revving", "engine_knocking",
    ]
    /// Race car and skidding are left out: a cooker's screech gets them (up to 45%).
    static let vehicleLabels = engineLabels.union(["traffic_noise", "car_passing_by", "truck", "bus", "motorcycle"])
    static let vehicleSounds: Set<String> = ["car_engine", "traffic", "truck", "motorbike"]
    /// Labels under this are noise and not added.
    static let labelFloor = 0.1

    /// The vehicle sound to list from this result, when no vehicle label passed on its own but
    /// together they reach `threshold`: "car_engine" if an engine label is among them, else
    /// "traffic". Returns the labels that made it up.
    static func sound(in confidences: [String: Double], passed: Set<String>,
                      threshold: Double) -> (soundID: String, labels: [String: Double])? {
        guard passed.isDisjoint(with: vehicleSounds) else { return nil }
        let labels = confidences.filter { vehicleLabels.contains($0.key) && $0.value >= labelFloor }
        guard labels.values.reduce(0, +) >= threshold else { return nil }
        let soundID = labels.keys.contains(where: engineLabels.contains) ? "car_engine" : "traffic"
        return (soundID, labels)
    }
}
