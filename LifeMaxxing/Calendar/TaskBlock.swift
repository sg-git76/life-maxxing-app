import PlannerCore
import SwiftUI

struct TaskBlock: View {
    let occurrence: PlannedOccurrence
    /// These differ from the task's own while it is being dragged.
    let startMinute: Int
    let durationMinutes: Int
    let isCompact: Bool
    let isDragged: Bool
    let onOpen: () -> Void
    let onToggleDone: () -> Void
    let hold: HoldAndDrag

    @Environment(PlannerModel.self) private var model

    private var task: PlannedTask { occurrence.task }
    private var color: TaskColor { .at(task.colorIndex) }

    var body: some View {
        content
            .contentShape(Rectangle())
            .onTapGesture(perform: onOpen)
            .gesture(hold)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityText)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onOpen() }
            .accessibilityAction(named: doneLabel) { onToggleDone() }
            .accessibilityIdentifier("task.\(task.title)")
            .overlay(alignment: .topTrailing) {
                if !isCompact { checkButton }
            }
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var content: some View {
        RoundedRectangle(cornerRadius: isCompact ? 4 : 7)
            .fill(color.fill)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(task.title)
                        .font(isCompact ? .caption2.weight(.semibold) : .subheadline.weight(.semibold))
                        .strikethrough(occurrence.isDone)
                        .lineLimit(isCompact ? 4 : durationMinutes >= 60 ? 2 : 1)
                    if !isCompact, durationMinutes >= 40 {
                        Text(timeText + (task.repeats ? ", repeats" : ""))
                            .font(.caption)
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(color.ink)
                .padding(.vertical, durationMinutes < 30 ? 0 : 4)
                .padding(.leading, isCompact ? 3 : 8)
                .padding(.trailing, isCompact ? 1 : 34)
            }
            .overlay(alignment: .bottom) {
                // Shows where to hold to change the length.
                if !isCompact, durationMinutes >= 45 {
                    Capsule().fill(color.ink.opacity(0.4)).frame(width: 24, height: 3).padding(.bottom, 4)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: isCompact ? 4 : 7))
            .opacity(occurrence.isDone && !isDragged ? 0.55 : 1)
            .shadow(color: .black.opacity(isDragged ? 0.3 : 0), radius: 8, y: 4)
    }

    private var checkButton: some View {
        Button(action: onToggleDone) {
            Image(systemName: occurrence.isDone ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(color.ink)
                .frame(width: 36, height: min(36, CGFloat(max(durationMinutes, 20)) - 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(doneLabel): \(task.title)")
    }

    private var doneLabel: String { occurrence.isDone ? "Mark not done" : "Mark done" }

    private var timeText: String {
        "\(model.clock.timeText(startMinute)) to \(model.clock.timeText(startMinute + durationMinutes))"
    }

    private var accessibilityText: String {
        var parts = [task.title, timeText]
        if isCompact { parts.append(model.clock.text(occurrence.day, .dateTime.weekday(.wide).month(.wide).day())) }
        if task.repeats { parts.append("repeats") }
        if occurrence.isDone { parts.append("done") }
        return parts.joined(separator: ", ")
    }
}
