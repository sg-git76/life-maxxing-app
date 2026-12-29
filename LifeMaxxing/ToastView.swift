import SwiftUI

/// Says what changed and offers to undo it.
struct ToastView: View {
    @Environment(PlannerModel.self) private var model

    var body: some View {
        if let toast = model.toast {
            HStack {
                Text(toast.text)
                Spacer()
                Button("Undo") { model.undo() }
                    .fontWeight(.semibold)
                    .frame(minHeight: 44)
            }
            .foregroundStyle(Color(.systemBackground))
            .padding(.horizontal, 16)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.primary))
            .padding(12)
            .task(id: toast.id) {
                AccessibilityNotification.Announcement(toast.text).post()
                try? await Task.sleep(for: .seconds(6))
                if !Task.isCancelled { model.dismissToast(toast.id) }
            }
        }
    }
}
