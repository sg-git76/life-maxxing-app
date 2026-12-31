import PlannerCore
import SwiftUI

extension PaceStatus {
    var label: String {
        switch self {
        case .onTrack: return "On track"
        case .slipping: return "Slipping"
        case .behind: return "Behind"
        case .overdue: return "Deadline passed"
        case .achieved: return "Achieved"
        case .dropped: return "Dropped"
        }
    }

    var symbol: String {
        switch self {
        case .onTrack: return "checkmark.circle.fill"
        case .slipping: return "exclamationmark.circle.fill"
        case .behind, .overdue: return "exclamationmark.triangle.fill"
        case .achieved: return "trophy.fill"
        case .dropped: return "minus.circle.fill"
        }
    }

    var color: Color {
        switch self {
        case .onTrack, .achieved: return .green
        case .slipping: return .orange
        case .behind, .overdue: return .red
        case .dropped: return .gray
        }
    }
}

extension GoalHorizon {
    static let inDisplayOrder: [GoalHorizon] = [.month, .year]

    var label: String { self == .month ? "Monthly" : "Yearly" }
}

extension Goal {
    /// A number with this goal's unit, such as "12 km".
    func amount(_ value: Double) -> String {
        unit.isEmpty ? value.goalText : "\(value.goalText) \(unit)"
    }
}

extension Double {
    var goalText: String { formatted(.number.precision(.fractionLength(0...2))) }

    /// Reads what was typed, with the phone's own decimal separator.
    init?(typed text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let value = try? Double(text, format: .number), value.isFinite else { return nil }
        self = value
    }
}

/// The color only supports the words, which say the same thing.
struct StatusLabel: View {
    let report: PaceReport

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: report.status.symbol).foregroundStyle(report.status.color)
            Text(text)
        }
        .font(.subheadline.weight(.semibold))
        .accessibilityElement(children: .combine)
    }

    private var text: String {
        guard report.status == .behind else { return report.status.label }
        let days = Int(report.daysBehind.rounded())
        return days == 1 ? "1 day behind" : "\(days) days behind"
    }
}

struct GoalBar: View {
    let report: PaceReport
    let showsExpected: Bool

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(Color(.tertiarySystemFill))
                Capsule().fill(report.status.color).frame(width: width * report.completion)
                if showsExpected {
                    Rectangle()
                        .fill(Color.primary)
                        .frame(width: 2, height: 16)
                        .offset(x: min(width * report.expectedCompletion, width - 2))
                }
            }
        }
        .frame(height: 8)
        .animation(.snappy(duration: 0.4), value: report.completion)
        .padding(.vertical, 4)
        .accessibilityHidden(true)
    }
}
