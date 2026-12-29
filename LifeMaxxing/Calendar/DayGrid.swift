import PlannerCore
import SwiftUI

/// A scrolling 24-hour grid for one day.
struct DayGrid: View {
    static let gutter: CGFloat = 48
    /// One point for each minute.
    static let hourHeight: CGFloat = 60
    private static let gridHeight = hourHeight * 24
    private static let space = "calendar.grid"

    private struct ActiveDrag {
        let occurrence: PlannedOccurrence
        let isResizing: Bool
        let start: CGPoint
        var current: CGPoint
    }

    /// Where the dragged task would land.
    private struct Landing: Equatable {
        var startMinute: Int
        var durationMinutes: Int
    }

    let day: Day
    let onOpen: (PlannedOccurrence) -> Void
    let onCreate: (Int) -> Void
    let onDrop: (PlannedTask, PlannedOccurrence) -> Void

    @Environment(PlannerModel.self) private var model
    @State private var position = ScrollPosition(edge: .top)
    @State private var hasScrolled = false
    @State private var visible = Visible()
    @State private var drag: ActiveDrag?

    private struct Visible: Equatable {
        var top: CGFloat = 0
        var height: CGFloat = 0
    }

    var body: some View {
        GeometryReader { geometry in
            let columnWidth = max(0, geometry.size.width - Self.gutter)
            ScrollView {
                grid(columnWidth: columnWidth)
                    .frame(width: geometry.size.width, height: Self.gridHeight, alignment: .topLeading)
                    .coordinateSpace(.named(Self.space))
                    .padding(.vertical, 8)
            }
            .scrollPosition($position)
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
        }
        .onAppear {
            guard !hasScrolled else { return }
            hasScrolled = true
            let hour = day == model.today ? max(0, model.clock.minute(of: model.now) / 60 - 1) : 7
            position.scrollTo(y: CGFloat(hour) * Self.hourHeight)
        }
        .sensoryFeedback(.impact, trigger: drag != nil) { _, isDragging in isDragging }
    }

    private func grid(columnWidth: CGFloat) -> some View {
        let landing = drag.map { self.landing(for: $0) }
        return ZStack(alignment: .topLeading) {
            hourLines
            emptySpace
                .frame(width: columnWidth, height: Self.gridHeight)
                .offset(x: Self.gutter)
            ForEach(CalendarLayout.place(model.state.occurrences(on: day))) { placed in
                block(placed, landing: landing, columnWidth: columnWidth)
            }
            nowLine
        }
        .sensoryFeedback(.selection, trigger: landing) { old, new in old != nil && new != nil }
    }

    private var hourLines: some View {
        ForEach(0..<24, id: \.self) { hour in
            HStack(spacing: 6) {
                Text(hour == 0 ? "" : model.clock.date(LocalClock.plainDay, minute: hour * 60)
                    .formatted(.dateTime.hour()))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: Self.gutter - 6, alignment: .trailing)
                Rectangle()
                    .fill(Color(.separator))
                    .frame(height: 0.5)
            }
            .frame(height: 14)
            .offset(y: CGFloat(hour) * Self.hourHeight - 7)
        }
        .accessibilityHidden(true)
    }

    private var emptySpace: some View {
        Color.clear
            .contentShape(Rectangle())
            .onTapGesture { point in
                let halfHour = Int(point.y / Self.hourHeight * 2)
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
            .padding(.leading, Self.gutter - 4)
            .offset(y: CGFloat(model.clock.minute(of: model.now)) - 4)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }

    private func block(_ placed: PlacedOccurrence, landing: Landing?, columnWidth: CGFloat) -> some View {
        let occurrence = placed.occurrence
        let isDragged = drag?.occurrence.id == occurrence.id
        let place = isDragged && landing != nil ? landing! : Landing(
            startMinute: occurrence.task.startMinute, durationMinutes: occurrence.task.durationMinutes
        )
        let width = columnWidth / CGFloat(placed.columnCount)
        let height = CGFloat(max(place.durationMinutes, CalendarLayout.minimumVisibleMinutes))
        return TaskBlock(
            occurrence: occurrence, startMinute: place.startMinute, durationMinutes: place.durationMinutes,
            isDragged: isDragged,
            onOpen: { if drag == nil { onOpen(occurrence) } },
            onToggleDone: { model.toggleDone(occurrence) },
            hold: HoldAndDrag(coordinateSpace: Self.space) { phase, point in
                handle(phase, at: point, on: occurrence)
            }
        )
        .frame(width: max(0, width - 3), height: height - 2)
        .offset(
            x: Self.gutter + CGFloat(placed.column) * width + 1,
            y: CGFloat(place.startMinute)
        )
        .zIndex(isDragged ? 1 : 0)
    }

    // MARK: Dragging

    private func handle(_ phase: HoldAndDrag.Phase, at point: CGPoint, on occurrence: PlannedOccurrence) {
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
