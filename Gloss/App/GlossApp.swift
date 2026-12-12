import SwiftData
import SwiftUI

@main
struct GlossApp: App {
    private let container = UserStore.makeContainer()
    /// Whole-phrase meanings (Apple Intelligence, on device).
    @State private var explain = ExplainService()
    @AppStorage("appearance") private var appearance: Appearance = .system

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(explain)
                .preferredColorScheme((LaunchOptions.current.appearance ?? appearance).colorScheme)
                .modifier(LargeTextOverride(enabled: LaunchOptions.current.largeText))
        }
        .modelContainer(container)
    }
}

/// `-largeText` (screenshot job): the largest accessibility text size.
private struct LargeTextOverride: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            content.dynamicTypeSize(.accessibility5)
        } else {
            content
        }
    }
}
