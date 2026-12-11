import SwiftData
import SwiftUI

/// Review (Leitner flashcards). Built in step 4.
struct ReviewView: View {
    var close: () -> Void = {}

    @Query private var saved: [SavedWord]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ScreenTitle("Review", below: "\(saved.filter { $0.isDue() }.count) words to review")
                        .padding(.top, 8)
                }
                .padding(.horizontal, Theme.margin)
                .readableWidth()
            }
            .background(GlossBackground())
            .toolbar(.hidden, for: .navigationBar)
        }
    }
}
