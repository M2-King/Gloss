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
/// `-screen today|search|word|saved|review`, `-appearance light|dark`, `-largeText`.
/// They switch the app to built-in sample data. Release builds ignore them.
nonisolated struct LaunchOptions: Sendable {
    nonisolated enum Screen: String, Sendable {
        case today, search, word, saved, review
    }

    var screen: Screen?
    var appearance: Appearance?
    var largeText = false

    var usesSampleData: Bool { screen != nil }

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
        appearance = value(after: "-appearance").flatMap(Appearance.init(rawValue:))
        largeText = arguments.contains("-largeText")
    }

    /// Words used by the screenshots, matching the design mockups.
    static let sampleWord = "ephemeral"
    static let sampleQuery = "ephem"
}
