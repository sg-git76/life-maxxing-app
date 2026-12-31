import SwiftUI

/// Says what changed and offers to undo it.
struct ToastView: View {
    @Environment(PlannerModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if let toast = model.toast {
                message(toast)
                    .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.25), value: model.toast?.id)
    }

    private func message(_ toast: PlannerModel.Toast) -> some View {
        HStack(spacing: 12) {
            Text(toast.text).padding(.vertical, 8)
            Spacer(minLength: 0)
            Button("Undo") { model.undo() }
                .fontWeight(.semibold)
                .fixedSize()
                .frame(minHeight: 44)
        }
        .foregroundStyle(Color(.systemBackground))
        .padding(.horizontal, 16)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary))
        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
        .padding(12)
        .task(id: toast.id) {
            AccessibilityNotification.Announcement(toast.text).post()
            try? await Task.sleep(for: .seconds(6))
            if !Task.isCancelled { model.dismissToast(toast.id) }
        }
    }
}
