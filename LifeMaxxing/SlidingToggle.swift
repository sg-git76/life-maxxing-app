import SwiftUI

/// Buttons side by side, with a highlight that slides to the chosen one.
/// Replaces the system control, which flashes when pressed.
struct SlidingToggle<Option: Hashable>: View {
    let options: [Option]
    @Binding var selection: Option
    let label: (Option) -> String

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options, id: \.self) { option in
                Button { selection = option } label: {
                    Text(label(option))
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SteadyButtonStyle())
                .accessibilityAddTraits(option == selection ? .isSelected : [])
            }
        }
        .background {
            GeometryReader { geometry in
                let width = geometry.size.width / CGFloat(max(options.count, 1))
                Capsule()
                    .fill(Color(.systemBackground))
                    .overlay(Capsule().strokeBorder(Color(.separator), lineWidth: 0.5))
                    .frame(width: width)
                    .offset(x: width * CGFloat(options.firstIndex(of: selection) ?? 0))
                    .animation(.snappy(duration: 0.25), value: selection)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color(.secondarySystemFill)))
        .sensoryFeedback(.selection, trigger: selection)
    }
}

/// Looks the same while pressed. For controls that show the change themselves.
struct SteadyButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
    }
}
