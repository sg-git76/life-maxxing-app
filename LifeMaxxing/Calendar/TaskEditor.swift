import PlannerCore
import SwiftUI

enum EditorTarget: Identifiable {
    case new(day: Day, startMinute: Int)
    case existing(PlannedOccurrence)

    var id: String {
        switch self {
        case .new(let day, let minute): return "new.\(day.key).\(minute)"
        case .existing(let occurrence): return "\(occurrence.task.id).\(occurrence.day.key)"
        }
    }
}

struct TaskEditor: View {
    private enum RepeatChoice: String, CaseIterable {
        case never = "Never", daily = "Every day", weekdays = "Every weekday", weekly = "Chosen days"
    }

    private enum ScopeQuestion: Identifiable {
        case save, delete
        var id: Self { self }
    }

    private struct LeadChoice: Identifiable {
        let id: Int?
        let label: String
    }

    private static let leadChoices = [
        LeadChoice(id: nil, label: "None"), LeadChoice(id: 0, label: "At start"),
        LeadChoice(id: 5, label: "5 min before"), LeadChoice(id: 10, label: "10 min before"),
        LeadChoice(id: 30, label: "30 min before"), LeadChoice(id: 60, label: "1 hour before"),
    ]

    @Environment(PlannerModel.self) private var model
    @Environment(ReminderScheduler.self) private var scheduler
    @Environment(\.dismiss) private var dismiss

    private let occurrence: PlannedOccurrence?
    private let original: PlannedTask
    private let onSaved: (Day) -> Void

    @State private var task: PlannedTask
    @State private var weekdays: Set<Weekday>
    @State private var problem: TaskProblem?
    @State private var question: ScopeQuestion?
    @State private var isAskingDiscard = false
    @FocusState private var isTitleFocused: Bool

    init(target: EditorTarget, onSaved: @escaping (Day) -> Void) {
        let task: PlannedTask
        switch target {
        case .new(let day, let startMinute):
            occurrence = nil
            task = PlannedTask(
                title: "", recurrence: Recurrence(firstDay: day, rule: .never),
                startMinute: startMinute, durationMinutes: 60, leadMinutes: 10
            )
        case .existing(let existing):
            occurrence = existing
            task = existing.editable
        }
        original = task
        self.onSaved = onSaved
        _task = State(initialValue: task)
        if case .weekly(let days) = task.recurrence.rule {
            _weekdays = State(initialValue: days)
        } else {
            _weekdays = State(initialValue: [task.recurrence.firstDay.weekday])
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                titleSection
                timeSection
                repeatSection
                reminderSection
                colorSection
                Section("Notes") {
                    TextField("Notes", text: $task.notes, axis: .vertical).lineLimit(3...8)
                }
                if let occurrence { existingSection(occurrence) }
            }
            .navigationTitle(occurrence == nil ? "New task" : "Edit task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if task == original { dismiss() } else { isAskingDiscard = true }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                }
            }
            .confirmationDialog(
                question == .delete ? "Delete repeating task" : "Change repeating task",
                isPresented: isAskingScope, titleVisibility: .visible, presenting: question
            ) { question in
                ForEach(EditScope.allCases, id: \.self) { scope in
                    Button(scope.label, role: question == .delete ? .destructive : nil) { finish(question, scope) }
                }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Not saved", isPresented: isShowingError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
        }
        .interactiveDismissDisabled(task != original)
        .alert(occurrence == nil ? "Discard this task?" : "Discard your changes?", isPresented: $isAskingDiscard) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
        .onAppear { isTitleFocused = occurrence == nil }
        .onChange(of: task) { problem = nil }
    }

    private var titleSection: some View {
        Section {
            TextField("What are you doing?", text: $task.title)
                .font(.title3.weight(.semibold))
                .focused($isTitleFocused)
                .submitLabel(.done)
                .accessibilityIdentifier("editor.title")
        } footer: {
            if let problem {
                Text(message(for: problem)).foregroundStyle(.red)
            }
        }
    }

    private var timeSection: some View {
        Section {
            DatePicker("Date", selection: date(\.firstDay), displayedComponents: .date)
            DatePicker("Starts", selection: startTime, displayedComponents: .hourAndMinute)
            DatePicker("Ends", selection: endTime, displayedComponents: .hourAndMinute)
        }
    }

    private var repeatSection: some View {
        Section {
            Picker("Repeats", selection: repeatChoice) {
                ForEach(RepeatChoice.allCases, id: \.self) { Text($0.rawValue) }
            }
            if case .weekly = task.recurrence.rule { weekdayButtons }
            if task.repeats {
                Toggle("Stops on a date", isOn: hasLastDay)
                if task.recurrence.lastDay != nil {
                    DatePicker("Last day", selection: lastDay, displayedComponents: .date)
                }
            }
        }
    }

    private var weekdayButtons: some View {
        HStack(spacing: 6) {
            ForEach(Weekday.inDisplayOrder, id: \.self) { weekday in
                let isOn = weekdays.contains(weekday)
                Button {
                    weekdays.formSymmetricDifference([weekday])
                    task.recurrence.rule = .weekly(on: weekdays)
                } label: {
                    Text(weekday.letter)
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .foregroundStyle(isOn ? Color(.systemBackground) : Color.primary)
                        .background(Circle().fill(isOn ? Color.primary : Color(.tertiarySystemFill)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(weekday.name)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private var reminderSection: some View {
        Section {
            Picker("Remind me", selection: $task.leadMinutes) {
                ForEach(Self.leadChoices) { Text($0.label).tag($0.id) }
            }
        } footer: {
            if scheduler.authorization == .denied, task.leadMinutes != nil {
                Text("Notifications are off for Life-Maxxing, so this will not arrive. Turn them on from the Settings tab.")
                    .foregroundStyle(.red)
            }
        }
    }

    private var colorSection: some View {
        Section("Color") {
            HStack(spacing: 14) {
                ForEach(TaskColor.all.indices, id: \.self) { index in
                    let isOn = task.colorIndex == index
                    Button {
                        task.colorIndex = index
                    } label: {
                        Circle()
                            .fill(TaskColor.at(index).fill)
                            .frame(width: 36, height: 36)
                            .overlay {
                                if isOn {
                                    Image(systemName: "checkmark").font(.footnote.bold())
                                        .foregroundStyle(TaskColor.at(index).ink)
                                }
                            }
                            .frame(minHeight: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(TaskColor.at(index).name)
                    .accessibilityAddTraits(isOn ? .isSelected : [])
                }
            }
        }
    }

    private func existingSection(_ occurrence: PlannedOccurrence) -> some View {
        Section {
            Button(occurrence.isDone ? "Mark not done" : "Mark done") {
                model.toggleDone(occurrence)
                if model.errorMessage == nil { dismiss() }
            }
            .disabled(task != original)
            Button("Delete task", role: .destructive) {
                if occurrence.task.repeats { question = .delete } else { finish(.delete, .all) }
            }
        }
    }

    // MARK: Bindings

    private func date(_ field: WritableKeyPath<Recurrence, Day>) -> Binding<Date> {
        Binding(
            get: { model.clock.date(task.recurrence[keyPath: field], minute: 720) },
            set: { task.recurrence[keyPath: field] = model.clock.day(of: $0) }
        )
    }

    private var lastDay: Binding<Date> {
        Binding(
            get: { model.clock.date(task.recurrence.lastDay ?? task.recurrence.firstDay, minute: 720) },
            set: { task.recurrence.lastDay = model.clock.day(of: $0) }
        )
    }

    private var hasLastDay: Binding<Bool> {
        Binding(
            get: { task.recurrence.lastDay != nil },
            set: { task.recurrence.lastDay = $0 ? task.recurrence.firstDay.adding(28) : nil }
        )
    }

    /// Changing the start keeps the length, unless that would pass midnight.
    private var startTime: Binding<Date> {
        Binding(
            get: { model.clock.date(LocalClock.plainDay, minute: task.startMinute) },
            set: {
                let length = task.durationMinutes > 0 ? task.durationMinutes : 60
                task.startMinute = model.clock.minute(of: $0)
                task.durationMinutes = min(length, 1_440 - task.startMinute)
            }
        )
    }

    /// An end of midnight means the end of the day.
    private var endTime: Binding<Date> {
        Binding(
            get: { model.clock.date(LocalClock.plainDay, minute: task.endMinute) },
            set: {
                let minute = model.clock.minute(of: $0)
                task.durationMinutes = (minute == 0 ? 1_440 : minute) - task.startMinute
            }
        )
    }

    private var repeatChoice: Binding<RepeatChoice> {
        Binding(
            get: {
                switch task.recurrence.rule {
                case .never: return .never
                case .daily: return .daily
                case .weekdays: return .weekdays
                case .weekly: return .weekly
                }
            },
            set: {
                switch $0 {
                case .never: task.recurrence.rule = .never
                case .daily: task.recurrence.rule = .daily
                case .weekdays: task.recurrence.rule = .weekdays
                case .weekly: task.recurrence.rule = .weekly(on: weekdays)
                }
            }
        )
    }

    private var isAskingScope: Binding<Bool> {
        Binding(get: { question != nil }, set: { if !$0 { question = nil } })
    }

    private var isShowingError: Binding<Bool> {
        Binding(get: { model.errorMessage != nil }, set: { if !$0 { model.errorMessage = nil } })
    }

    // MARK: Saving

    private func message(for problem: TaskProblem) -> String {
        switch problem {
        case .noTitle: return "Give the task a name."
        case .endTooEarly: return "The end must be at least 5 minutes after the start, on the same day."
        case .noWeekdays: return "Choose at least one day."
        case .neverOccurs: return "The last day is too early. This task would never happen."
        }
    }

    private func save() {
        problem = task.problem
        guard problem == nil else { return }
        guard let occurrence else {
            if model.add(task) { close(showing: task) }
            return
        }
        if task == original {
            dismiss()
        } else if occurrence.task.repeats {
            question = .save
        } else {
            finish(.save, .all)
        }
    }

    private func finish(_ question: ScopeQuestion, _ scope: EditScope) {
        guard let occurrence else { return }
        switch question {
        case .save:
            guard model.edit(task, on: occurrence.day, scope: scope) else { return }
            var shown = task
            if scope == .onlyThisDay { shown.recurrence.rule = .never }
            close(showing: shown)
        case .delete:
            if model.delete(occurrence, scope: scope) { dismiss() }
        }
    }

    private func close(showing task: PlannedTask) {
        let first = task.recurrence.firstDay
        onSaved(RecurrenceEngine.firstDay(for: task.recurrence, onOrAfter: first) ?? first)
        dismiss()
    }
}
