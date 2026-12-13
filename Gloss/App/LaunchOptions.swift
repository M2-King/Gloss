import SwiftUI

/// Appearance setting: follow the system, or force light or dark.
nonisolated enum Appearance: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// DEBUG-only launch arguments for the CI screenshot job:
/// `-screen today|search|word|saved|review|context`, `-query "occasional showers"`
/// (the search text; default "ephem"), `-word "kick the bucket"` (the word page's
/// headword; default "ephemeral"), `-appearance light|dark`, `-largeText`,
/// `-dragDemo` (the iPad tab bar's lens frozen halfway between Today and Saved),
/// `-fmMock` (fixed Apple Intelligence answers; the simulator has no model) and
/// `-fmUnavailable` (as if Apple Intelligence were off). `-screen context` opens
/// "In a sentence" for the sample phrase and sentence. They switch the app to
/// built-in sample data. Release builds ignore them.
nonisolated struct LaunchOptions: Sendable {
    nonisolated enum Screen: String, Sendable {
        case today, search, word, saved, review, context
    }

    var screen: Screen?
    var query: String?
    var word: String?
    var appearance: Appearance?
    var largeText = false
    var dragDemo = false
    var fmMock = false
    var fmUnavailable = false

    var usesSampleData: Bool { screen != nil || dragDemo }

    static let current: LaunchOptions = {
        #if DEBUG
        return LaunchOptions(arguments: ProcessInfo.processInfo.arguments)
        #else
        return LaunchOptions()
        #endif
    }()

    init() {}

    init(arguments: [String]) {
        func value(after flag: String) -> String? {
            guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
            return arguments[i + 1]
        }
        screen = value(after: "-screen").flatMap(Screen.init(rawValue:))
        query = value(after: "-query")
        word = value(after: "-word")
        appearance = value(after: "-appearance").flatMap(Appearance.init(rawValue:))
        largeText = arguments.contains("-largeText")
        dragDemo = arguments.contains("-dragDemo")
        fmMock = arguments.contains("-fmMock")
        fmUnavailable = arguments.contains("-fmUnavailable")
    }

    /// Words used by the screenshots, matching the design mockups.
    static let sampleWord = "ephemeral"
    /// The headword `-screen word` opens.
    static var screenWord: String { current.word ?? sampleWord }
    static let sampleQuery = "ephem"
    /// "In a sentence" (`-screen context`) and the saved phrase on the Saved screen.
    static let samplePhrase = "occasional showers"
    static let sampleSentence = "Expect occasional showers this afternoon."
}

/// Screenshot job: once the requested screen shows its data, the app writes
/// `tmp/gloss-ready` in its data container. The script waits for that file
/// before each capture instead of guessing with a fixed delay.
enum ReadyMarker {
    static func signal(_ screen: LaunchOptions.Screen) {
        #if DEBUG
        guard LaunchOptions.current.screen == screen else { return }
        Task {
            // Let the first frame and any appear animation finish.
            try? await Task.sleep(for: .milliseconds(600))
            let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("gloss-ready")
            try? Data(screen.rawValue.utf8).write(to: url)
        }
        #endif
    }
}
