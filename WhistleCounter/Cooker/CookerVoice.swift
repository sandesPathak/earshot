import AVFoundation

/// Keeps the app's own speech from being counted as a whistle. Speech sits mostly below the
/// 1.5 kHz whistle band, so this is a second line of defence: a whistle confirmed while the
/// phone is talking (or just after) is held, and only counted if it's still sounding once
/// the speech has finished.
struct SpeechGuard: Equatable {
    /// Echo and the detector's own smoothing settle within this long after speech ends.
    static let settleSeconds: TimeInterval = 0.6

    private(set) var isSpeaking = false
    private(set) var finishedAt: Date?

    mutating func began() { isSpeaking = true }

    mutating func finished(at now: Date) {
        isSpeaking = false
        finishedAt = now
    }

    /// True when a whistle heard now can't have come from the phone's own voice.
    func isQuiet(at now: Date) -> Bool {
        guard !isSpeaking else { return false }
        guard let finishedAt else { return true }
        return now.timeIntervalSince(finishedAt) >= Self.settleSeconds
    }
}

/// Speaks cooker counts through the app's own audio session, so the microphone keeps running.
/// The session is .playAndRecord, which plays even with the silent switch on; that's why
/// spoken counts are off until the user turns them on.
@MainActor
final class CookerVoice: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var speechGuard = SpeechGuard()
    private let synthesizer = AVSpeechSynthesizer()

    override init() {
        super.init()
        // Don't let speech take over the audio session: the mic has to stay on.
        synthesizer.usesApplicationAudioSession = true
        synthesizer.delegate = self
    }

    /// Speaks in `language`, or in English when the phone has no voice for it.
    func speak(_ phrase: (CookerLanguage) -> String, in language: CookerLanguage) {
        let spoken = language.effective(installed: Self.installedLanguageCodes())
        let utterance = AVSpeechUtterance(string: phrase(spoken))
        utterance.voice = Self.voice(for: spoken)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.95
        // Marked now, not in didStart, so a whistle confirmed in between is still held.
        speechGuard.began()
        synthesizer.speak(utterance)
    }

    func isQuiet(at now: Date) -> Bool { speechGuard.isQuiet(at: now) }

    static func installedLanguageCodes() -> Set<String> {
        Set(AVSpeechSynthesisVoice.speechVoices().map(\.language))
    }

    /// Installed voices for a language, for the settings screen.
    static func voices(for language: CookerLanguage) -> [AVSpeechSynthesisVoice] {
        AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(language.rawValue) }
    }

    private static func voice(for language: CookerLanguage) -> AVSpeechSynthesisVoice? {
        for code in language.voiceCodes {
            if let voice = AVSpeechSynthesisVoice(language: code) { return voice }
        }
        return voices(for: language).first
    }

    // MARK: AVSpeechSynthesizerDelegate

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceEnded() }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in self.utteranceEnded() }
    }

    /// Another queued phrase keeps the guard up.
    private func utteranceEnded() {
        guard !synthesizer.isSpeaking else { return }
        speechGuard.finished(at: Date())
    }
}
