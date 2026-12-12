import SwiftUI

/// The iPad tab bar: Today, Saved and Review in a glass capsule, plus the
/// search circle, centred at the bottom of the screen.
///
/// It copies the iOS 26 tab bar's "lens": a long press (0.2 s) or a drag lifts
/// the selection into a glass capsule about 1.15 times bigger, which magnifies
/// the icons under it. The lens follows the finger inside a
/// GlassEffectContainer (it is the same glass element as the resting
/// selection, so it morphs rather than appearing), plays a selection haptic
/// each time it moves onto another tab, and on release snaps to the nearest
/// tab with a spring and switches to it. With Reduce Motion there is no
/// scaling, only a short fade.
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
    private var liftedX: CGFloat? {
        lensX ?? (LaunchOptions.current.dragDemo ? item.width : nil)
    }
    private var isLifted: Bool { liftedX != nil }
    private var selectedIndex: Int? { Self.tabs.firstIndex(of: selection) }
    /// Where the lens is: under the finger, or resting on the selected tab.
    private var lensCentre: CGFloat {
        liftedX ?? (CGFloat(selectedIndex ?? 0) + 0.5) * item.width
    }
    private var lensSize: CGSize {
        let scale = isLifted ? lensScale : 1
        return CGSize(width: item.width * scale, height: item.height * scale)
    }

    var body: some View {
        GlassEffectContainer(spacing: 6) {
            HStack(spacing: 14) {
                ZStack(alignment: .leading) {
                    bar
                    lens
                        .offset(x: inset + lensCentre - lensSize.width / 2)
                }
                .frame(width: barWidth + inset * 2, height: item.height + inset * 2)
                .contentShape(Capsule())
                .gesture(lensGesture)
                .accessibilityElement(children: .contain)
                .accessibilityLabel("Tabs")
                searchButton
            }
        }
        // The lens's contents sit above the glass: content drawn inside a
        // lifted glass element didn't show (CI screenshots, iOS 26.5).
        .overlay(alignment: .leading) {
            lensContents
                .offset(x: inset + lensCentre - lensSize.width / 2)
        }
        .sensoryFeedback(.selection, trigger: hovered) { old, new in
            old != nil && new != nil
        }
    }

    // MARK: Bar and lens

    /// The tabs drawn on the bar's glass. The part under the lens is cut out,
    /// because the lens draws its own (magnified, accent) copy there.
    private var bar: some View {
        HStack(spacing: 0) {
            ForEach(Self.tabs, id: \.self) { tab in
                tabLabel(tab, colour: Theme.label)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(tab.title)
                    .accessibilityIdentifier("tab.\(tab.rawValue)")
                    .accessibilityAddTraits(tab == selection ? [.isButton, .isSelected] : .isButton)
                    .accessibilityAction { selection = tab }
                    .accessibilityShowsLargeContentViewer {
                        Label(tab.title, systemImage: tab.symbol)
                    }
            }
        }
        .mask {
            Rectangle()
                .overlay(alignment: .leading) {
                    Capsule()
                        .frame(width: lensSize.width, height: lensSize.height)
                        .offset(x: lensCentre - lensSize.width / 2)
                        .blendMode(.destinationOut)
                }
                .compositingGroup()
        }
        .padding(inset)
        .glassEffect(barGlass, in: .capsule)
        .glassEffectID("bar", in: glassSpace)
    }

    /// The selection's glass. At rest it blends into the bar; lifted, it grows
    /// into a glass lens that bulges out of the bar.
    private var lens: some View {
        Capsule()
            .fill(Color.clear)
            .frame(width: lensSize.width, height: lensSize.height)
            .glassEffect(isLifted ? lensGlass : barGlass, in: .capsule)
            .glassEffectID("lens", in: glassSpace)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// What the lens shows: at rest a soft capsule behind the selected tab;
    /// lifted, the tabs under it magnified in the accent colour, with a rim.
    private var lensContents: some View {
        let size = lensSize
        let scale = isLifted ? lensScale : 1
        let centre = lensCentre
        let accent = isLifted || selectedIndex != nil
        return Capsule()
            .fill(isLifted || selectedIndex == nil ? Color.clear : restingFill)
            .frame(width: size.width, height: size.height)
            .overlay(alignment: .leading) {
                HStack(spacing: 0) {
                    ForEach(Self.tabs, id: \.self) { tab in
                        tabLabel(tab, colour: accent ? Theme.accent : Theme.label)
                    }
                }
                .frame(width: barWidth, height: item.height)
                .scaleEffect(scale, anchor: UnitPoint(x: centre / barWidth, y: 0.5))
                .offset(x: size.width / 2 - centre)
            }
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(lensRim.opacity(isLifted ? 1 : 0), lineWidth: 1))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func tabLabel(_ tab: AppTab, colour: Color) -> some View {
        VStack(spacing: 3) {
            Image(systemName: tab.symbol)
                .symbolVariant(tab == selection ? .fill : .none)
                .font(.system(size: 20, weight: .medium))
                .frame(height: 24)
            Text(tab.title)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(colour)
        .frame(width: item.width, height: item.height)
        .contentShape(Rectangle())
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
        isNocturne ? Glass.regular.tint(Theme.violet.opacity(0.18)).interactive() : Glass.regular.interactive()
    }

    private var lensRim: Color {
        isNocturne ? Theme.violetLine : Color.black.opacity(0.12)
    }

    /// Light mode: a nearly opaque light grey, so the black selected tab stays
    /// readable when the glass turns dark over dark content (the black word card),
    /// as the system tab bar's selection does. On light glass it looks like the
    /// design's 6% black capsule.
    private var restingFill: Color {
        isNocturne ? Theme.softAccent : Color(UIColor(hex: 0xEEEEF1)).opacity(0.94)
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
                    selection = tab(at: clamp(x))
                }
            }
    }

    private func lift(at x: CGFloat) {
        let target = clamp(x)
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.3, dampingFraction: 0.75)) {
            lensX = target
        }
        hovered = tab(at: target)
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

    /// Snap to the nearest tab and switch to it; the lens then settles back
    /// into the bar as the resting selection.
    private func drop(at x: CGFloat) {
        let target = tab(at: clamp(x))
        hovered = nil
        withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(response: 0.35, dampingFraction: 0.8)) {
            selection = target
            lensX = nil
        }
    }

    // MARK: Geometry

    private func clamp(_ x: CGFloat) -> CGFloat {
        min(max(x, item.width / 2), barWidth - item.width / 2)
    }

    private func tab(at x: CGFloat) -> AppTab {
        let index = min(max(Int(x / item.width), 0), Self.tabs.count - 1)
        return Self.tabs[index]
    }
}
