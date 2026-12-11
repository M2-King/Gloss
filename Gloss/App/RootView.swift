import SwiftUI

enum AppTab: Hashable {
    case today, saved, review, search
}

/// Floating Liquid Glass tab bar: Today, Saved and Review, with Search as a
/// separate circle. iPad keeps the iPhone-style bottom bar instead of the
/// top tab bar or a sidebar.
struct RootView: View {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var tab: AppTab = RootView.initialTab
    @State private var searchText = LaunchOptions.current.screen == .search ? LaunchOptions.sampleQuery : ""

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "book", value: AppTab.today) {
                TodayView()
                    .environment(\.horizontalSizeClass, sizeClass)
            }
            Tab("Saved", systemImage: "bookmark", value: AppTab.saved) {
                SavedView(openReview: { tab = .review })
                    .environment(\.horizontalSizeClass, sizeClass)
            }
            Tab("Review", systemImage: "rectangle.stack", value: AppTab.review) {
                ReviewView(close: { tab = .saved })
                    .environment(\.horizontalSizeClass, sizeClass)
            }
            Tab(value: AppTab.search, role: .search) {
                SearchView(query: $searchText)
                    .environment(\.horizontalSizeClass, sizeClass)
            }
        }
        .searchable(text: $searchText, prompt: "Any English word")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .tint(Theme.accent)
        // A compact size class makes UITabBarController use the bottom bar on iPad too.
        .environment(\.horizontalSizeClass, .compact)
    }

    private static var initialTab: AppTab {
        switch LaunchOptions.current.screen {
        case .search: .search
        case .saved: .saved
        case .review: .review
        default: .today
        }
    }
}

/// Navigation destinations shared by every tab.
enum Route: Hashable {
    case word(String)
    case history
}

extension View {
    func glossDestinations() -> some View {
        navigationDestination(for: Route.self) { route in
            switch route {
            case .word(let word): WordView(word: word)
            case .history: HistoryView()
            }
        }
    }

    /// Keeps phone layouts readable on a wide iPad window until the iPad
    /// layouts take over.
    func readableWidth(_ width: CGFloat = 720) -> some View {
        frame(maxWidth: width).frame(maxWidth: .infinity)
    }
}
