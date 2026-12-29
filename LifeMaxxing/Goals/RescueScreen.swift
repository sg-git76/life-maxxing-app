import PlannerCore
import SwiftUI

struct DecisionBanner: View {
    let goal: Goal
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 12) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(goal.title) needs a decision").font(.headline)
                    Text("Watch your why, then choose what happens next.").font(.subheadline)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.leading)
            .padding(14)
            .background(RoundedRectangle(cornerRadius: 14).fill(Color.red.opacity(0.14)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Plays your why, then asks you to recommit, shrink or drop the goal.
struct RescueScreen: View {
    private enum Phase: Equatable {
        case watch, choose
        case confirm(RescueChoice)
    }

    let goal: Goal

    @Environment(PlannerModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.watch
    @State private var note = ""
    @State private var newTarget = ""
    @State private var problem: String?

    var body: some View {
        let report = goal.report(at: model.now)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    heading(report)
                    if case .confirm(let choice) = phase {
                        confirmation(choice, report)
                    } else {
                        // The same player stays through both, so the video is not cut off.
                        clip
                        if phase == .watch { watching } else { choosing }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.black.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if case .confirm = phase {
                        Button("Back") {
                            problem = nil
                            phase = .choose
                        }
                    } else {
                        Button("Not now") { dismiss() }
                    }
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .controlSize(.large)
    }

    private func heading(_ report: PaceReport) -> some View {
        let progress = "\(goal.currentValue.goalText) of \(goal.amount(goal.target))"
        return VStack(alignment: .leading, spacing: 4) {
            Text(goal.title).font(.title.bold()).accessibilityAddTraits(.isHeader)
            StatusLabel(report: report)
            Text(progress).foregroundStyle(.secondary)
        }
    }

    @ViewBuilder private var clip: some View {
        if let why = goal.why {
            ClipPlayer(url: MediaStore.url(for: why), startsAtOnce: phase == .watch) {
                if phase == .watch { phase = .choose }
            }
            .frame(height: 400)
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .accessibilityLabel("Your why video")
        }
    }

    private var watching: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("You recorded this \(recordedAgo). Watch it before you decide.").font(.headline)
            wideButton("Skip to the decision") { phase = .choose }.buttonStyle(.bordered)
        }
    }

    private var recordedAgo: String {
        guard let why = goal.why else { return "earlier" }
        let clock = model.clock
        let days = clock.day(of: model.now).number - clock.day(of: why.addedAt).number
        return days <= 0 ? "today" : days == 1 ? "yesterday" : "\(days) days ago"
    }

    private var choosing: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Is this still true?").font(.title2.bold())
            // After two recommits, shrinking comes first.
            ForEach(goal.rescueChoices, id: \.self) { choice in
                switch choice {
                case .drop:
                    wideButton("Drop it", role: .destructive) { open(.drop) }.buttonStyle(.bordered)
                case .recommit, .shrink:
                    let title = choice == .recommit ? "Recommit" : "Shrink the goal"
                    if choice == goal.rescueChoices.first {
                        wideButton(title) { open(choice) }.buttonStyle(.borderedProminent)
                    } else {
                        wideButton(title) { open(choice) }.buttonStyle(.bordered)
                    }
                }
            }
        }
    }

    private func wideButton(
        _ title: String, role: ButtonRole? = nil, action: @escaping () -> Void
    ) -> some View {
        Button(role: role, action: action) { Text(title).frame(maxWidth: .infinity) }
    }

    private func confirmation(_ choice: RescueChoice, _ report: PaceReport) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(question(choice)).font(.title2.bold())
            Text(explanation(choice, report)).foregroundStyle(.secondary)
            if choice == .shrink {
                LabeledContent(goal.unit.isEmpty ? "New target" : "New target (\(goal.unit))") {
                    TextField("0", text: $newTarget)
                        .keyboardType(.decimalPad)
                        .multilineTextAlignment(.trailing)
                        .font(.title3.weight(.semibold))
                        .accessibilityLabel("New target")
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
            }
            TextField(choice == .shrink ? "Optional note" : "One honest sentence", text: $note, axis: .vertical)
                .lineLimit(3...6)
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
            if let problem { Text(problem).foregroundStyle(.red) }
            wideButton(actionLabel(choice), role: choice == .drop ? .destructive : nil) { decide(choice) }
                .buttonStyle(.borderedProminent)
        }
    }

    private func question(_ choice: RescueChoice) -> String {
        switch choice {
        case .recommit: return "What will you do differently?"
        case .shrink: return "What is an honest target?"
        case .drop: return "Why are you letting this go?"
        }
    }

    private func explanation(_ choice: RescueChoice, _ report: PaceReport) -> String {
        let extra = "You get one more \(goal.horizon == .month ? "month" : "year"), starting today."
        switch choice {
        case .recommit:
            if report.status == .overdue { return "Same target. \(extra)" }
            let left = goal.amount(abs(goal.target - goal.currentValue))
            let time = report.daysLeft == 1 ? "1 day" : "\(report.daysLeft) days"
            return report.daysLeft < 7
                ? "Same target, with a new pace from today. You have \(left) to go in \(time)."
                : "Same target, with a new pace from today. You will need \(goal.amount(abs(report.neededPerWeek))) a week for the next \(time)."
        case .shrink:
            let rate = "At your current rate you will reach about \(goal.amount(report.projectedValue.rounded()))."
            return report.status == .overdue ? "\(rate) \(extra)" : rate
        case .drop:
            return "Your video, proof and history stay in Past goals."
        }
    }

    private func actionLabel(_ choice: RescueChoice) -> String {
        switch choice {
        case .recommit: return "Recommit"
        case .shrink: return "Set new target"
        case .drop: return "Drop this goal"
        }
    }

    private func open(_ choice: RescueChoice) {
        problem = nil
        if choice == .shrink, newTarget.isEmpty {
            newTarget = (GoalRescue.suggestedTarget(for: goal.pace, at: model.now) ?? goal.currentValue)
                .formatted(.number.grouping(.never).precision(.fractionLength(0...2)))
        }
        phase = .confirm(choice)
    }

    private func decide(_ choice: RescueChoice) {
        let sentence = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if choice != .shrink, sentence.isEmpty {
            problem = "Write one sentence first."
            return
        }
        // Start from the saved goal, in case it changed behind this screen.
        guard var changed = model.state.goals[goal.id] else {
            problem = "This goal was removed."
            return
        }
        model.updateNow()
        guard changed.decide(
            choice, note: sentence, newTarget: Double(typed: newTarget), at: model.now, clock: model.clock
        ) else {
            problem = "Choose a target from \(goal.currentValue.goalText) up to, but not including, \(goal.target.goalText)."
            return
        }
        let message: String
        switch choice {
        case .recommit: message = "Recommitted. New pace starts today."
        case .shrink: message = changed.state == .achieved ? "Goal achieved at its new target." : "New target set"
        case .drop: message = "Goal moved to Past goals"
        }
        if model.saveGoal(changed, message: message) {
            dismiss()
        } else {
            problem = model.errorMessage
            model.errorMessage = nil
        }
    }
}
