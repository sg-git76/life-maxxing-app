import PlannerCore
import SwiftUI

/// A scrolling 24-hour grid. Swipe sideways for other days.
struct DayGrid: View {
    static let gutter: CGFloat = 48
    /// One point for each minute.
    static let hourHeight: CGFloat = 60
    fileprivate static let gridHeight = hourHeight * 24
    fileprivate static let space = "calendar.grid"

    private struct ActiveDrag {
        let occurrence: PlannedOccurrence
        let isResizing: Bool
        let start: CGPoint
        var current: CGPoint
    }

    /// Where the dragged task would land.
    fileprivate struct Landing: Equatable {
        var startMinute: Int
        var durationMinutes: Int
    }

    let day: Day
    let onOpen: (PlannedOccurrence) -> Void
    let onCreate: (Day, Int) -> Void
    let onDrop: (PlannedTask, PlannedOccurrence) -> Void
    let onShowDay: (Day) -> Void

    @State private var position: ScrollPosition
    @State private var visible = Visible()
    @State private var drag: ActiveDrag?

    private struct Visible: Equatable {
        var top: CGFloat = 0
        var height: CGFloat = 0
    }

    /// Opens with `firstHour` at the top.
    init(
        day: Day, firstHour: Int, onOpen: @escaping (PlannedOccurrence) -> Void,
        onCreate: @escaping (Day, Int) -> Void, onDrop: @escaping (PlannedTask, PlannedOccurrence) -> Void,
        onShowDay: @escaping (Day) -> Void
    ) {
        self.day = day
        self.onOpen = onOpen
        self.onCreate = onCreate
        self.onDrop = onDrop
        self.onShowDay = onShowDay
        _position = State(initialValue: ScrollPosition(y: CGFloat(firstHour) * Self.hourHeight))
    }

    var body: some View {
        GeometryReader { geometry in
            let columnWidth = max(1, geometry.size.width - Self.gutter)
            let landing = drag.map { self.landing(for: $0) }
            ScrollView {
                ZStack(alignment: .topLeading) {
                    HourLines()
                    // Only the tasks move sideways. The hours stay still.
                    SnapScroller(
                        selection: day, step: 1, itemWidth: columnWidth, viewportWidth: columnWidth,
                        behavior: .pages, onSelect: onShowDay
                    ) { item, _ in
                        DayColumn(
                            day: item, width: columnWidth, draggedID: drag?.occurrence.id, landing: landing,
                            onOpen: { if drag == nil { onOpen($0) } },
                            onCreate: { onCreate(item, $0) },
                            onHold: handle
                        )
                    }
                    // Positions depend on the width.
                    .id(columnWidth)
                    .frame(width: columnWidth, height: Self.gridHeight)
                    .offset(x: Self.gutter)
                }
                .frame(width: geometry.size.width, height: Self.gridHeight, alignment: .topLeading)
                .padding(.vertical, 8)
            }
            .scrollPosition($position)
            // Also stops the sideways scrolling inside.
            .scrollDisabled(drag != nil)
            .onScrollGeometryChange(for: Visible.self) { scroll in
                Visible(
                    top: scroll.contentOffset.y + scroll.contentInsets.top,
                    height: scroll.containerSize.height - scroll.contentInsets.top - scroll.contentInsets.bottom
                )
            } action: { _, new in
                visible = new
            }
            .task(id: drag != nil) {
                if drag != nil { await scrollNearEdges() }
            }
            .sensoryFeedback(.selection, trigger: landing) { old, new in old != nil && new != nil }
        }
        .sensoryFeedback(.impact, trigger: drag != nil) { _, isDragging in isDragging }
    }

    // MARK: Dragging

    private func handle(_ phase: HoldAndDrag.Phase, _ point: CGPoint, _ occurrence: PlannedOccurrence) {
        switch phase {
        case .began:
            let task = occurrence.task
            let height = CGFloat(max(task.durationMinutes, CalendarLayout.minimumVisibleMinutes))
            let bottom = CGFloat(task.startMinute) + height
            // The lower edge resizes. Short tasks keep most of their height for moving.
            drag = ActiveDrag(
                occurrence: occurrence, isResizing: point.y > bottom - min(20, height * 0.4),
                start: point, current: point
            )
        case .moved:
            drag?.current = point
        case .ended:
            guard var finished = drag else { return }
            finished.current = point
            let landing = self.landing(for: finished)
            drag = nil
            var task = occurrence.editable
            task.startMinute = landing.startMinute
            task.durationMinutes = landing.durationMinutes
            onDrop(task, occurrence)
        case .cancelled:
            drag = nil
        }
    }

    private func landing(for drag: ActiveDrag) -> Landing {
        let task = drag.occurrence.task
        let minutes = Double(drag.current.y - drag.start.y)
        if drag.isResizing {
            return Landing(
                startMinute: task.startMinute,
                durationMinutes: DragRules.resizedDuration(of: task, by: minutes)
            )
        }
        return Landing(
            startMinute: DragRules.movedStart(of: task, by: minutes),
            durationMinutes: task.durationMinutes
        )
    }

    /// Scrolls while a task is held near the top or bottom.
    private func scrollNearEdges() async {
        while !Task.isCancelled, let point = drag?.current {
            // The grid sits 8 points below the top of the scrolling content.
            let fingerY = point.y + 8 - visible.top
            let step: CGFloat = fingerY < 36 ? -5 : fingerY > visible.height - 36 ? 5 : 0
            let limit = max(0, Self.gridHeight + 16 - visible.height)
            let top = min(max(visible.top + step, 0), limit)
            if step != 0, top != visible.top {
                drag?.current.y += top - visible.top
                visible.top = top
                position.scrollTo(y: top)
            }
            try? await Task.sleep(for: .milliseconds(16))
        }
    }
}

/// Kept apart so the labels are not made again whenever the day changes.
private struct HourLines: View {
    @Environment(PlannerModel.self) private var model

    var body: some View {
        ForEach(0..<24, id: \.self) { hour in
            HStack(spacing: 6) {
                Text(hour == 0 ? "" : model.clock.date(LocalClock.plainDay, minute: hour * 60)
                    .formatted(.dateTime.hour()))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: DayGrid.gutter - 6, alignment: .trailing)
                Rectangle()
                    .fill(Color(.separator))
                    .frame(height: 0.5)
            }
            .frame(height: 14)
            .offset(y: CGFloat(hour) * DayGrid.hourHeight - 7)
        }
        // The hours have a fixed width. Larger text would be cut off.
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityHidden(true)
    }
}

/// One day's tasks.
private struct DayColumn: View {
    let day: Day
    let width: CGFloat
    let draggedID: OccurrenceKey?
    let landing: DayGrid.Landing?
    let onOpen: (PlannedOccurrence) -> Void
    let onCreate: (Int) -> Void
    let onHold: (HoldAndDrag.Phase, CGPoint, PlannedOccurrence) -> Void

    @Environment(PlannerModel.self) private var model

    var body: some View {
        ZStack(alignment: .topLeading) {
            emptySpace
            ForEach(CalendarLayout.place(model.state.occurrences(on: day))) { placed in
                block(placed, columnWidth: width)
            }
            nowLine
        }
        .frame(width: width, height: DayGrid.gridHeight, alignment: .topLeading)
        .coordinateSpace(.named(DayGrid.space))
    }

    private var emptySpace: some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture { point in
                let halfHour = Int(point.y / DayGrid.hourHeight * 2)
                onCreate(min(max(halfHour, 0), 46) * 30)
            }
            .accessibilityHidden(true)
    }

    @ViewBuilder private var nowLine: some View {
        if day == model.today {
            HStack(spacing: 0) {
                Circle().fill(.red).frame(width: 8, height: 8)
                Rectangle().fill(.red).frame(height: 2)
            }
            .offset(y: CGFloat(model.clock.minute(of: model.now)) - 4)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func block(_ placed: PlacedOccurrence, columnWidth: CGFloat) -> some View {
        let occurrence = placed.occurrence
        let isDragged = landing != nil && draggedID == occurrence.id
        let place = isDragged ? landing! : DayGrid.Landing(
            startMinute: occurrence.task.startMinute, durationMinutes: occurrence.task.durationMinutes
        )
        let width = columnWidth / CGFloat(placed.columnCount)
        let height = CGFloat(max(place.durationMinutes, CalendarLayout.minimumVisibleMinutes))
        return TaskBlock(
            occurrence: occurrence, startMinute: place.startMinute, durationMinutes: place.durationMinutes,
            isDragged: isDragged,
            onOpen: { onOpen(occurrence) },
            onToggleDone: { model.toggleDone(occurrence) },
            hold: HoldAndDrag(coordinateSpace: DayGrid.space) { phase, point in
                onHold(phase, point, occurrence)
            }
        )
        // One minute is one point, so blocks cannot grow. The week list and the editor show text at any size.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .frame(width: max(0, width - 3), height: height - 2)
        .offset(
            x: CGFloat(placed.column) * width + 1,
            y: CGFloat(place.startMinute)
        )
        .zIndex(isDragged ? 1 : 0)
    }
}
