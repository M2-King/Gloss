#if EXPLAIN_SPIKE
import FoundationModels
import SwiftUI

// SPIKE, not a feature: "Explain in context" with Apple's on-device model
// (FoundationModels, iOS 26). It runs on the device, so Gloss stays offline and
// free. Hidden: long-press "Version" in Settings › About & licences (or launch a
// DEBUG build with `-screen explain`). Compiled only with the EXPLAIN_SPIKE flag
// (project.yml); remove the flag and this folder once the real UI is decided.

/// What the model must return: two short fields in simple English.
@Generable
nonisolated struct ContextExplanation: Equatable {
    @Guide(description: "What the phrase means in this sentence. Simple English (A2-B1 words only), at most 25 words.")
    var meaning: String
    @Guide(description: "The whole sentence said again in simpler English (A2-B1 words only), at most 25 words.")
    var simpler: String
}

struct ExplainSpikeView: View {
    static let phrase = "occasional showers"
    static let sentence = "Expect occasional showers this afternoon."

    @Environment(\.dictionary) private var dictionary
    @State private var availability = "checking…"
    @State private var isAvailable = false
    @State private var languageSupported: Bool?
    @State private var grounding: [GroundingWord] = []
    @State private var running = false
    @State private var result: ContextExplanation?
    @State private var errorText: String?
    @State private var seconds: Double?

    var body: some View {
        Form {
            Section {
                Text("Spike for “Explain in context”. It uses Apple’s on-device model, so nothing leaves the iPad. Not part of the app yet.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Section("Input") {
                LabeledContent("Phrase", value: Self.phrase)
                LabeledContent("Sentence", value: Self.sentence)
            }
            Section("Model") {
                LabeledContent("Availability", value: availability)
                if let languageSupported {
                    LabeledContent("Device language (\(Locale.current.language.languageCode?.identifier ?? "?")) supported",
                                   value: languageSupported ? "yes" : "no")
                }
                Button(running ? "Running…" : (result == nil ? "Run once" : "Run again")) {
                    Task { await run() }
                }
                .disabled(!isAvailable || running)
            }
            if let errorText {
                Section("Error") {
                    Text(errorText).font(.caption.monospaced())
                }
            }
            if let result {
                Section("Result") {
                    resultRow("meaning", result.meaning)
                    resultRow("simpler", result.simpler)
                    if let seconds {
                        LabeledContent("Time", value: String(format: "%.1f s", seconds))
                    }
                }
            }
            Section("Grounding: Gloss definitions sent with the prompt") {
                ForEach(grounding) { word in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(word.word).font(.headline)
                        ForEach(word.lines, id: \.self) { Text($0).font(.callout) }
                    }
                }
            }
            Section("Instructions") {
                Text(Self.instructions).font(.footnote.monospaced())
            }
            Section("Prompt") {
                Text(prompt).font(.footnote.monospaced())
            }
        }
        .navigationTitle("Explain (spike)")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            checkAvailability()
            grounding = loadGrounding()
            if isAvailable { await run() }
            ReadyMarker.signal(.explain)
        }
    }

    private func resultRow(_ field: String, _ text: String) -> some View {
        let words = text.split(whereSeparator: \.isWhitespace).count
        let englishOnly = text.unicodeScalars.allSatisfy { $0.isASCII || "’‘“”–—".unicodeScalars.contains($0) }
        return VStack(alignment: .leading, spacing: 4) {
            Text(field).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            Text(text)
            Text("\(words) words\(words > 25 ? " (over 25)" : "") · \(englishOnly ? "English letters only" : "has non-English characters")")
                .font(.caption)
                .foregroundStyle(words > 25 || !englishOnly ? .red : .secondary)
        }
    }

    // MARK: Model

    private func checkAvailability() {
        let model = SystemLanguageModel.default
        switch model.availability {
        case .available:
            availability = "available"
            isAvailable = true
        case .unavailable(let reason):
            isAvailable = false
            switch reason {
            case .deviceNotEligible:
                availability = "unavailable: deviceNotEligible"
            case .appleIntelligenceNotEnabled:
                availability = "unavailable: appleIntelligenceNotEnabled"
            case .modelNotReady:
                availability = "unavailable: modelNotReady"
            @unknown default:
                availability = "unavailable: \(reason)"
            }
        }
        // Apple Intelligence answers in the device's language; compare language codes only.
        let code = Locale.current.language.languageCode
        languageSupported = model.supportedLanguages.contains { $0.languageCode == code }
    }

    private func run() async {
        running = true
        errorText = nil
        defer { running = false }
        let session = LanguageModelSession(instructions: Self.instructions)
        let start = ContinuousClock.now
        do {
            let response = try await session.respond(to: prompt, generating: ContextExplanation.self)
            result = response.content
            let elapsed = ContinuousClock.now - start
            seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        } catch {
            errorText = Self.describe(error)
        }
    }

    /// A readable error: its type and description, then every underlying error
    /// (the raw description is long and hides the cause at the end).
    static func describe(_ error: Error) -> String {
        var lines = ["\(type(of: error)): \(error.localizedDescription)"]
        if let local = error as? LocalizedError {
            if let reason = local.failureReason { lines.append("Reason: \(reason)") }
            if let fix = local.recoverySuggestion { lines.append("Suggestion: \(fix)") }
        }
        let ns = error as NSError
        var underlying: [Error] = (ns.userInfo[NSMultipleUnderlyingErrorsKey] as? [Error]) ?? []
        if let one = ns.userInfo[NSUnderlyingErrorKey] as? Error { underlying.append(one) }
        for inner in underlying {
            let n = inner as NSError
            lines.append("Underlying: \(n.domain) \(n.code): \(n.localizedDescription)")
            if let deeper = n.userInfo[NSUnderlyingErrorKey] as? NSError {
                lines.append("  caused by: \(deeper.domain) \(deeper.code): \(deeper.localizedDescription)")
            }
        }
        lines.append("Case: \(String(describing: error).prefix(300))")
        return lines.joined(separator: "\n")
    }

    // MARK: Prompt

    static let instructions = """
        You help people who are learning English. Answer only in English, never in any other \
        language. Use simple, common words that a learner at level A2 to B1 knows. Each field \
        has at most 25 words. Use the dictionary definitions you are given to decide what the \
        words mean. Do not add facts that are not in the sentence or the definitions.
        """

    private var prompt: String {
        var lines = [
            "Phrase: \"\(Self.phrase)\"",
            "Sentence: \"\(Self.sentence)\"",
            "",
            "Dictionary definitions from Gloss:",
        ]
        for word in grounding {
            lines += word.lines.map { "- \(word.word) \($0)" }
        }
        lines += [
            "",
            "Explain what the phrase means in this sentence (meaning), and say the whole sentence again in simpler English (simpler).",
        ]
        return lines.joined(separator: "\n")
    }

    /// The phrase's content words, each with its first three senses from the local dictionary.
    private func loadGrounding() -> [GroundingWord] {
        PhraseQuery.words(Self.phrase)
            .filter { !PhraseQuery.functionWords.contains($0) }
            .compactMap { dictionary.summary(word: $0) }
            .compactMap { summary in
                guard let entry = dictionary.entry(id: summary.id) else { return nil }
                let lines = entry.senses.prefix(3).map { "(\($0.pos)): \($0.definition)" }
                return GroundingWord(word: entry.word, lines: lines)
            }
    }
}

struct GroundingWord: Identifiable, Hashable {
    var id: String { word }
    let word: String
    let lines: [String]
}
#endif
