import PlannerCore
import SwiftUI

/// Sets a new goal in two steps: what to count, then why it matters.
struct GoalEditor: View {
    private enum Field {
        case title, start, target, unit
    }

    let onSaved: (Goal) -> Void

    @Environment(PlannerModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var horizon: GoalHorizon
    @State private var start = "0"
    @State private var target = ""
    @State private var unit = ""
    /// Nil follows the horizon.
    @State private var chosenDeadline: Day?
    @State private var clip: PendingMedia?
    @State private var isOnWhy = false
    @State private var problem: String?
    @State private var isAskingDiscard = false
    @FocusState private var focus: Field?

    init(horizon: GoalHorizon, onSaved: @escaping (Goal) -> Void) {
        _horizon = State(initialValue: horizon)
        self.onSaved = onSaved
    }

    var body: some View {
        NavigationStack {
            details
                .navigationTitle("New goal")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            if hasTyped { isAskingDiscard = true } else { dismiss() }
                        }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Next") {
                            problem = detailsProblem
                            if problem == nil {
                                focus = nil
                                isOnWhy = true
                            }
                        }
                    }
                }
                .navigationDestination(isPresented: $isOnWhy) { why }
        }
        .interactiveDismissDisabled(hasTyped)
        .alert("Discard this goal?", isPresented: $isAskingDiscard) {
            Button("Discard", role: .destructive) {
                clip?.discard()
                dismiss()
            }
            Button("Keep editing", role: .cancel) {}
        }
        .onAppear { if title.isEmpty { focus = .title } }
    }

    private var details: some View {
        Form {
            Section {
                TextField("Run 60 km", text: $title)
                    .font(.title3.weight(.semibold))
                    .focused($focus, equals: .title)
                    .submitLabel(.done)
                    .accessibilityLabel("Goal")
            } footer: {
                if let problem { Text(problem).foregroundStyle(.red) }
            }
            Section {
                Picker("Length", selection: $horizon) {
                    ForEach(GoalHorizon.inDisplayOrder, id: \.self) { Text($0.label) }
                }
                DatePicker(
                    "Deadline", selection: deadlineDate,
                    in: model.clock.date(model.today.adding(1), minute: 0)..., displayedComponents: .date
                )
            }
            Section {
                numberRow("Starting at", text: $start, field: .start)
                numberRow("Target", text: $target, field: .target)
                LabeledContent("Counted in") {
                    TextField("km", text: $unit)
                        .multilineTextAlignment(.trailing)
                        .textInputAutocapitalization(.never)
                        .focused($focus, equals: .unit)
                        .accessibilityLabel("Counted in")
                }
            } footer: {
                Text("Pick something you can count. The app compares the count with the time that has passed.")
            }
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func numberRow(_ label: String, text: Binding<String>, field: Field) -> some View {
        LabeledContent(label) {
            TextField("0", text: text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .focused($focus, equals: field)
                .accessibilityLabel(label)
        }
    }

    private var why: some View {
        WhyForm(clip: $clip, saveProblem: problem)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(clip == nil)
                }
            }
    }

    private var hasTyped: Bool {
        !title.isEmpty || !target.isEmpty || !unit.isEmpty || start != "0" || chosenDeadline != nil || clip != nil
    }

    private var deadline: Day {
        chosenDeadline ?? model.today.adding(horizon == .month ? 30 : 365)
    }

    private var deadlineDate: Binding<Date> {
        Binding(
            get: { model.clock.date(deadline, minute: 720) },
            set: { chosenDeadline = model.clock.day(of: $0) }
        )
    }

    private var detailsProblem: String? {
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return "Name the goal." }
        guard let first = Double(typed: start), let last = Double(typed: target) else {
            return "Enter a start and a target number."
        }
        return first == last ? "The target must differ from the start." : nil
    }

    private func save() {
        guard let clip, let first = Double(typed: start), let last = Double(typed: target) else { return }
        model.updateNow()
        let now = model.now
        // The deadline includes its whole day.
        let end = model.clock.date(deadline, minute: 1_439)
        var saved: Goal?
        problem = model.saveGoal(message: "Goal set", adding: clip) { item in
            guard let item else { return nil }
            saved = Goal(
                title: title, unit: unit, horizon: horizon, startValue: first, target: last,
                startDate: now, deadline: end, why: item
            )
            return saved
        }
        if problem == nil, let saved {
            onSaved(saved)
            dismiss()
        }
    }
}
