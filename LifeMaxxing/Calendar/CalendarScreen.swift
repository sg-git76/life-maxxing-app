import PlannerCore
import SwiftUI

struct CalendarScreen: View {
    private enum Mode: String, CaseIterable {
        case day = "Day", week = "Week"
    }

    private struct DroppedEdit {
        let task: PlannedTask
        let day: Day
    }

    @Environment(PlannerModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var mode = Mode.day
    /// Nil follows today, so the app opens on the right day after midnight.
    @State private var chosenDay: Day?
    @State private var editor: EditorTarget?
    @State private var dropped: DroppedEdit?

    private var day: Day { chosenDay ?? model.today }
    private var weekStart: Day { day.startOfWeek(firstWeekday: .first) }

    var body: some View {
        VStack(spacing: 0) {
            header
            Picker("View", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            strip
            Divider()
            content
        }
        .overlay(alignment: .bottom) { ToastView() }
        .sheet(item: $editor) { target in
            TaskEditor(target: target) { show($0) }
        }
        .confirmationDialog(
            "Change repeating task", isPresented: isChoosingScope, titleVisibility: .visible, presenting: dropped
        ) { edit in
            ForEach(EditScope.allCases, id: \.self) { scope in
                Button(scope.label) { model.edit(edit.task, on: edit.day, scope: scope) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Not saved", isPresented: isShowingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
        .onChange(of: model.requestedDay, initial: true) { _, day in
            guard let day else { return }
            show(day)
            mode = .day
            model.requestedDay = nil
        }
        .task(id: scenePhase) {
            while !Task.isCancelled, scenePhase == .active {
                model.updateNow()
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            Text(title)
                .font(.title2.bold())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("calendar.title")
            Spacer(minLength: 8)
            Button("Today") { chosenDay = nil }
            headerButton("chevron.left", mode == .day ? "Previous day" : "Previous week") { move(-1) }
            headerButton("chevron.right", mode == .day ? "Next day" : "Next week") { move(1) }
            headerButton("plus", "New task") { editor = .new(day: day, startMinute: 540) }
        }
        .padding(.leading, 16)
        .padding(.trailing, 6)
        .frame(minHeight: 48)
    }

    private func headerButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 40, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
    }

    private var title: String {
        mode == .day
            ? model.clock.text(day, .dateTime.weekday(.abbreviated).month(.abbreviated).day())
            : model.clock.text(day, .dateTime.month(.wide).year())
    }

    // Day and Week both stay ready, so switching only fades between them.

    private var strip: some View {
        ZStack {
            CalendarStrip(selection: day, step: 1, itemWidth: 56, onSelect: show) { item, isSelected in
                DayStripItem(day: item, isToday: item == model.today, isSelected: isSelected)
            }
            .modifier(Shown(isShown: mode == .day))
            CalendarStrip(selection: weekStart, step: 7, itemWidth: 148, onSelect: showWeek) { start, isSelected in
                WeekStripItem(
                    start: start, isThisWeek: start == model.today.startOfWeek(firstWeekday: .first),
                    isSelected: isSelected
                )
            }
            .modifier(Shown(isShown: mode == .week))
        }
    }

    private var content: some View {
        ZStack {
            DayGrid(
                day: day,
                firstHour: max(0, model.clock.minute(of: model.now) / 60 - 1),
                onOpen: { editor = .existing($0) },
                onCreate: { editor = .new(day: $0, startMinute: $1) },
                onDrop: drop,
                onShowDay: show
            )
            .modifier(Shown(isShown: mode == .day))
            GeometryReader { geometry in
                // The width can be 0 for a moment while the screen is first laid out.
                let width = max(1, geometry.size.width)
                SnapScroller(
                    selection: weekStart, step: 7, itemWidth: width, viewportWidth: width,
                    behavior: .pages, onSelect: showWeek
                ) { start, _ in
                    WeekList(
                        days: (0..<7).map(start.adding),
                        onOpen: { editor = .existing($0) },
                        onCreate: { editor = .new(day: $0, startMinute: 540) },
                        onShowDay: {
                            show($0)
                            mode = .day
                        },
                        onDrop: drop
                    )
                    .frame(height: geometry.size.height)
                }
                // Positions depend on the width.
                .id(width)
            }
            .modifier(Shown(isShown: mode == .week))
        }
    }

    private var isChoosingScope: Binding<Bool> {
        Binding(get: { dropped != nil }, set: { if !$0 { dropped = nil } })
    }

    private var isShowingError: Binding<Bool> {
        // While the editor is open it shows the error itself.
        Binding(get: { model.errorMessage != nil && editor == nil }, set: { if !$0 { model.errorMessage = nil } })
    }

    private func move(_ direction: Int) {
        show(day.adding(direction * (mode == .day ? 1 : 7)))
    }

    private func show(_ newDay: Day) {
        chosenDay = newDay == model.today ? nil : newDay
    }

    /// Keeps the same weekday, so switching to Day stays predictable.
    private func showWeek(_ start: Day) {
        show(day.adding(start.number - weekStart.number))
    }

    private func drop(_ task: PlannedTask, from occurrence: PlannedOccurrence) {
        guard task != occurrence.editable else { return }
        if task.repeats {
            dropped = DroppedEdit(task: task, day: occurrence.day)
        } else {
            model.edit(task, on: occurrence.day, scope: .all)
        }
    }
}

/// Fades a view out and makes it untouchable, without throwing it away.
private struct Shown: ViewModifier {
    let isShown: Bool

    func body(content: Content) -> some View {
        content
            .opacity(isShown ? 1 : 0)
            .animation(.easeInOut(duration: 0.2), value: isShown)
            .allowsHitTesting(isShown)
            .accessibilityHidden(!isShown)
    }
}

private struct ToastView: View {
    @Environment(PlannerModel.self) private var model

    var body: some View {
        if let toast = model.toast {
            HStack {
                Text(toast.text)
                Spacer()
                Button("Undo") { model.undo() }
                    .fontWeight(.semibold)
                    .frame(minHeight: 44)
            }
            .foregroundStyle(Color(.systemBackground))
            .padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary))
            .padding(12)
            .task(id: toast.id) {
                AccessibilityNotification.Announcement(toast.text).post()
                try? await Task.sleep(for: .seconds(6))
                if !Task.isCancelled { model.dismissToast(toast.id) }
            }
        }
    }
}
