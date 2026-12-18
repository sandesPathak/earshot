import Foundation

/// What the cooker says aloud, in each language: "Two whistles. Two more to go."
/// Numbers up to ten are written as words so every voice says them naturally.
enum CookerPhrases {
    /// Said after each whistle is counted.
    static func count(_ count: Int, target: Int, lowFlameMinutes: Int, in language: CookerLanguage) -> String {
        let remaining = target - count
        switch language {
        case .english: return english(count, remaining: remaining, minutes: lowFlameMinutes)
        case .hindi: return hindi(count, remaining: remaining, minutes: lowFlameMinutes)
        case .nepali: return nepali(count, remaining: remaining, minutes: lowFlameMinutes)
        }
    }

    /// Said when the low-flame timer ends.
    static func timerDone(in language: CookerLanguage) -> String {
        switch language {
        case .english: "Timer done. Turn off the stove."
        case .hindi: "टाइमर पूरा हुआ। गैस बंद कर दीजिए।"
        case .nepali: "टाइमर सकियो। चुलो बन्द गर्नुहोस्।"
        }
    }

    /// A short sample for the "Try the voice" button.
    static func sample(in language: CookerLanguage) -> String {
        count(2, target: 4, lowFlameMinutes: 0, in: language)
    }

    // MARK: English

    private static func english(_ count: Int, remaining: Int, minutes: Int) -> String {
        let number = word(count, englishWords).capitalizedFirst
        let heard = "\(number) \(count == 1 ? "whistle" : "whistles")."
        if remaining > 0 { return "\(heard) \(word(remaining, englishWords).capitalizedFirst) more to go." }
        if remaining < 0 { return "\(heard) It's still whistling. Check the stove." }
        if minutes > 0 { return "\(heard) That's the last one. Lower the flame for \(minutes) minutes." }
        return "\(heard) That's the last one. Turn off the stove."
    }

    private static let englishWords = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"]

    // MARK: Hindi

    private static func hindi(_ count: Int, remaining: Int, minutes: Int) -> String {
        let number = word(count, hindiWords)
        let heard = count == 1 ? "\(number) सीटी हो गई।" : "\(number) सीटियाँ हो गईं।"
        if remaining > 0 { return "\(heard) \(word(remaining, hindiWords)) और बाकी।" }
        if remaining < 0 { return "\(heard) अभी भी सीटी बज रही है। गैस देखिए।" }
        if minutes > 0 { return "\(heard) यह आखिरी सीटी है। आँच धीमी करके \(minutes) मिनट पकाइए।" }
        return "\(heard) यह आखिरी सीटी है। गैस बंद कर दीजिए।"
    }

    private static let hindiWords = ["एक", "दो", "तीन", "चार", "पाँच", "छह", "सात", "आठ", "नौ", "दस"]

    // MARK: Nepali

    private static func nepali(_ count: Int, remaining: Int, minutes: Int) -> String {
        let heard = "\(word(count, nepaliWords)) सिटी लाग्यो।"
        if remaining > 0 { return "\(heard) अझै \(word(remaining, nepaliWords)) वटा बाँकी छ।" }
        if remaining < 0 { return "\(heard) अझै सिटी लागिरहेको छ। चुलो हेर्नुहोस्।" }
        if minutes > 0 { return "\(heard) यो अन्तिम सिटी हो। आगो कम गरेर \(minutes) मिनेट पकाउनुहोस्।" }
        return "\(heard) यो अन्तिम सिटी हो। चुलो बन्द गर्नुहोस्।"
    }

    private static let nepaliWords = ["एक", "दुई", "तीन", "चार", "पाँच", "छ", "सात", "आठ", "नौ", "दस"]

    /// The word for 1...10; digits beyond, which every voice reads in its own language.
    private static func word(_ number: Int, _ words: [String]) -> String {
        (1...words.count).contains(number) ? words[number - 1] : "\(number)"
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
