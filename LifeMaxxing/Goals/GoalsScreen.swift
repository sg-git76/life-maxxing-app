import PlannerCore
import SwiftUI

struct GoalsScreen: View {
    @Environment(PlannerModel.self) private var model
    @State private var horizon = GoalHorizon.month
    @State private var path: [Goal.ID] = []
    @State private var isAdding = false
    @State private var rescuing: Goal?

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    SlidingToggle(options: GoalHorizon.inDisplayOrder, selection: $horizon) { $0.label }
                        .padding(.bottom, 4)
                    ForEach(model.goalsNeedingDecision) { goal in
                        DecisionBanner(goal: goal) { rescuing = goal }
                    }
                    cards
                }
                .padding(16)
            }
            .navigationTitle("Goals")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("New goal", systemImage: "plus") { isAdding = true }
                }
            }
            .navigationDestination(for: Goal.ID.self) { GoalDetail(id: $0) { rescuing = $0 } }
        }
        .overlay(alignment: .bottom) { ToastView() }
        .sheet(isPresented: $isAdding) {
            GoalEditor(horizon: horizon) { goal in
                horizon = goal.horizon
                path = [goal.id]
            }
        }
        .fullScreenCover(item: $rescuing) { RescueScreen(goal: $0) }
        .onChange(of: model.requestedGoal, initial: true) { openRequestedGoal() }
        // A tapped alert waits while a new goal is being typed.
        .onChange(of: isAdding) { openRequestedGoal() }
    }

    private func openRequestedGoal() {
        guard !isAdding, let id = model.requestedGoal else { return }
        model.requestedGoal = nil
        guard let goal = model.state.goals[id] else { return }
        model.updateNow()
        horizon = goal.horizon
        path = [id]
        if goal.report(at: model.now).status.needsDecision { rescuing = goal }
    }

    @ViewBuilder private var cards: some View {
        let goals = model.state.goals.values.filter { $0.horizon == horizon }
        let active = goals.filter { $0.state == .active }.sorted { $0.deadline < $1.deadline }
        let past = goals.filter { $0.state != .active }.sorted { $0.startDate > $1.startDate }
        if active.isEmpty {
            Text("No active \(horizon.label.lowercased()) goals. Set one, and record why it matters to you.")
                .foregroundStyle(.secondary)
                .padding(.vertical, 12)
            Button("Set a goal") { isAdding = true }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
        } else {
            ForEach(active) { card($0) }
            Text("The thin line marks where you should be today.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        if !past.isEmpty {
            Text("Past goals")
                .font(.headline)
                .padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
            ForEach(past) { card($0) }
        }
    }

    private func card(_ goal: Goal) -> some View {
        NavigationLink(value: goal.id) { GoalCard(goal: goal, report: goal.report(at: model.now)) }
            .buttonStyle(.plain)
    }
}

private struct GoalCard: View {
    let goal: Goal
    let report: PaceReport

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(goal.title).font(.headline)
            StatusLabel(report: report)
            GoalBar(report: report, showsExpected: goal.state == .active)
            Text(summary).font(.subheadline).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 14).fill(Color(.secondarySystemBackground)))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var summary: String {
        let progress = "\(goal.currentValue.goalText) of \(goal.amount(goal.target))"
        switch report.status {
        case .achieved: return progress
        case .dropped: return "Stopped at \(progress)"
        case .overdue: return "\(progress), deadline passed"
        default: return "\(progress), \(report.daysLeft == 1 ? "1 day" : "\(report.daysLeft) days") left"
        }
    }
}
