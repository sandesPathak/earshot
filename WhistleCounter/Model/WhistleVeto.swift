import Foundation

/// What to do with a whistle the detector heard.
enum WhistleVerdict: Equatable {
    case count(heardAt: Date)
    /// Not a cooker: the recognizer was sure it was something else, named in plain words.
    case ignore(heardAt: Date, because: String)
}

/// Holds each detector whistle for a moment and lets Apple's recognizer veto it.
///
/// The detector only knows "a steady loud tone for 0.9 s", which a crying baby, a smoke alarm
/// or a harmonica also make. The recognizer can't name a cooker whistle, but it is very sure
/// about those sounds (86–99% in TestSounds/real), so when it says one of them over the whistle,
/// the whistle isn't counted.
///
/// The detector confirms a whistle about 0.9 s after it starts, and the recognizer answers every
/// 0.75 s about the last 3 s. A whistle waits for the next two answers (at most `holdSeconds`):
/// the first one after it already covers the whistle's start.
///
/// It is deliberately cautious, since a missed whistle is worse than an extra one:
/// - Speech, music, singing and "whistling" never veto. Real cooker whistles come back as
///   whistling (up to 93%), and kitchens have talk, radio and TV going while the cooker whistles.
/// - Flute-, horn- and theremin-like labels never veto: a pure tone like a whistle can get them.
/// - Any sign of a cooker (the labels real and generated cooker whistles get) keeps the whistle.
struct WhistleVeto {
    /// Sure labels that mean "not a cooker", with how the activity log names them.
    static let notACooker: [String: String] = [
        "baby_crying": "baby crying", "crying_sobbing": "baby crying",
        "smoke_detector": "smoke alarm",
        "yodeling": "singing",
        // Reed and bowed instruments and organs hold notes like a whistle, but their rich sound
        // is easy for the recognizer to name.
        "harmonica": "harmonica", "accordion": "accordion", "bagpipes": "bagpipes",
        "saxophone": "saxophone", "clarinet": "clarinet", "oboe": "oboe",
        "violin_fiddle": "violin", "cello": "cello", "bowed_string_instrument": "violin",
        "organ": "organ", "hammond_organ": "organ", "electronic_organ": "organ",
    ]

    /// Labels heard with real and generated cooker whistles (TestSounds): steam hiss, the
    /// whistle itself, and the train-like screech of some cookers.
    static let cookerLike: Set<String> = [
        "whistling", "snake_hiss", "liquid_spraying", "train", "rail_transport", "railroad_car",
        "vehicle_skidding", "drill",
    ]

    var vetoConfidence = 0.6
    /// Cooker labels are weak (17–93% in the clips), so a low bar is enough to keep a whistle.
    var cookerConfidence = 0.3
    var holdSeconds = 1.5
    var answersToWaitFor = 2

    private struct Held {
        let heardAt: Date
        var answers = 0
    }

    private var held: [Held] = []
    private var lastAnswer: (confidences: [String: Double], at: Date)?

    /// When the oldest held whistle must be decided even without answers.
    var nextDeadline: Date? { held.first.map { $0.heardAt.addingTimeInterval(holdSeconds) } }

    /// Starts holding a whistle. A cooker sign in the answer just before it counts it at once.
    mutating func whistleHeard(at now: Date) -> [WhistleVerdict] {
        if let last = lastAnswer, now.timeIntervalSince(last.at) <= 1, soundsLikeACooker(last.confidences) {
            return [.count(heardAt: now)]
        }
        held.append(Held(heardAt: now))
        return []
    }

    /// A recognizer answer arrived: decides the held whistles it settles.
    mutating func answerArrived(_ confidences: [String: Double], at now: Date) -> [WhistleVerdict] {
        lastAnswer = (confidences, now)
        var verdicts = timeUp(at: now)
        let cooker = soundsLikeACooker(confidences)
        let other = cooker ? nil : surestOtherSound(in: confidences)
        var stillHeld: [Held] = []
        for var whistle in held {
            whistle.answers += 1
            if let other {
                verdicts.append(.ignore(heardAt: whistle.heardAt, because: other))
            } else if cooker || whistle.answers >= answersToWaitFor {
                verdicts.append(.count(heardAt: whistle.heardAt))
            } else {
                stillHeld.append(whistle)
            }
        }
        held = stillHeld
        return verdicts
    }

    /// Counts whistles held for `holdSeconds` (the recognizer is slow or restarting).
    mutating func timeUp(at now: Date) -> [WhistleVerdict] {
        // A little slack, so a timer firing right on the deadline settles it.
        let due = held.filter { now.timeIntervalSince($0.heardAt) >= holdSeconds - 0.01 }
        held.removeAll { now.timeIntervalSince($0.heardAt) >= holdSeconds - 0.01 }
        return due.map { .count(heardAt: $0.heardAt) }
    }

    mutating func reset() {
        held = []
        lastAnswer = nil
    }

    private func soundsLikeACooker(_ confidences: [String: Double]) -> Bool {
        Self.cookerLike.contains { (confidences[$0] ?? 0) >= cookerConfidence }
    }

    private func surestOtherSound(in confidences: [String: Double]) -> String? {
        Self.notACooker.keys.sorted()
            .compactMap { label in confidences[label].map { (label, $0) } }
            .filter { $0.1 >= vetoConfidence }
            .max { $0.1 < $1.1 }
            .flatMap { Self.notACooker[$0.0] }
    }
}
