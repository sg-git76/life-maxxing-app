import PlannerCore
import SwiftUI

/// A row of days or weeks to swipe through. The one in the middle is selected, and items grow as they reach it.
struct CalendarStrip<Item: View>: View {
    static var height: CGFloat { 76 }

    let selection: Day
    /// Days between items: 1 for days, 7 for weeks.
    let step: Int
    let itemWidth: CGFloat
    let onSelect: (Day) -> Void
    @ViewBuilder let item: (Day, Bool) -> Item

    /// Items are numbered from here, so they keep their place while the selection changes.
    @State private var origin: Day
    @State private var centered: Int?
    @State private var isSwiping = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        selection: Day, step: Int, itemWidth: CGFloat, onSelect: @escaping (Day) -> Void,
        @ViewBuilder item: @escaping (Day, Bool) -> Item
    ) {
        self.selection = selection
        self.step = step
        self.itemWidth = itemWidth
        self.onSelect = onSelect
        self.item = item
        _origin = State(initialValue: selection)
        _centered = State(initialValue: 0)
    }

    var body: some View {
        GeometryReader { geometry in
            let middle = geometry.size.width / 2
            let itemWidth = self.itemWidth
            // Twenty years each way.
            let reach = 7_300 / step
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(-reach..<reach, id: \.self) { index in
                        let day = origin.adding(index * step)
                        Button { onSelect(day) } label: {
                            item(day, index == centered)
                                .frame(width: itemWidth, height: Self.height)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(index == centered ? .isSelected : [])
                        .visualEffect { content, proxy in
                            let x = proxy.frame(in: .named("calendar.strip")).midX
                            let distance = min(abs(x - middle) / itemWidth, 1)
                            return content.scaleEffect(1 - 0.24 * distance)
                        }
                    }
                }
                .scrollTargetLayout()
            }
            .coordinateSpace(.named("calendar.strip"))
            .contentMargins(.horizontal, max(0, middle - itemWidth / 2), for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $centered, anchor: .center)
            .scrollIndicators(.hidden)
            .onScrollPhaseChange { _, phase in
                if phase == .interacting { isSwiping = true }
                // The calendar below changes once, when the strip comes to rest.
                if phase == .idle, isSwiping {
                    isSwiping = false
                    if let centered { onSelect(origin.adding(centered * step)) }
                }
            }
        }
        .frame(height: Self.height)
        .onChange(of: selection) { _, new in
            let index = (new.number - origin.number) / step
            guard index != centered else { return }
            isSwiping = false
            let isNear = abs(index - (centered ?? index)) <= 30
            withAnimation(isNear && !reduceMotion ? .snappy : nil) { centered = index }
        }
        .sensoryFeedback(.selection, trigger: centered) { _, _ in isSwiping }
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
    }
}

struct DayStripItem: View {
    let day: Day
    let isToday: Bool
    let isSelected: Bool

    @Environment(PlannerModel.self) private var model

    var body: some View {
        VStack(spacing: 4) {
            Text(model.clock.text(day, .dateTime.weekday(.abbreviated)))
                .font(.caption.weight(isSelected ? .semibold : .regular))
                .foregroundStyle(isSelected ? .primary : .secondary)
            Text(String(day.parts.day))
                .font(.title3.weight(isToday || isSelected ? .bold : .regular))
                .foregroundStyle(isSelected ? Color(.systemBackground) : isToday ? Color.red : Color.primary)
                .frame(width: 42, height: 42)
                .background(Circle().fill(isSelected ? Color.primary : Color.clear))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(model.clock.text(day, .dateTime.weekday(.wide).month(.wide).day()))
    }
}

struct WeekStripItem: View {
    let start: Day
    let isThisWeek: Bool
    let isSelected: Bool

    @Environment(PlannerModel.self) private var model

    var body: some View {
        let end = start.adding(6)
        VStack(spacing: 2) {
            Text(isThisWeek ? "This week" : model.clock.text(start, .dateTime.month(.wide)))
                .font(.caption)
                .foregroundStyle(isSelected ? Color(.systemBackground) : isThisWeek ? Color.red : Color.secondary)
            Text("\(short(start)) – \(short(end))")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(isSelected ? Color(.systemBackground) : Color.primary)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .frame(height: 58)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isSelected ? Color.primary : Color(.secondarySystemBackground))
        )
        .padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Week of \(model.clock.text(start, .dateTime.month(.wide).day()))")
    }

    private func short(_ day: Day) -> String {
        model.clock.text(day, .dateTime.month(.abbreviated).day())
    }
}
