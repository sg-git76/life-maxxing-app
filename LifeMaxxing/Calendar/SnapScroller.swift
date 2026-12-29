import PlannerCore
import SwiftUI

struct SnapBehavior {
    /// The most items one swipe can pass. Nil means no limit.
    var swipeLimit: Int?
    /// Longer jumps made by the app happen at once instead of sliding.
    var longestSlide: Int
    /// How long an item must stay in the middle before it is selected.
    var selectionDelay: Duration
    var hasHaptics: Bool

    static let strip = SnapBehavior(
        swipeLimit: nil, longestSlide: 30, selectionDelay: .milliseconds(120), hasHaptics: true
    )
    static let pages = SnapBehavior(swipeLimit: 1, longestSlide: 1, selectionDelay: .zero, hasHaptics: false)
}

/// Days or weeks side by side. It follows the finger and comes to rest with one in the middle.
///
/// Positions are worked out from the item width, so nothing has to search the list while it moves.
struct SnapScroller<Item: View>: View {
    let selection: Day
    /// Days between items: 1 for days, 7 for weeks.
    let step: Int
    let itemWidth: CGFloat
    let viewportWidth: CGFloat
    let behavior: SnapBehavior
    let onSelect: (Day) -> Void
    let item: (Day, Bool) -> Item

    /// Items each way. The list is made again around the selection when it nears an end.
    private let reach: Int
    /// The day at item 0.
    @State private var origin: Day
    /// The item in the middle now.
    @State private var middle = 0
    @State private var position: ScrollPosition
    @State private var isUserDriven = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        selection: Day, step: Int, itemWidth: CGFloat, viewportWidth: CGFloat, behavior: SnapBehavior,
        onSelect: @escaping (Day) -> Void, @ViewBuilder item: @escaping (Day, Bool) -> Item
    ) {
        self.selection = selection
        self.step = step
        self.itemWidth = itemWidth
        self.viewportWidth = viewportWidth
        self.behavior = behavior
        self.onSelect = onSelect
        self.item = item
        reach = step == 1 ? 200 : 100
        _origin = State(initialValue: selection)
        _position = State(initialValue: ScrollPosition(x: CGFloat(reach) * itemWidth))
    }

    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 0) {
                ForEach(-reach...reach, id: \.self) { index in
                    item(origin.adding(index * step), index == middle)
                        .frame(width: itemWidth)
                }
            }
            // With this space at each end, offset 0 puts the first item in the middle.
            .padding(.horizontal, max(0, (viewportWidth - itemWidth) / 2))
        }
        .scrollIndicators(.hidden)
        .scrollPosition($position)
        .scrollTargetBehavior(SnapToItem(itemWidth: itemWidth, swipeLimit: behavior.swipeLimit))
        .onScrollGeometryChange(for: Int.self) { [itemWidth, reach] scroll in
            Int((scroll.contentOffset.x / itemWidth).rounded()) - reach
        } action: { _, new in
            middle = min(max(new, -reach), reach)
        }
        .onScrollPhaseChange { _, phase in
            if phase == .interacting { isUserDriven = true }
            if phase == .idle, isUserDriven {
                selectMiddle()
                isUserDriven = false
            }
        }
        .id(origin)
        .task(id: middle) {
            guard isUserDriven else { return }
            if behavior.selectionDelay > .zero { try? await Task.sleep(for: behavior.selectionDelay) }
            if !Task.isCancelled, isUserDriven { selectMiddle() }
        }
        .onChange(of: selection) { _, new in follow(new) }
        .sensoryFeedback(.selection, trigger: middle) { _, _ in behavior.hasHaptics && isUserDriven }
    }

    private func selectMiddle() {
        let day = origin.adding(middle * step)
        if day != selection { onSelect(day) }
    }

    private func follow(_ day: Day) {
        let index = (day.number - origin.number) / step
        // Already there: this change came from a swipe here.
        if index == middle, isUserDriven { return }
        isUserDriven = false
        guard abs(index) <= reach - 20 else {
            origin = day
            middle = 0
            position = ScrollPosition(x: CGFloat(reach) * itemWidth)
            return
        }
        let slides = abs(index - middle) <= behavior.longestSlide && !reduceMotion
        withAnimation(slides ? .snappy(duration: 0.3) : nil) {
            position.scrollTo(x: CGFloat(index + reach) * itemWidth)
        }
    }
}

private struct SnapToItem: ScrollTargetBehavior {
    let itemWidth: CGFloat
    let swipeLimit: Int?

    func updateTarget(_ target: inout ScrollTarget, context: TargetContext) {
        var index = (target.rect.minX / itemWidth).rounded()
        // Only a swipe has speed. Jumps made by the app are not limited.
        if let swipeLimit, context.velocity.dx != 0 {
            let start = (context.originalTarget.rect.minX / itemWidth).rounded()
            index = min(max(index, start - CGFloat(swipeLimit)), start + CGFloat(swipeLimit))
        }
        target.rect.origin.x = index * itemWidth
    }
}
