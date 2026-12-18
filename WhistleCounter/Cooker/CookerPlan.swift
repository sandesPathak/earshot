import Foundation

/// A dish with how many whistles it usually needs and an optional low-flame timer after them.
/// The counts are starting points from common Indian home cooking; every one is editable.
struct CookerPreset: Codable, Hashable, Identifiable {
    enum Dish: String, Codable, CaseIterable {
        case rice, dal, rajmaChole, potatoes, mutton, custom
    }

    var dish: Dish
    var whistles: Int
    /// Minutes on low flame after the last whistle; 0 means no timer.
    var lowFlameMinutes: Int

    var id: Dish { dish }

    var name: String {
        switch dish {
        case .rice: "Rice"
        case .dal: "Dal"
        case .rajmaChole: "Rajma or chole"
        case .potatoes: "Potatoes"
        case .mutton: "Mutton"
        case .custom: "Custom"
        }
    }

    /// The usual range, shown as a hint beside the editable count.
    var usualLine: String {
        switch dish {
        case .rice: "Usually 2–3 whistles"
        case .dal: "Toor or moong, usually 3–4 whistles"
        case .rajmaChole: "Soaked, usually 5–6 whistles, then 10 min on low flame"
        case .potatoes: "Usually 3 whistles"
        case .mutton: "Usually 6–8 whistles, then 15 min on low flame"
        case .custom: "Your own count and timer"
        }
    }

    static func standard(_ dish: Dish) -> CookerPreset {
        switch dish {
        case .rice: CookerPreset(dish: dish, whistles: 3, lowFlameMinutes: 0)
        case .dal: CookerPreset(dish: dish, whistles: 4, lowFlameMinutes: 0)
        case .rajmaChole: CookerPreset(dish: dish, whistles: 6, lowFlameMinutes: 10)
        case .potatoes: CookerPreset(dish: dish, whistles: 3, lowFlameMinutes: 0)
        case .mutton: CookerPreset(dish: dish, whistles: 7, lowFlameMinutes: 15)
        case .custom: CookerPreset(dish: dish, whistles: 3, lowFlameMinutes: 0)
        }
    }

    static let whistleRange = 1...30
    static let minuteRange = 0...90
}

/// Spoken-count languages. Voices are looked up on the phone; without one, English is used.
enum CookerLanguage: String, Codable, CaseIterable, Identifiable {
    case english = "en", hindi = "hi", nepali = "ne"

    var id: String { rawValue }

    var name: String {
        switch self {
        case .english: "English"
        case .hindi: "Hindi (हिन्दी)"
        case .nepali: "Nepali (नेपाली)"
        }
    }

    /// Voice language codes to try, best first.
    var voiceCodes: [String] {
        switch self {
        case .english: ["en-IN", "en-GB", "en-US"]
        case .hindi: ["hi-IN"]
        case .nepali: ["ne-NP", "ne-IN"]
        }
    }

    /// The language actually spoken: this one if a voice for it is installed, else English.
    func effective(installed: Set<String>) -> CookerLanguage {
        let hasVoice = installed.contains { code in code.hasPrefix(rawValue) }
        return hasVoice ? self : .english
    }
}

/// Cooker mode settings, kept apart from `Tracker` so the tracker's saved format never changes.
/// The whistle target itself stays on the cooker tracker (`AlertMode.alarmAt`).
struct CookerPlan: Codable, Equatable {
    /// Every dish with the user's own edits.
    var presets: [CookerPreset] = CookerPreset.Dish.allCases.map(CookerPreset.standard)
    /// The dish being cooked; nil when none has been picked.
    var dish: CookerPreset.Dish?
    /// Low-flame minutes after the last whistle; 0 means no timer.
    var lowFlameMinutes = 0
    var firstWhistleAlert = true
    /// Warn when no whistle has come this many minutes after listening starts; 0 turns it off.
    var noWhistleMinutes = 15
    /// Ring again if it whistles after the alarm was stopped: the stove may still be on.
    var ringAgain = true
    /// Off by default: spoken counts play even on silent, so they're opt-in.
    var speakCounts = false
    var language = CookerLanguage.english
    /// iOS 26 and later: also ring through the system alarm, which sounds through silent mode and Focus.
    var useSystemAlarm = true

    init() {}

    func preset(_ dish: CookerPreset.Dish) -> CookerPreset {
        presets.first { $0.dish == dish } ?? .standard(dish)
    }

    var currentPreset: CookerPreset? { dish.map(preset) }

    /// Picks a dish and takes its timer. Returns the whistle count to set as the tracker's target.
    @discardableResult
    mutating func choose(_ dish: CookerPreset.Dish) -> Int {
        let chosen = preset(dish)
        self.dish = dish
        lowFlameMinutes = chosen.lowFlameMinutes
        return chosen.whistles
    }

    /// Saves an edited count or timer for a dish. Returns the new target when it's the dish
    /// being cooked (so the tracker follows), else nil.
    @discardableResult
    mutating func edit(_ dish: CookerPreset.Dish, whistles: Int? = nil, lowFlameMinutes minutes: Int? = nil) -> Int? {
        var edited = preset(dish)
        if let whistles { edited.whistles = clamp(whistles, CookerPreset.whistleRange) }
        if let minutes { edited.lowFlameMinutes = clamp(minutes, CookerPreset.minuteRange) }
        if let index = presets.firstIndex(where: { $0.dish == dish }) {
            presets[index] = edited
        } else {
            presets.append(edited)
        }
        guard self.dish == dish else { return nil }
        lowFlameMinutes = edited.lowFlameMinutes
        return edited.whistles
    }

    /// "Dal", or "Cooker" when no dish is picked.
    var title: String { currentPreset?.name ?? "Cooker" }

    // Saved data must always load: every field falls back to its default.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = CookerPlan()
        let saved = try container.decodeIfPresent([CookerPreset].self, forKey: .presets) ?? []
        presets = defaults.presets.map { standard in saved.first { $0.dish == standard.dish } ?? standard }
        dish = try? container.decodeIfPresent(CookerPreset.Dish.self, forKey: .dish)
        lowFlameMinutes = try container.decodeIfPresent(Int.self, forKey: .lowFlameMinutes) ?? defaults.lowFlameMinutes
        firstWhistleAlert = try container.decodeIfPresent(Bool.self, forKey: .firstWhistleAlert) ?? defaults.firstWhistleAlert
        noWhistleMinutes = try container.decodeIfPresent(Int.self, forKey: .noWhistleMinutes) ?? defaults.noWhistleMinutes
        ringAgain = try container.decodeIfPresent(Bool.self, forKey: .ringAgain) ?? defaults.ringAgain
        speakCounts = try container.decodeIfPresent(Bool.self, forKey: .speakCounts) ?? defaults.speakCounts
        language = (try? container.decodeIfPresent(CookerLanguage.self, forKey: .language)) ?? defaults.language
        useSystemAlarm = try container.decodeIfPresent(Bool.self, forKey: .useSystemAlarm) ?? defaults.useSystemAlarm
    }
}

/// The plan survives restarts under its own key, separate from the trackers.
enum CookerPlanStore {
    static let key = "cookerPlan.v1"

    static func load(from defaults: UserDefaults = .standard) -> CookerPlan {
        guard let data = defaults.data(forKey: key),
              let plan = try? JSONDecoder().decode(CookerPlan.self, from: data) else { return CookerPlan() }
        return plan
    }

    static func save(_ plan: CookerPlan, to defaults: UserDefaults = .standard) {
        defaults.set(try? JSONEncoder().encode(plan), forKey: key)
    }
}

private func clamp(_ value: Int, _ range: ClosedRange<Int>) -> Int {
    min(max(value, range.lowerBound), range.upperBound)
}
