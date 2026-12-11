import SwiftUI

/// The iPad tab bar: Today, Saved and Review in a glass capsule, plus the
/// search circle, centred at the bottom of the screen.
///
/// It copies the iOS 26 tab bar's "lens": a long press (0.2 s) or a drag lifts
/// the selection into a glass capsule about 1.15 times bigger. The lens follows
/// the finger inside a GlassEffectContainer, plays a selection haptic each time
/// it moves onto another tab, and on release snaps to the nearest tab with a
/// spring and switches to it. With Reduce Motion there is no scaling, only a
/// short fade.
struct PadTabBar: View {
    @Binding var selection: AppTab
    var onSearch: () -> Void

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glassSpace

    /// Centre of the lens while it is lifted, measured from the first tab's left edge.
    @State private var lensX: CGFloat?
    @State private var pressing = false
    @State private var lastX: CGFloat = 0
    @State private var liftTask: Task<Void, Never>?
    /// The tab under the lens, for the haptic.
    @State private var hovered: AppTab?

    private static let tabs: [AppTab] = [.today, .saved, .review]
    private let item = CGSize(width: 96, height: 54)
    private let inset: CGFloat = 4
    private var isNocturne: Bool { colorScheme == .dark }
    private var lensScale: CGFloat { reduceMotion ? 1 : 1.15 }
    private var barWidth: CGFloat { item.width * CGFloat(Self.tabs.count) }

    /// `-dragDemo` (screenshots): the lens frozen halfway between Today and Saved.
    private var shownLensX: CGFloat? {
        lensX ?? (LaunchOptions.current.dragDemo ? item.width : nil)
    }

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 14) {
                bar
                searchButton
            }
        }
        .sensoryFeedback(.selection, trigger: hovered) { old, new in
            old != nil && new != nil
        }
    }

    // MARK: Bar

    private var bar: some View {
        ZStack(alignment: .leading) {
            Capsule()
                .fill(.clear)
                .frame(width: barWidth + inset * 2, height: item.height + inset * 2)
                .glassEffect(barGlass, in: .capsule)
                .glassEffectID("bar", in: glassSpace)

            if let x = shownLensX {
                lens
                    .offset(x: inset + x - item.width * lensScale / 2)
                    .transition(reduceMotion
                        ? AnyTransition.opacity
                        : AnyTransition.scale(scale: 1 / 1.15).combined(with: .opacity))
            } else if let index = Self.tabs.firstIndex(of: selection) {
                Capsule()
                    .fill(restingFill)
                    .frame(width: item.width, height: item.height)
                    .offset(x: inset + CGFloat(index) * item.width)
            }

            HStack(spacing: 0) {
                ForEach(Self.tabs, id: \.self) { tab in
                    tabItem(tab)
                }
            }
            .padding(.horizontal, inset)
        }
        .frame(width: barWidth + inset * 2, height: item.height + inset * 2)
        .contentShape(Capsule())
        .gesture(lensGesture)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }

    private var lens: some View {
        Capsule()
            .fill(.clear)
            .frame(width: item.width * lensScale, height: item.height * lensScale)
            .glassEffect(lensGlass, in: .capsule)
            .glassEffectID("lens", in: glassSpace)
            .overlay(Capsule().strokeBorder(lensRim, lineWidth: 1))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func tabItem(_ tab: AppTab) -> some View {
        let cover = coverage(of: tab)
        let lit = shownLensX == nil ? tab == selection : cover >= 0.5
        return VStack(spacing: 3) {
            Image(systemName: tab.symbol)
                .symbolVariant(tab == selection ? .fill : .none)
                .font(.system(size: 20, weight: .medium))
                .frame(height: 24)
            Text(tab.title)
                .font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(lit ? Theme.accent : Theme.label)
        // Icons under the lens are magnified with it.
        .scaleEffect(1 + (lensScale - 1) * cover)
        .frame(width: item.width, height: item.height)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tab.title)
        .accessibilityIdentifier("tab.\(tab.rawValue)")
        .accessibilityAddTraits(tab == selection ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { select(tab) }
        .accessibilityShowsLargeContentViewer {
            Label(tab.title, systemImage: tab.symbol)
        }
    }

    private var searchButton: some View {
        Button(action: onSearch) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 62, height: 62)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(Theme.accent).interactive(), in: .circle)
        .glassEffectID("search", in: glassSpace)
        .shadow(color: isNocturne ? Theme.glow : .clear, radius: 13)
        .accessibilityLabel("Search")
        .accessibilityIdentifier("tab.search")
        .accessibilityAddTraits(selection == .search ? .isSelected : [])
        .accessibilityShowsLargeContentViewer {
            Label("Search", systemImage: "magnifyingglass")
        }
    }

    // MARK: Colours

    /// Dark mode: dark glass with a faint violet tint.
    private var barGlass: Glass {
        isNocturne ? Glass.regular.tint(Theme.violet.opacity(0.08)) : Glass.regular
    }

    private var lensGlass: Glass {
        isNocturne ? Glass.regular.tint(Theme.violet.opacity(0.2)).interactive() : Glass.regular.interactive()
    }

    private var lensRim: Color {
        isNocturne ? Theme.violetLine : Color.white.opacity(0.7)
    }

    private var restingFill: Color {
        isNocturne ? Theme.softAccent : Color.black.opacity(0.06)
    }

    // MARK: Gesture

    /// One gesture for tap, long press and drag, so a press can turn into a drag.
    private var lensGesture: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { value in
                let x = value.location.x - inset
                lastX = x
                if !pressing {
                    pressing = true
                    liftTask?.cancel()
                    liftTask = Task {
                        try? await Task.sleep(for: .milliseconds(200))
                        guard !Task.isCancelled, pressing, lensX == nil else { return }
                        lift(at: lastX)
                    }
                }
                if lensX == nil {
                    if abs(value.translation.width) > 6 {
                        lift(at: x)
                    }
                } else {
                    moveLens(to: x)
                }
            }
            .onEnded { value in
                liftTask?.cancel()
                liftTask = nil
                pressing = false
                let x = value.location.x - inset
                if lensX != nil {
                    drop(at: x)
                } else {
                    select(tab(at: clamp(x)))
                }
            }
    }

    private func lift(at x: CGFloat) {
        let animation: Animation = reduceMotion
            ? .easeOut(duration: 0.15)
            : .spring(response: 0.3, dampingFraction: 0.75)
        withAnimation(animation) {
            lensX = clamp(x)
        }
        hovered = tab(at: clamp(x))
    }

    private func moveLens(to x: CGFloat) {
        let target = clamp(x)
        if reduceMotion {
            lensX = target
        } else {
            withAnimation(.interactiveSpring(response: 0.15, dampingFraction: 0.86)) {
                lensX = target
            }
        }
        hovered = tab(at: target)
    }

    /// Snap to the nearest tab, switch to it, then settle the lens back into the bar.
    private func drop(at x: CGFloat) {
        let target = tab(at: clamp(x))
        let index = CGFloat(Self.tabs.firstIndex(of: target) ?? 0)
        let snap: Animation = reduceMotion
            ? .easeOut(duration: 0.15)
            : .spring(response: 0.35, dampingFraction: 0.8)
        withAnimation(snap) {
            lensX = (index + 0.5) * item.width
        }
        selection = target
        hovered = nil
        Task {
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 150 : 350))
            guard !pressing else { return }
            withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.85)) {
                lensX = nil
            }
        }
    }

    private func select(_ tab: AppTab) {
        selection = tab
    }

    // MARK: Geometry

    private func clamp(_ x: CGFloat) -> CGFloat {
        min(max(x, item.width / 2), barWidth - item.width / 2)
    }

    private func tab(at x: CGFloat) -> AppTab {
        let index = min(max(Int(x / item.width), 0), Self.tabs.count - 1)
        return Self.tabs[index]
    }

    /// How much of a tab the lens covers, from 0 to 1.
    private func coverage(of tab: AppTab) -> CGFloat {
        guard let x = shownLensX, let index = Self.tabs.firstIndex(of: tab) else { return 0 }
        let centre = (CGFloat(index) + 0.5) * item.width
        return max(0, 1 - abs(x - centre) / item.width)
    }
}
