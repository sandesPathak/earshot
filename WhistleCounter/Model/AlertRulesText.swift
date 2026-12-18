import Foundation

/// Plain-language text for alert rules, shared by the sheet and the tests.
extension AlertRules {
    /// Choices offered for "Must last at least".
    static let durationChoices: [TimeInterval] = [0, 5, 10, 30, 60, 120]
    /// Choices offered for "Time between alerts".
    static let cooldownChoices: [TimeInterval] = [0, 60, 300, 900, 1800, 3600]

    /// "30 seconds", "1 minute", "15 minutes", "1 hour".
    static func spoken(_ seconds: TimeInterval) -> String {
        let whole = Int(seconds)
        if whole < 60 { return whole == 1 ? "1 second" : "\(whole) seconds" }
        if whole < 3600 {
            let minutes = whole / 60
            return minutes == 1 ? "1 minute" : "\(minutes) minutes"
        }
        let hours = whole / 3600
        return hours == 1 ? "1 hour" : "\(hours) hours"
    }

    /// What the rules mean for this tracker, in a sentence or three, for the section footer.
    func explanation(for tracker: Tracker, timeZone: TimeZone = .current, locale: Locale = .current) -> String {
        let sound = tracker.sound
        var parts: [String] = []
        if !sound.usesWhistleDetector {
            if minSeconds > 0 { parts.append("Counts after \(Self.spoken(minSeconds)) of \(sound.name.lowercased()).") }
            switch sensitivity {
            case .low: parts.append("Only clear sounds count.")
            case .normal: break
            case .high: parts.append("Fainter sounds count too, with more mistakes.")
            }
        }
        if cooldownSeconds > 0 { parts.append("At most one alert every \(Self.spoken(cooldownSeconds)).") }
        if let quietHours {
            parts.append("From \(quietHours.startText(timeZone, locale)) to \(quietHours.endText(timeZone, locale)) "
                         + "it's counted without sound or notification.")
            if tracker.mode.target != nil {
                parts.append(quietHours.silenceAlarms ? "The alarm is silenced too." : "The alarm still rings.")
            }
        }
        if parts.isEmpty {
            return sound.usesWhistleDetector
                ? "Every whistle counts and alerts. Whistle detection below sets how loud and long a whistle must be."
                : "Every time it's heard, it counts and alerts."
        }
        return parts.joined(separator: " ")
    }
}

extension QuietHours {
    func startText(_ timeZone: TimeZone = .current, _ locale: Locale = .current) -> String {
        Self.text(startMinute, timeZone, locale)
    }

    func endText(_ timeZone: TimeZone = .current, _ locale: Locale = .current) -> String {
        Self.text(endMinute, timeZone, locale)
    }

    /// A minute of the day as a clock time, "10:00 PM".
    static func text(_ minute: Int, _ timeZone: TimeZone, _ locale: Locale) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let date = calendar.date(bySettingHour: minute / 60, minute: minute % 60, second: 0, of: Date())!
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = timeZone
        style.locale = locale
        return date.formatted(style)
    }
}
