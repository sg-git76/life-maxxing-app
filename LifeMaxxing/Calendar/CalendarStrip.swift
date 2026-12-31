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

    @Environment(PlannerModel.self) private var model

    var body: some View {
        GeometryReader { geometry in
            let middle = geometry.size.width / 2
            let itemWidth = self.itemWidth
            let clock = model.clock
            let fullStyle: Date.FormatStyle = step == 1
                ? Date.FormatStyle.dateTime.weekday(.wide).month(.wide).day()
                : Date.FormatStyle.dateTime.month(.wide).day()
            SnapScroller(
                selection: selection, step: step, itemWidth: itemWidth, viewportWidth: geometry.size.width,
                behavior: .strip, onSelect: onSelect
            ) { day, isSelected in
                Button { onSelect(day) } label: {
                    item(day, isSelected)
                        .frame(width: itemWidth, height: Self.height)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SteadyButtonStyle())
                // The strip has a fixed height, so with large text, holding an item shows it big.
                .accessibilityShowsLargeContentViewer {
                    Text(clock.text(day, fullStyle))
                }
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .visualEffect { content, proxy in
                    let x = proxy.frame(in: .named("calendar.strip")).midX
                    let distance = min(abs(x - middle) / itemWidth, 1)
                    return content.scaleEffect(1 - 0.24 * distance)
                }
            }
            .coordinateSpace(.named("calendar.strip"))
        }
        .frame(height: Self.height)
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
        .animation(.easeOut(duration: 0.15), value: isSelected)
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
        .animation(.easeOut(duration: 0.15), value: isSelected)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Week of \(model.clock.text(start, .dateTime.month(.wide).day()))")
    }

    private func short(_ day: Day) -> String {
        model.clock.text(day, .dateTime.month(.abbreviated).day())
    }
}
