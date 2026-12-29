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
    private var week: [Day] {
        let start = day.startOfWeek(firstWeekday: .first)
        return (0..<7).map(start.adding)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Picker("View", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { Text($0.rawValue) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            dayStrip
            Divider()
            DayGrid(
                days: mode == .day ? [day] : week,
                onOpen: { editor = .existing($0) },
                onCreate: { editor = .new(day: $0, startMinute: $1) },
                onDrop: drop
            )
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

    private var dayStrip: some View {
        HStack(spacing: 0) {
            // In week view each day sits above its column.
            if mode == .week { Color.clear.frame(width: DayGrid.gutter, height: 1) }
            ForEach(week, id: \.self) { item in
                let isToday = item == model.today
                let isSelected = item == day && mode == .day
                Button {
                    show(item)
                    mode = .day
                } label: {
                    VStack(spacing: 3) {
                        Text(item.weekday.letter)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(String(item.parts.day))
                            .font(.callout.weight(isToday || isSelected ? .bold : .regular))
                            .foregroundStyle(isSelected ? Color(.systemBackground) : isToday ? Color.red : Color.primary)
                            .frame(width: 32, height: 32)
                            .background(Circle().fill(isSelected ? Color.primary : Color.clear))
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.clock.text(item, .dateTime.weekday(.wide).month(.wide).day()))
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.horizontal, mode == .day ? 8 : 0)
        .padding(.vertical, 8)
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

    private func drop(_ task: PlannedTask, from occurrence: PlannedOccurrence) {
        guard task != occurrence.editable else { return }
        if task.repeats {
            dropped = DroppedEdit(task: task, day: occurrence.day)
        } else {
            model.edit(task, on: occurrence.day, scope: .all)
        }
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
