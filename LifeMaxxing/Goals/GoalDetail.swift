import PlannerCore
import SwiftUI

struct GoalDetail: View {
    let id: Goal.ID
    let onRescue: (Goal) -> Void

    @Environment(PlannerModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let goal = model.state.goals[id] {
            GoalPage(goal: goal, onRescue: { onRescue(goal) }, onDelete: {
                if model.deleteGoal(id) { dismiss() }
            })
        } else {
            // Undoing "Goal set" leads here.
            ContentUnavailableView("This goal was removed", systemImage: "flag.slash")
        }
    }
}

private struct GoalPage: View {
    private enum Sheet: Identifiable {
        case progress, why
        var id: Self { self }
    }

    let goal: Goal
    let onRescue: () -> Void
    let onDelete: () -> Void

    @Environment(PlannerModel.self) private var model
    @State private var sheet: Sheet?
    @State private var viewed: MediaItem?
    @State private var isRenaming = false
    @State private var newTitle = ""
    @State private var isAskingDelete = false
    @State private var removing: ProgressEntry?

    var body: some View {
        let report = goal.report(at: model.now)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if report.status.needsDecision { DecisionBanner(goal: goal, onTap: onRescue) }
                if let why = goal.why {
                    ClipPlayer(url: MediaStore.url(for: why))
                        .frame(height: 320)
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                        .accessibilityLabel("Your why video")
                }
                summary(report)
                PaceChart(goal: goal, now: model.now)
                if goal.state == .active {
                    Button { sheet = .progress } label: {
                        Text("Log progress").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                }
                GoalHistory(goal: goal, onView: { viewed = $0 }, onRemove: { removing = $0 })
            }
            .padding(16)
            // Room for the Undo message.
            .padding(.bottom, 56)
        }
        .navigationTitle(goal.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("More", systemImage: "ellipsis") {
                    Button("Rename", systemImage: "pencil") {
                        newTitle = goal.title
                        isRenaming = true
                    }
                    Button("Record a new why", systemImage: "video") { sheet = .why }
                    Button("Delete goal", systemImage: "trash", role: .destructive) { isAskingDelete = true }
                }
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .progress: ProgressEditor(goal: goal)
            case .why: NewWhySheet(goal: goal)
            }
        }
        .fullScreenCover(item: $viewed) { MediaViewer(item: $0) }
        .alert("Rename goal", isPresented: $isRenaming) {
            TextField("Goal", text: $newTitle)
            Button("Save", action: rename)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Delete this goal, its videos and its history?", isPresented: $isAskingDelete, titleVisibility: .visible
        ) {
            Button("Delete goal", role: .destructive, action: onDelete)
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(
            "Remove this progress and its proof?", isPresented: isAskingRemove, titleVisibility: .visible,
            presenting: removing
        ) { entry in
            Button("Remove", role: .destructive) {
                var changed = goal
                changed.removeEntry(entry.id)
                model.saveGoal(changed, message: "Progress removed")
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Not saved", isPresented: isShowingError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.errorMessage ?? "")
        }
    }

    private func summary(_ report: PaceReport) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("\(goal.currentValue.goalText) of \(goal.amount(goal.target))").font(.title2.bold())
            StatusLabel(report: report)
            if goal.state == .active {
                Text(advice(report)).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func advice(_ report: PaceReport) -> String {
        let deadline = model.clock.text(
            model.clock.day(of: goal.deadline), .dateTime.weekday(.abbreviated).month(.abbreviated).day().year()
        )
        if report.status == .overdue { return "The deadline was \(deadline)." }
        let left = abs(goal.target - goal.currentValue)
        // Under a week, a weekly rate would be more than what is left.
        let need = report.daysLeft < 7
            ? "You have \(goal.amount(left)) to go"
            : "You need \(goal.amount(abs(report.neededPerWeek))) a week to finish"
        return "Expected today: \(goal.amount(report.expectedValue)). \(need) by \(deadline)."
    }

    private func rename() {
        let title = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title != goal.title else { return }
        var changed = goal
        changed.title = title
        model.saveGoal(changed, message: "Goal renamed")
    }

    private var isAskingRemove: Binding<Bool> {
        Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
    }

    private var isShowingError: Binding<Bool> {
        // An open sheet shows the error itself.
        Binding(get: { model.errorMessage != nil && sheet == nil }, set: { if !$0 { model.errorMessage = nil } })
    }
}

private struct GoalHistory: View {
    private enum Event: Identifiable {
        case progress(ProgressEntry, change: Double)
        case decision(GoalDecision)
        case why(MediaItem)
        case start(Date)

        var id: String {
            switch self {
            case .progress(let entry, _): return entry.id.uuidString
            case .decision(let decision): return decision.id.uuidString
            case .why(let item): return item.id.uuidString
            case .start: return "start"
            }
        }

        var date: Date {
            switch self {
            case .progress(let entry, _): return entry.date
            case .decision(let decision): return decision.date
            case .why(let item): return item.addedAt
            case .start(let date): return date
            }
        }
    }

    let goal: Goal
    let onView: (MediaItem) -> Void
    let onRemove: (ProgressEntry) -> Void

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("History").font(.headline).accessibilityAddTraits(.isHeader)
            ForEach(events) { event in
                row(event)
                Divider()
            }
        }
    }

    /// Newest first. The first why belongs to the start, so it has no row of its own.
    private var events: [Event] {
        var totals = [goal.startValue] + goal.entries.map(\.total)
        totals.removeLast()
        let progress = zip(goal.entries, totals).map { Event.progress($0, change: $0.total - $1) }
        let whys = goal.whys.dropFirst().map(Event.why)
        let decisions = goal.decisions.map(Event.decision)
        return (progress + whys + decisions).sorted { $0.date > $1.date } + [.start(goal.startDate)]
    }

    @ViewBuilder private func row(_ event: Event) -> some View {
        switch event {
        case .progress(let entry, let change):
            row(
                title: "\(goal.amount(entry.total)) (\(change < 0 ? "−" : "+")\(abs(change).goalText))",
                date: entry.date, note: entry.note, media: entry.proof, label: "Proof"
            )
            .overlay(alignment: .topTrailing) {
                Menu {
                    Button("Remove", systemImage: "trash", role: .destructive) { onRemove(entry) }
                } label: {
                    Image(systemName: "ellipsis")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("More for \(goal.amount(entry.total))")
            }
        case .decision(let decision):
            row(title: title(of: decision), date: decision.date, note: decision.note, media: nil, label: "")
        case .why(let item):
            row(title: "Recorded a new why", date: item.addedAt, note: "", media: item, label: "Why video")
        case .start(let date):
            row(
                title: "Goal set: \(goal.amount(goal.originalTarget))", date: date, note: "",
                media: goal.whys.first, label: "First why video"
            )
        }
    }

    private func title(of decision: GoalDecision) -> String {
        switch decision.choice {
        case .recommit: return "Recommitted"
        case .shrink: return "Shrank the goal: \(decision.oldTarget.goalText) to \(goal.amount(decision.newTarget))"
        case .drop: return "Dropped the goal"
        }
    }

    private func row(title: String, date: Date, note: String, media: MediaItem?, label: String) -> some View {
        // Beside a picture, the largest text would have only a few letters a line.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return layout {
            if let media {
                Button { onView(media) } label: {
                    MediaThumbnail(url: MediaStore.url(for: media), kind: media.kind)
                        .frame(width: 72, height: 72)
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(label)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold)).padding(.trailing, 40)
                Text(date, format: .dateTime.weekday().month().day().year().hour().minute())
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                if !note.isEmpty { Text(note) }
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .topLeading)
        }
    }
}
