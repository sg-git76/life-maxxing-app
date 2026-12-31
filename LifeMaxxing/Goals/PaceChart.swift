import Charts
import PlannerCore
import SwiftUI

/// Your progress against the steady line from the start to the target.
struct PaceChart: View {
    private struct Point: Identifiable {
        let id: Int
        let date: Date
        let value: Double
    }

    let goal: Goal
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Chart {
                LineMark(x: .value("Date", goal.baselineDate), y: .value("Total", goal.baselineValue), series: .value("Line", "Pace"))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 5]))
                LineMark(x: .value("Date", goal.deadline), y: .value("Total", goal.target), series: .value("Line", "Pace"))
                    .foregroundStyle(Color.secondary)
                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [5, 5]))
                ForEach(points) { point in
                    LineMark(x: .value("Date", point.date), y: .value("Total", point.value), series: .value("Line", "You"))
                        .foregroundStyle(Color.blue)
                        .lineStyle(StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                }
                ForEach(goal.entries) { entry in
                    PointMark(x: .value("Date", entry.date), y: .value("Total", entry.total))
                        .foregroundStyle(Color.blue)
                }
                if now < goal.deadline, goal.state == .active {
                    RuleMark(x: .value("Today", now))
                        .foregroundStyle(Color.red)
                        .lineStyle(StrokeStyle(lineWidth: 1.5))
                }
            }
            .chartYScale(domain: lowest...highest)
            .chartXScale(domain: goal.startDate...max(goal.deadline, goal.entries.last?.date ?? goal.deadline))
            .chartLegend(.hidden)
            .frame(height: 200)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 16) { keys }
                VStack(alignment: .leading, spacing: 4) { keys }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityHidden(true)
        }
    }

    @ViewBuilder private var keys: some View {
        key("You", color: .blue)
        key("Steady pace", color: .secondary)
        if goal.state == .active { key("Today", color: .red) }
    }

    private func key(_ text: String, color: Color) -> some View {
        HStack(spacing: 5) {
            Capsule().fill(color).frame(width: 14, height: 3)
            Text(text).fixedSize()
        }
    }

    private var points: [Point] {
        var found = [(goal.startDate, goal.startValue)] + goal.entries.map { ($0.date, $0.total) }
        // An active goal's line runs on to today, so a quiet stretch shows as flat.
        if goal.state == .active { found.append((min(now, goal.deadline), goal.currentValue)) }
        return found.enumerated().map { Point(id: $0.offset, date: $0.element.0, value: $0.element.1) }
    }

    private var values: [Double] { [goal.startValue, goal.target, goal.baselineValue] + goal.entries.map(\.total) }
    private var lowest: Double { values.min() ?? 0 }
    private var highest: Double {
        let top = values.max() ?? 1
        // A little room, so the target does not touch the edge.
        return top + max((top - lowest) * 0.05, 0.01)
    }
}
