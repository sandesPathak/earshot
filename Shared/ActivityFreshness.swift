import Foundation

/// How the lock screen card shows that Earshot is alive. Each update while listening
/// carries a stale date; if the app dies or hangs, updates stop and iOS marks the card
/// stale, which shows "Not updating" instead of a card that looks fine but isn't.
extension ListenActivityAttributes.ContentState {
    /// Updates arrive every few seconds while listening, so 90 s without one means trouble.
    static let staleAfterSeconds: TimeInterval = 90

    /// Only a live listening card goes stale: a waiting or summary card isn't updated
    /// on purpose and must keep showing.
    func staleDate(now: Date = Date()) -> Date? {
        guard waitingUntil == nil, summary == nil else { return nil }
        return now.addingTimeInterval(Self.staleAfterSeconds)
    }

    /// "Checked 12:03 AM", or nil before anything was checked.
    func checkedLine(timeZone: TimeZone = .current, locale: Locale = .current) -> String? {
        checkedTime(timeZone: timeZone, locale: locale).map { "Checked \($0)" }
    }

    /// "12:03 AM", the time in `checkedLine`.
    func checkedTime(timeZone: TimeZone = .current, locale: Locale = .current) -> String? {
        guard let checkedAt else { return nil }
        var style = Date.FormatStyle(date: .omitted, time: .shortened)
        style.timeZone = timeZone
        style.locale = locale
        return checkedAt.formatted(style)
    }
}
