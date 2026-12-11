import AVFoundation
import SwiftUI

nonisolated enum Voice: String, CaseIterable, Identifiable, Sendable {
    case uk, us

    var id: String { rawValue }
    var title: String { self == .uk ? "UK" : "US" }
    var language: String { self == .uk ? "en-GB" : "en-US" }
}

/// Offline pronunciation with the system's en-GB and en-US voices.
@MainActor
final class Speaker {
    static let shared = Speaker()

    /// Settings keys.
    static let voiceKey = "voice"
    static let rateKey = "speechRate"
    static let defaultRate = Double(AVSpeechUtteranceDefaultSpeechRate) * 0.9

    private let synthesizer = AVSpeechSynthesizer()

    var defaultVoice: Voice {
        Voice(rawValue: UserDefaults.standard.string(forKey: Self.voiceKey) ?? "") ?? .uk
    }

    func speak(_ text: String, voice: Voice? = nil) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? session.setActive(true)
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: (voice ?? defaultVoice).language)
        let rate = UserDefaults.standard.object(forKey: Self.rateKey) as? Double ?? Self.defaultRate
        utterance.rate = Float(min(max(rate, Double(AVSpeechUtteranceMinimumSpeechRate)),
                                   Double(AVSpeechUtteranceMaximumSpeechRate)))
        synthesizer.speak(utterance)
    }
}
