import SwiftUI
import UIKit

enum AppTab: String, Hashable {
    case today, saved, review, search

    var title: String {
        switch self {
        case .today: "Today"
        case .saved: "Saved"
        case .review: "Review"
        case .search: "Search"
        }
    }

    var symbol: String {
        switch self {
        case .today: "book"
        case .saved: "bookmark"
        case .review: "rectangle.stack"
        case .search: "magnifyingglass"
        }
    }
}

/// Today, Saved and Review in a floating glass tab bar, with Search as a
/// separate circle. iPhone uses the system tab bar. iPad gets the same
/// iPhone-style bar, centred at the bottom (no sidebar, no top tab bar).
struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(ExplainService.self) private var explain

    var body: some View {
        tabs
            // Apple Intelligence can be switched on or off in Settings while Gloss is
            // in the background: check again when it comes back.
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { explain.refreshAvailability() }
            }
    }

    @ViewBuilder
    private var tabs: some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            PadRootView()
        } else {
            PhoneRootView()
        }
    }

    static var initialTab: AppTab {
        switch LaunchOptions.current.screen {
        case .search, .context: .search
        case .saved: .saved
        case .review: .review
        default: .today
        }
    }

    static var initialQuery: String {
        switch LaunchOptions.current.screen {
        case .search: LaunchOptions.current.query ?? LaunchOptions.sampleQuery
        case .context: LaunchOptions.current.query ?? LaunchOptions.samplePhrase
        default: ""
        }
    }
}

// MARK: - iPhone

/// The system TabView. iOS 26 draws it as Liquid Glass, and a long press and
/// slide across the tabs already shows the glass lens.
struct PhoneRootView: View {
    @Environment(\.colorScheme) private var colorScheme
    @State private var tab: AppTab = RootView.initialTab
    @State private var searchText = RootView.initialQuery
    @FocusState private var searchFocused: Bool

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: AppTab.today.symbol, value: AppTab.today) {
                TodayView()
            }
            Tab("Saved", systemImage: AppTab.saved.symbol, value: AppTab.saved) {
                SavedView(openReview: { tab = .review })
            }
            Tab("Review", systemImage: AppTab.review.symbol, value: AppTab.review) {
                ReviewView(isActive: tab == .review, close: { tab = .saved })
            }
            Tab(value: AppTab.search, role: .search) {
                SearchView(query: $searchText)
            } label: {
                // The glass circle is the system's; only the magnifier takes the accent.
                Label {
                    Text("Search")
                } icon: {
                    if colorScheme == .dark {
                        Image(uiImage: SearchTabIcon.violet)
                            .renderingMode(.original)
                    } else {
                        // Light mode: a template, drawn black by the system on light
                        // glass and white when the glass turns dark over dark content
                        // (a fixed black icon disappeared over the Word of the Day card).
                        Image(systemName: AppTab.search.symbol)
                    }
                }
            }
        }
        .searchable(text: $searchText, prompt: "Any English word")
        .searchFocused($searchFocused)
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .tint(Theme.accent)
        .background {
            ShortcutButton(title: "Search", key: "f") { openSearch() }
        }
    }

    /// ⌘F: switch to Search and put the cursor in the field.
    private func openSearch() {
        tab = .search
        Task {
            try? await Task.sleep(for: .milliseconds(150))
            searchFocused = true
        }
    }
}

/// The search tab's magnifier in dark mode: the violet accent. (In light mode
/// the accent is black, which the system's own template rendering already gives.)
enum SearchTabIcon {
    static let violet: UIImage = {
        let config = UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        let symbol = UIImage(systemName: "magnifyingglass", withConfiguration: config) ?? UIImage()
        return symbol.withTintColor(UIColor(hex: 0x8B7CFF), renderingMode: .alwaysOriginal)
    }()
}

// MARK: - iPad

/// iPad: the four screens stay alive (each keeps its navigation), and a custom
/// glass tab bar sits centred at the bottom.
struct PadRootView: View {
    @State private var tab: AppTab = RootView.initialTab
    @State private var searchText = RootView.initialQuery
    @State private var focusSearch = 0

    var body: some View {
        ZStack {
            page(.today) { TodayView() }
            page(.saved) { SavedView(openReview: { tab = .review }) }
            page(.review) { ReviewView(isActive: tab == .review, close: { tab = .saved }) }
            page(.search) { SearchView(query: $searchText, showsField: true, focusRequest: focusSearch) }
        }
        // Review is full screen with its own Close button, as on iPhone.
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if tab != .review {
                PadTabBar(selection: $tab, onSearch: openSearch)
                    .padding(.top, 8)
                    .padding(.bottom, 12)
            }
        }
        .tint(Theme.accent)
        .background {
            ShortcutButton(title: "Search", key: "f") { openSearch() }
        }
    }

    private func page<Content: View>(_ value: AppTab, @ViewBuilder content: () -> Content) -> some View {
        let shown = tab == value
        return content()
            .opacity(shown ? 1 : 0)
            .allowsHitTesting(shown)
            // Hidden screens must not answer ⌘S or VoiceOver.
            .disabled(!shown)
            .accessibilityHidden(!shown)
    }

    private func openSearch() {
        tab = .search
        focusSearch += 1
    }
}

// MARK: - Shared

/// An invisible button that is only there for its keyboard shortcut.
struct ShortcutButton: View {
    let title: String
    let key: KeyEquivalent
    var modifiers: EventModifiers = .command
    let action: () -> Void

    var body: some View {
        Button(title, action: action)
            .keyboardShortcut(key, modifiers: modifiers)
            .opacity(0)
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Navigation destinations shared by every tab.
enum Route: Hashable {
    case word(String)
    case history
    /// "In a sentence" for a phrase (iPhone; iPad shows it as a sheet).
    case context(phrase: String, sentence: String, explainOnAppear: Bool)
}

extension View {
    func glossDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .word(let word): WordView(word: word)
            case .history: HistoryView()
            case .context(let phrase, let sentence, let explainOnAppear):
                InSentenceView(phrase: phrase, initialSentence: sentence, explainOnAppear: explainOnAppear)
            }
        }
    }

    /// Keeps phone layouts readable on a wide window.
    func readableWidth(_ width: CGFloat = 720) -> some View {
        frame(maxWidth: width).frame(maxWidth: .infinity)
    }
}
