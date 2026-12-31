import PlannerCore
import SwiftUI

struct TaskBlock: View {
    let occurrence: PlannedOccurrence
    /// These differ from the task's own while it is being dragged.
    let startMinute: Int
    let durationMinutes: Int
    let isDragged: Bool
    let onOpen: () -> Void
    let onToggleDone: () -> Void
    let hold: HoldAndDrag

    @Environment(PlannerModel.self) private var model
    @State private var checks = 0
    // How tall the two kinds of line are at the chosen text size.
    @ScaledMetric(relativeTo: .subheadline) private var titleLine: CGFloat = 20
    @ScaledMetric(relativeTo: .caption) private var timeLine: CGFloat = 16

    private var task: PlannedTask { occurrence.task }
    private var color: TaskColor { .at(task.colorIndex) }

    /// One minute is one point.
    private var showsTime: Bool { CGFloat(durationMinutes) >= titleLine + timeLine + 3 }
    private var titleLines: Int { CGFloat(durationMinutes) >= titleLine * 2 + timeLine + 3 ? 2 : 1 }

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
            .overlay(alignment: .topTrailing) { checkButton }
    }

    private var content: some View {
        RoundedRectangle(cornerRadius: 7)
            .fill(color.fill.opacity(isFaded ? 0.5 : 1))
            // Solid underneath, so the hour lines do not run through a finished task.
            .background(RoundedRectangle(cornerRadius: 7).fill(Color(.systemBackground)))
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(task.title)
                        .font(.subheadline.weight(.semibold))
                        .strikethrough(occurrence.isDone)
                        .lineLimit(titleLines)
                    if showsTime {
                        Text(timeText + (task.repeats ? ", repeats" : ""))
                            .font(.caption)
                            .lineLimit(1)
                    }
                }
                .foregroundStyle(color.ink.opacity(isFaded ? 0.75 : 1))
                .padding(.vertical, durationMinutes < 30 ? 0 : 4)
                .padding(.leading, 8)
                .padding(.trailing, 34)
            }
            .overlay(alignment: .bottom) {
                // Shows where to hold to change the length.
                if durationMinutes >= 45 {
                    Capsule().fill(color.ink.opacity(0.4)).frame(width: 24, height: 3).padding(.bottom, 4)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 7))
            .shadow(color: .black.opacity(isDragged ? 0.3 : 0), radius: 8, y: 4)
    }

    /// Finished tasks step back, but their words stay readable.
    private var isFaded: Bool { occurrence.isDone && !isDragged }

    private var checkButton: some View {
        Button {
            checks += 1
            onToggleDone()
        } label: {
            Image(systemName: occurrence.isDone ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(color.ink)
                .frame(width: 36, height: min(36, CGFloat(max(durationMinutes, 20)) - 2))
                .contentTransition(.symbolEffect(.replace))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.impact(weight: .light), trigger: checks)
        .accessibilityLabel("\(doneLabel): \(task.title)")
    }

    private var doneLabel: String { occurrence.isDone ? "Mark not done" : "Mark done" }

    private var timeText: String {
        "\(model.clock.timeText(startMinute)) to \(model.clock.timeText(startMinute + durationMinutes))"
    }

    private var accessibilityText: String {
        var parts = [task.title, timeText]
        if task.repeats { parts.append("repeats") }
        if occurrence.isDone { parts.append("done") }
        return parts.joined(separator: ", ")
    }
}
