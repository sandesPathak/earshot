import Foundation

/// A sound people can track, mapped onto labels from Apple's on-device classifier.
/// The cooker whistle is special: it uses the app's own whistle detector, which counts precisely.
struct CatalogSound: Identifiable, Hashable {
    let id: String
    let name: String
    let unit: (one: String, many: String)
    let symbol: String
    let tint: UInt32
    let labels: [String]
    let group: String
    let defaultMode: AlertMode
    /// Worth offering as a suggestion when heard. Talking and coughing happen all day, so they aren't.
    var suggestable = true

    var usesWhistleDetector: Bool { id == SoundCatalog.cookerWhistleID }

    func units(_ count: Int) -> String { count == 1 ? unit.one : unit.many }

    static func == (a: CatalogSound, b: CatalogSound) -> Bool { a.id == b.id }
    func hash(into hasher: inout Hasher) { hasher.combine(id) }
}

enum SoundCatalog {
    static let cookerWhistleID = "cooker_whistle"

    static let groups = ["Kitchen", "Home", "People", "Pets", "Outside", "Safety"]

    private enum Tint {
        // Apple system colours, kept clear of pink and purple: orange, blue, teal, green, red,
        // slate for the street and indigo for everything else.
        static let kitchen: UInt32 = 0xFF9500, home: UInt32 = 0x007AFF, people: UInt32 = 0x30B0C7
        static let pets: UInt32 = 0x34C759, safety: UInt32 = 0xFF3B30, other: UInt32 = 0x5E5CE6
        static let outside: UInt32 = 0x64748B
    }

    static let featured: [CatalogSound] = [
        .init(id: cookerWhistleID, name: "Cooker whistle", unit: ("whistle", "whistles"), symbol: "cooktop.fill",
              tint: Tint.kitchen, labels: [], group: "Kitchen", defaultMode: .alarmAt(3)),
        .init(id: "microwave", name: "Microwave", unit: ("beep", "beeps"), symbol: "microwave.fill",
              tint: Tint.kitchen, labels: ["microwave_oven", "beep"], group: "Kitchen", defaultMode: .everyTime),
        .init(id: "kettle", name: "Kettle whistling", unit: ("time", "times"), symbol: "cup.and.saucer.fill",
              tint: Tint.kitchen, labels: ["whistling"], group: "Kitchen", defaultMode: .everyTime),
        .init(id: "boiling", name: "Boiling over", unit: ("time", "times"), symbol: "humidity.fill",
              tint: Tint.kitchen, labels: ["boiling", "liquid_sloshing"], group: "Kitchen", defaultMode: .everyTime),
        .init(id: "mixer", name: "Mixer running", unit: ("time", "times"), symbol: "tornado",
              tint: Tint.kitchen, labels: ["blender"], group: "Kitchen", defaultMode: .silent),

        .init(id: "doorbell", name: "Doorbell", unit: ("ring", "rings"), symbol: "bell.fill",
              tint: Tint.home, labels: ["door_bell", "tuning_fork"], group: "Home", defaultMode: .everyTime),
        .init(id: "door", name: "Door", unit: ("time", "times"), symbol: "door.left.hand.open",
              tint: Tint.home, labels: ["door", "door_slam", "door_sliding"], group: "Home", defaultMode: .silent),
        .init(id: "knock", name: "Knocking", unit: ("knock", "knocks"), symbol: "door.left.hand.closed",
              tint: Tint.home, labels: ["knock"], group: "Home", defaultMode: .everyTime),
        .init(id: "phone", name: "Phone ringing", unit: ("ring", "rings"), symbol: "phone.fill",
              tint: Tint.home, labels: ["telephone", "telephone_bell_ringing", "ringtone"], group: "Home",
              defaultMode: .everyTime),
        .init(id: "alarm_clock", name: "Alarm clock", unit: ("time", "times"), symbol: "alarm.fill",
              tint: Tint.home, labels: ["alarm_clock"], group: "Home", defaultMode: .everyTime),
        .init(id: "tap", name: "Tap left running", unit: ("time", "times"), symbol: "drop.fill",
              tint: Tint.home, labels: ["water_tap_faucet", "sink_filling_washing", "bathtub_filling_washing"],
              group: "Home", defaultMode: .everyTime),

        .init(id: "baby", name: "Baby crying", unit: ("time", "times"), symbol: "figure.child",
              tint: Tint.people, labels: ["baby_crying", "crying_sobbing"], group: "People", defaultMode: .everyTime),
        .init(id: "shouting", name: "Shouting", unit: ("time", "times"), symbol: "exclamationmark.bubble.fill",
              tint: Tint.people, labels: ["shout", "yell", "screaming", "children_shouting"], group: "People",
              defaultMode: .everyTime),
        .init(id: "snoring", name: "Snoring", unit: ("time", "times"), symbol: "bed.double.fill",
              tint: Tint.people, labels: ["snoring"], group: "People", defaultMode: .silent),
        .init(id: "cough", name: "Coughing", unit: ("cough", "coughs"), symbol: "lungs.fill",
              tint: Tint.people, labels: ["cough"], group: "People", defaultMode: .silent, suggestable: false),
        .init(id: "talking", name: "Someone talking", unit: ("time", "times"), symbol: "bubble.left.and.bubble.right.fill",
              tint: Tint.people, labels: ["speech"], group: "People", defaultMode: .silent, suggestable: false),

        .init(id: "dog", name: "Dog barking", unit: ("bark", "barks"), symbol: "dog.fill",
              tint: Tint.pets, labels: ["dog_bark", "dog_bow_wow", "dog", "dog_howl", "dog_whimper"], group: "Pets",
              defaultMode: .everyTime),
        .init(id: "cat", name: "Cat meowing", unit: ("meow", "meows"), symbol: "cat.fill",
              tint: Tint.pets, labels: ["cat_meow", "cat"], group: "Pets", defaultMode: .everyTime),

        .init(id: "smoke", name: "Smoke alarm", unit: ("time", "times"), symbol: "smoke.fill",
              tint: Tint.safety, labels: ["smoke_detector"], group: "Safety", defaultMode: .alarmAt(1)),
        .init(id: "glass", name: "Glass breaking", unit: ("time", "times"), symbol: "wineglass.fill",
              tint: Tint.safety, labels: ["glass_breaking"], group: "Safety", defaultMode: .everyTime),
        .init(id: "siren", name: "Siren outside", unit: ("time", "times"), symbol: "light.beacon.max.fill",
              tint: Tint.safety, labels: ["siren", "police_siren", "ambulance_siren", "fire_engine_siren",
                                          "emergency_vehicle", "civil_defense_siren"],
              group: "Safety", defaultMode: .everyTime),

        .init(id: "car_engine", name: "Car engine", unit: ("time", "times"), symbol: "car.fill",
              tint: Tint.outside, labels: ["engine", "engine_idling", "engine_starting", "engine_accelerating_revving",
                                           "engine_knocking", "race_car"],
              group: "Outside", defaultMode: .everyTime),
        .init(id: "traffic", name: "Traffic passing", unit: ("time", "times"), symbol: "car.2.fill",
              tint: Tint.outside, labels: ["car_passing_by", "traffic_noise", "vehicle_skidding"],
              group: "Outside", defaultMode: .silent),
        .init(id: "motorbike", name: "Motorbike", unit: ("time", "times"), symbol: "motorcycle",
              tint: Tint.outside, labels: ["motorcycle"], group: "Outside", defaultMode: .everyTime),
        .init(id: "truck", name: "Truck or bus", unit: ("time", "times"), symbol: "bus.fill",
              tint: Tint.outside, labels: ["truck", "bus", "reverse_beeps"], group: "Outside", defaultMode: .everyTime),
        .init(id: "car_horn", name: "Car horn", unit: ("honk", "honks"), symbol: "horn.fill",
              tint: Tint.outside, labels: ["car_horn", "air_horn"], group: "Outside", defaultMode: .silent),
        .init(id: "train", name: "Train", unit: ("time", "times"), symbol: "tram.fill",
              tint: Tint.outside, labels: ["train", "railroad_car", "train_horn", "train_wheels_squealing", "train_whistle"],
              group: "Outside", defaultMode: .silent),
        .init(id: "aircraft", name: "Plane or helicopter", unit: ("time", "times"), symbol: "airplane",
              tint: Tint.outside, labels: ["aircraft", "airplane", "helicopter"], group: "Outside", defaultMode: .silent),
    ]

    private static let byID = Dictionary(uniqueKeysWithValues: featured.map { ($0.id, $0) })

    /// Nicer names and symbols for everyday sounds outside the catalog.
    private static let friendly: [String: (name: String, symbol: String)] = [
        "music": ("Music", "music.note"), "singing": ("Singing", "music.mic"),
        "laughter": ("Laughter", "face.smiling"), "clapping": ("Clapping", "hands.clap.fill"),
        "dishes_pots_pans": ("Dishes and pans", "fork.knife"), "cutlery_silverware": ("Cutlery", "fork.knife"),
        "chopping_food": ("Chopping", "fork.knife"), "frying_food": ("Frying", "frying.pan.fill"),
        "water": ("Water", "drop.fill"), "typing": ("Typing", "keyboard"),
        "typing_computer_keyboard": ("Typing", "keyboard"), "vacuum_cleaner": ("Vacuum cleaner", "fanblades.fill"),
        "mechanical_fan": ("Fan", "fanblades.fill"), "air_conditioner": ("Air conditioner", "air.conditioner.horizontal.fill"),
        "rain": ("Rain", "cloud.rain.fill"), "thunder": ("Thunder", "cloud.bolt.fill"), "bird": ("Birds", "bird.fill"),
        "footsteps": ("Footsteps", "figure.walk"),
        "person_walking": ("Footsteps", "figure.walk"), "beep": ("Beeping", "waveform"),
        "guitar": ("Guitar", "guitars.fill"), "acoustic_guitar": ("Guitar", "guitars.fill"),
        "piano": ("Piano", "pianokeys"), "keyboard_musical": ("Keyboard", "pianokeys"),
        "drum": ("Drums", "music.quarternote.3"), "tabla": ("Tabla", "music.quarternote.3"),
        "television": ("TV", "tv.fill"), "whistling": ("Whistling", "wind"),
    ]

    /// Any classifier label can be tracked, not only the featured ones.
    static func sound(id: String) -> CatalogSound {
        if let sound = byID[id] { return sound }
        if id.hasPrefix(TaughtSound.idPrefix) { return TaughtSoundStore.shared.catalogSound(id: id) }
        let label = id.replacingOccurrences(of: "label:", with: "")
        let plain = label.replacingOccurrences(of: "_", with: " ")
        let name = friendly[label]?.name ?? plain.prefix(1).uppercased() + plain.dropFirst()
        return CatalogSound(id: id, name: name, unit: ("time", "times"),
                            symbol: friendly[label]?.symbol ?? "waveform", tint: Tint.other, labels: [label], group: "Other",
                            defaultMode: .everyTime, suggestable: false)
    }

    static func customID(for label: String) -> String { "label:\(label)" }

    /// A classifier label as words: "engine_idling" → "Engine idling".
    static func labelName(_ label: String) -> String {
        if let name = friendly[label]?.name { return name }
        let plain = label.replacingOccurrences(of: "_", with: " ")
        return plain.prefix(1).uppercased() + plain.dropFirst()
    }

    /// Music and voices: the recognizer often mistakes these for animals or doors, and the
    /// speaker hint applies to them.
    static let musicAndVoiceLabels: Set<String> = [
        "music", "speech", "singing", "choir_singing", "rapping", "humming", "whistling", "guitar",
        "acoustic_guitar", "electric_guitar", "bass_guitar", "guitar_strum", "piano", "electric_piano",
        "keyboard_musical", "violin_fiddle", "flute", "drum", "drum_kit", "tabla", "sitar", "ukulele",
        "harmonica", "saxophone", "trumpet", "cello", "synthesizer", "orchestra", "laughter",
        "television", "radio",
    ]

    /// The friendliest catalog sound for a classifier label, used by the "hearing now" chips.
    static func sound(forLabel label: String) -> CatalogSound {
        featured.first { $0.labels.contains(label) } ?? sound(id: customID(for: label))
    }

    /// Broad labels the recognizer reports alongside a more specific one: "door" fires with
    /// nearly every doorbell ring and knock, which added a wrong "Door" row to each ring, and
    /// "bell" with chime doorbells (heard as tuning_fork), which added a "Bell" row.
    private static let specificLabels: [String: [String]] = [
        "door": ["door_bell", "knock"], "bell": ["door_bell", "tuning_fork"],
    ]

    /// Like `sound(forLabel:)`, but a broad label goes to the specific sound heard with it in the
    /// same result, when the recognizer is at least 50% sure of that one.
    static func sound(forLabel label: String, in confidences: [String: Double]) -> CatalogSound {
        let specific = specificLabels[label]?.first { (confidences[$0] ?? 0) >= 0.5 }
        return sound(forLabel: specific ?? label)
    }
}
