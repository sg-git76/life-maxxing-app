import PlannerCore
import SwiftUI

/// The seven days of a week, each with its tasks. Hold a task to drag it to another day.
struct WeekList: View {
    let days: [Day]
    let onOpen: (PlannedOccurrence) -> Void
    let onCreate: (Day) -> Void
    let onShowDay: (Day) -> Void
    let onDrop: (PlannedTask, PlannedOccurrence) -> Void

    @Environment(PlannerModel.self) private var model
    @State private var targetDay: Day?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                ForEach(days, id: \.self) { day in
                    row(day)
                    Divider()
                }
            }
            .padding(.bottom, 16)
        }
    }

    private func row(_ day: Day) -> some View {
        let occurrences = model.state.occurrences(on: day)
        return HStack(alignment: .top, spacing: 8) {
            dayButton(day)
            VStack(spacing: 6) {
                ForEach(occurrences) { occurrence in
                    WeekTaskRow(
                        occurrence: occurrence,
                        onOpen: { onOpen(occurrence) },
                        onToggleDone: { model.toggleDone(occurrence) }
                    )
                    .draggable(Self.dragText(occurrence))
                }
                if occurrences.isEmpty {
                    Text("No tasks")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            }
            Button { onCreate(day) } label: {
                Image(systemName: "plus")
                    .foregroundStyle(.secondary)
                    .frame(width: 40, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("New task on \(fullName(day))")
        }
        .padding(.leading, 8)
        .padding(.vertical, 8)
        .frame(minHeight: 72, alignment: .top)
        .background(targetDay == day ? Color.accentColor.opacity(0.15) : Color.clear)
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ in
            drop(items, on: day)
        } isTargeted: { isTargeted in
            if isTargeted { targetDay = day } else if targetDay == day { targetDay = nil }
        }
    }

    private func dayButton(_ day: Day) -> some View {
        let isToday = day == model.today
        return Button { onShowDay(day) } label: {
            VStack(spacing: 1) {
                Text(model.clock.text(day, .dateTime.weekday(.abbreviated)))
                    .font(.caption)
                    .foregroundStyle(isToday ? Color.red : Color.secondary)
                Text(String(day.parts.day))
                    .font(.title3.weight(isToday ? .bold : .medium))
                    .foregroundStyle(isToday ? Color.red : Color.primary)
            }
            .frame(width: 48)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityLabel(fullName(day))
        .accessibilityHint("Opens this day")
    }

    private func fullName(_ day: Day) -> String {
        model.clock.text(day, .dateTime.weekday(.wide).month(.wide).day())
    }

    private func drop(_ items: [String], on day: Day) -> Bool {
        guard let text = items.first,
              let occurrence = days.lazy.flatMap({ model.state.occurrences(on: $0) })
                  .first(where: { Self.dragText($0) == text }),
              occurrence.day != day else { return false }
        var task = occurrence.editable
        task.recurrence.firstDay = day
        onDrop(task, occurrence)
        return true
    }

    private static func dragText(_ occurrence: PlannedOccurrence) -> String {
        "\(occurrence.task.id.uuidString) \(occurrence.day.key)"
    }
}

private struct WeekTaskRow: View {
    let occurrence: PlannedOccurrence
    let onOpen: () -> Void
    let onToggleDone: () -> Void

    @Environment(PlannerModel.self) private var model

    private var task: PlannedTask { occurrence.task }
    private var color: TaskColor { .at(task.colorIndex) }
    private var doneLabel: String { occurrence.isDone ? "Mark not done" : "Mark done" }
    private var timeText: String {
        "\(model.clock.timeText(task.startMinute)) to \(model.clock.timeText(task.endMinute))"
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 1) {
                Text(task.title)
                    .font(.subheadline.weight(.semibold))
                    .strikethrough(occurrence.isDone)
                    .lineLimit(2)
                Text(timeText + (task.repeats ? ", repeats" : ""))
                    .font(.caption)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 10)
            .padding(.vertical, 5)
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpen)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onOpen() }
            .accessibilityIdentifier("task.\(task.title)")
            Button(action: onToggleDone) {
                Image(systemName: occurrence.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18, weight: .medium))
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(doneLabel): \(task.title)")
        }
        .foregroundStyle(color.ink)
        .background(RoundedRectangle(cornerRadius: 8).fill(color.fill))
        .opacity(occurrence.isDone ? 0.55 : 1)
    }

    private var accessibilityText: String {
        var parts = [task.title, timeText, model.clock.text(occurrence.day, .dateTime.weekday(.wide).month(.wide).day())]
        if task.repeats { parts.append("repeats") }
        if occurrence.isDone { parts.append("done") }
        return parts.joined(separator: ", ")
    }
}
