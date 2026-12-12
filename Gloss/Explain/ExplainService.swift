import FoundationModels
import SwiftData
import SwiftUI
import UIKit

/// The model's answer for a phrase on its own.
@Generable
nonisolated struct PhraseMeaning: Equatable {
    @Guide(description: "What the whole phrase means, in one simple English sentence of at most 20 words.")
    var meaning: String
}

/// The model's answer for a phrase in a sentence.
@Generable
nonisolated struct SentenceMeaning: Equatable {
    @Guide(description: "What the phrase means in this sentence. One simple sentence, at most 22 words.")
    var inThisSentence: String
    @Guide(description: "The whole sentence said again in very easy English. Keep every fact. Add nothing.")
    var simpler: String
}

/// What "In a sentence" shows: the phrase's meaning there, and the sentence said more simply.
nonisolated struct SentenceAnswer: Equatable, Sendable {
    let inThisSentence: String
    let simpler: String
}

/// Whole-phrase meanings from Apple's on-device model (FoundationModels, iOS 26).
/// Nothing leaves the device. Every answer is checked (ExplainRules) and tried
/// once more if a check fails, then kept in SwiftData so the same lookup is
/// instant and works offline next time.
@Observable
final class ExplainService {
    enum Availability: Equatable {
        case checking, available
        case unavailable(String)
    }

    private(set) var availability: Availability = .checking
    var isAvailable: Bool { availability == .available }

    /// Sampling for every call. Greedy gives the same answer for the same input.
    static let samplingName = "greedy"
    private static var options: GenerationOptions { GenerationOptions(sampling: .greedy) }

    /// The model ships with the OS and FoundationModels has no version API, so
    /// the OS build stands in for the model version in the cache key, with the
    /// prompt version.
    let modelVersion = ProcessInfo.processInfo.operatingSystemVersionString + " " + ExplainRules.promptVersion

    /// Recent answers, newest first, for the test build's "Copy last answers".
    private(set) var log: [String] = []

    /// A session warmed up while the user types a phrase; the next call uses it.
    @ObservationIgnored private var warmSession: LanguageModelSession?
    private let launch = LaunchOptions.current

    init() {
        refreshAvailability()
    }

    // MARK: Availability

    /// Checked once at launch and again when the app comes back to the foreground.
    func refreshAvailability() {
        if launch.fmUnavailable {
            availability = .unavailable("off (-fmUnavailable)")
        } else if launch.fmMock {
            availability = .available
        } else {
            switch SystemLanguageModel.default.availability {
            case .available:
                availability = .available
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible:
                    availability = .unavailable("deviceNotEligible")
                case .appleIntelligenceNotEnabled:
                    availability = .unavailable("appleIntelligenceNotEnabled")
                case .modelNotReady:
                    availability = .unavailable("modelNotReady")
                @unknown default:
                    availability = .unavailable("\(reason)")
                }
            }
        }
        if !isAvailable { warmSession = nil }
    }

    var availabilityText: String {
        switch availability {
        case .checking: "checking"
        case .available: "available"
        case .unavailable(let reason): "unavailable: \(reason)"
        }
    }

    /// Loads the model while the user is still typing (the query got its first space).
    func prewarm() {
        guard isAvailable, !launch.fmMock, warmSession == nil else { return }
        let session = LanguageModelSession(instructions: ExplainRules.instructions)
        session.prewarm()
        warmSession = session
    }

    private func takeSession() -> LanguageModelSession {
        if let warm = warmSession {
            warmSession = nil
            return warm
        }
        return LanguageModelSession(instructions: ExplainRules.instructions)
    }

    // MARK: Phrase

    /// A saved answer for the phrase, if there is one (instant, offline).
    func cachedMeaning(_ phrase: String, in context: ModelContext) -> String? {
        guard !launch.fmMock else { return nil }
        let hit = cached(phrase: phrase, sentence: nil, in: context)?.meaning
        return hit?.isEmpty == false ? hit : nil
    }

    /// What the whole phrase means, in one sentence. Nil when the model is not
    /// available or fails; the caller then shows the fallback line.
    func phraseMeaning(_ phrase: String, help: PhraseHelp, in context: ModelContext) async -> String? {
        guard isAvailable else { return nil }
        if launch.fmMock { return ExplainRules.Mock.meaning }
        if let hit = cachedMeaning(phrase, in: context) { return hit }
        let prompt = ExplainRules.phrasePrompt(phrase: phrase, grounding: help.grounding)
        let start = ContinuousClock.now
        do {
            let run = try await generate(PhraseMeaning.self, prompt: prompt) { answer in
                ExplainRules.problems(in: answer.meaning, phrase: phrase, input: phrase, extraForms: help.forms)
            }
            let meaning = Self.tidy(run.shown.meaning)
            store(phrase: phrase, sentence: nil, in: context) { $0.meaning = meaning }
            record(phrase: phrase, sentence: nil, prompt: prompt, run: run, seconds: Self.seconds(since: start),
                   fields: { [("Meaning", $0.meaning)] })
            return meaning
        } catch {
            if !(error is CancellationError) { record(phrase: phrase, sentence: nil, error: error) }
            return nil
        }
    }

    // MARK: Sentence

    func cachedSentence(phrase: String, sentence: String, in context: ModelContext) -> SentenceAnswer? {
        guard !launch.fmMock, let hit = cached(phrase: phrase, sentence: sentence, in: context),
              !hit.inThisSentence.isEmpty else { return nil }
        return SentenceAnswer(inThisSentence: hit.inThisSentence, simpler: hit.simpler)
    }

    /// What the phrase means in the sentence, and the sentence said more simply.
    func sentenceMeaning(phrase: String, sentence: String, help: PhraseHelp,
                         in context: ModelContext) async -> SentenceAnswer? {
        guard isAvailable else { return nil }
        if launch.fmMock {
            return SentenceAnswer(inThisSentence: ExplainRules.Mock.inThisSentence, simpler: ExplainRules.Mock.simpler)
        }
        if let hit = cachedSentence(phrase: phrase, sentence: sentence, in: context) { return hit }
        let prompt = ExplainRules.sentencePrompt(phrase: phrase, sentence: sentence, grounding: help.grounding)
        let input = phrase + " " + sentence
        let start = ContinuousClock.now
        do {
            let run = try await generate(SentenceMeaning.self, prompt: prompt) { answer in
                ExplainRules.problems(in: answer.inThisSentence, phrase: phrase, input: input, extraForms: help.forms)
                    + ExplainRules.problems(in: answer.simpler, phrase: phrase, input: input, extraForms: help.forms)
            }
            let answer = SentenceAnswer(inThisSentence: Self.tidy(run.shown.inThisSentence),
                                        simpler: Self.tidy(run.shown.simpler))
            store(phrase: phrase, sentence: sentence, in: context) {
                $0.inThisSentence = answer.inThisSentence
                $0.simpler = answer.simpler
            }
            record(phrase: phrase, sentence: sentence, prompt: prompt, run: run, seconds: Self.seconds(since: start),
                   fields: { [("In this sentence", $0.inThisSentence), ("Said more simply", $0.simpler)] })
            return answer
        } catch {
            if !(error is CancellationError) { record(phrase: phrase, sentence: sentence, error: error) }
            return nil
        }
    }

    /// Search showed a dictionary definition instead of asking the model (for the tester log).
    func noteDictionary(phrase: String, definition: String) {
        let entry = ["Phrase: \(phrase)", "Source: dictionary (no model call)", "Meaning: \(definition)"]
        // Search runs again on every keystroke; log each phrase once in a row.
        guard log.first != entry.joined(separator: "\n") else { return }
        add(entry)
    }

    // MARK: Generation

    /// One answer, checked; if a check fails, one more try in the same session
    /// with the problems named. The second answer is used even if it still fails
    /// (the footnote says it can be wrong).
    private func generate<T: Generable & Sendable>(_ type: T.Type, prompt: String,
                                                   check: (T) -> [String]) async throws -> Generation<T> {
        let session = takeSession()
        let first = try await session.respond(to: prompt, generating: T.self, options: Self.options).content
        let firstProblems = check(first)
        guard !firstProblems.isEmpty else {
            return Generation(first: first, shown: first, firstProblems: [], finalProblems: [], tries: 1)
        }
        try Task.checkCancellation()
        let retry = ExplainRules.retryPrompt(problems: firstProblems)
        let second = try await session.respond(to: retry, generating: T.self, options: Self.options).content
        return Generation(first: first, shown: second, firstProblems: firstProblems,
                          finalProblems: check(second), tries: 2)
    }

    private static func tidy(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func seconds(since start: ContinuousClock.Instant) -> Double {
        let elapsed = ContinuousClock.now - start
        return Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
    }

    // MARK: Cache

    private func cached(phrase: String, sentence: String?, in context: ModelContext) -> CachedExplanation? {
        let key = ExplainRules.cacheKey(phrase: phrase, sentence: sentence, modelVersion: modelVersion)
        let descriptor = FetchDescriptor<CachedExplanation>(predicate: #Predicate { $0.key == key })
        return try? context.fetch(descriptor).first
    }

    private func store(phrase: String, sentence: String?, in context: ModelContext,
                       update: (CachedExplanation) -> Void) {
        let item: CachedExplanation
        if let existing = cached(phrase: phrase, sentence: sentence, in: context) {
            item = existing
        } else {
            item = CachedExplanation(key: ExplainRules.cacheKey(phrase: phrase, sentence: sentence,
                                                                modelVersion: modelVersion))
            context.insert(item)
        }
        update(item)
        item.created = .now
        try? context.save()
    }

    // MARK: Tester log

    /// The log as text, for the test build's "Copy last answers" (Settings › About).
    var copyText: String {
        let info = Bundle.main.infoDictionary
        let version = "\(info?["CFBundleShortVersionString"] as? String ?? "?") (\(info?["CFBundleVersion"] as? String ?? "?"))"
        let header = [
            "Gloss \(version), \(UIDevice.current.model), \(ProcessInfo.processInfo.operatingSystemVersionString)",
            "Apple Intelligence: \(availabilityText). Sampling: \(Self.samplingName).",
        ]
        let body = log.isEmpty ? ["No answers yet."] : log
        return (header + [""] + body).joined(separator: "\n")
    }

    private func record<T>(phrase: String, sentence: String?, prompt: String, run: Generation<T>, seconds: Double,
                           fields: (T) -> [(String, String)]) {
        var lines = ["Phrase: \(phrase)"]
        if let sentence { lines.append("Sentence: \(sentence)") }
        lines.append("Source: model, \(Self.samplingName), \(run.tries == 1 ? "1 try" : "2 tries"), "
            + String(format: "%.1f s", seconds))
        for (name, value) in fields(run.shown) { lines.append("\(name): \(value)") }
        if !run.firstProblems.isEmpty {
            lines.append("First answer failed the checks (\(run.firstProblems.joined(separator: "; "))):")
            for (name, value) in fields(run.first) { lines.append("  \(name): \(value)") }
        }
        if !run.finalProblems.isEmpty {
            lines.append("Shown anyway, still failing: \(run.finalProblems.joined(separator: "; "))")
        }
        lines.append("Prompt:\n\(prompt)")
        add(lines)
    }

    private func record(phrase: String, sentence: String?, error: Error) {
        var lines = ["Phrase: \(phrase)"]
        if let sentence { lines.append("Sentence: \(sentence)") }
        lines.append("Error (the app showed the fallback): \(String(describing: error).prefix(400))")
        add(lines)
    }

    private func add(_ lines: [String]) {
        log.insert(lines.joined(separator: "\n"), at: 0)
        if log.count > 20 { log.removeLast(log.count - 20) }
    }
}

/// One generation: the first answer, the one shown, and what the checks found.
private nonisolated struct Generation<T> {
    let first: T
    let shown: T
    let firstProblems: [String]
    let finalProblems: [String]
    let tries: Int
}
