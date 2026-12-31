import PlannerCore
import SwiftUI

/// What the photos and videos take up, with a way to remove the ones you no longer need.
struct StorageScreen: View {
    private struct Row: Identifiable {
        let item: MediaItem
        let label: String
        let isCurrentWhy: Bool
        var id: UUID { item.id }
    }

    /// Read from disk, so it is worked out only when something changes.
    private struct DiskUse {
        var leftovers: [URL] = []
        var leftoverBytes = 0
        var safetyBytes = 0
        var hasSafetyCopy = false
        var freeBytes: Int64?
    }

    @Environment(PlannerModel.self) private var model

    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var disk = DiskUse()
    @State private var viewed: MediaItem?
    @State private var removing: Row?
    @State private var isAskingSafety = false
    @State private var message: String?

    var body: some View {
        List {
            totalSection
            ForEach(goals) { goal in
                Section {
                    ForEach(rows(of: goal)) { row($0) }
                } header: {
                    Text("\(goal.title), \(size(bytes(goal.media)))")
                }
            }
            if !disk.leftovers.isEmpty { leftoverSection }
            if disk.hasSafetyCopy { safetySection }
        }
        .overlay(alignment: .bottom) { ToastView() }
        .navigationTitle("Storage")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: model.mediaInUse) { measure() }
        .fullScreenCover(item: $viewed) { MediaViewer(item: $0) }
        .confirmationDialog(
            "Remove this \(removing?.item.kind == .photo ? "photo" : "video")?", isPresented: isAskingRemove,
            titleVisibility: .visible, presenting: removing
        ) { row in
            Button("Remove", role: .destructive) {
                if !model.removeMedia([row.id]) {
                    message = model.errorMessage
                    model.errorMessage = nil
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Your progress and its numbers stay.")
        }
        .alert("Storage", isPresented: isShowingMessage) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private var totalSection: some View {
        Section {
            LabeledContent("Photos and videos", value: size(bytes(Array(model.state.media))))
            if let free = disk.freeBytes {
                LabeledContent("Free on this iPhone", value: free.formatted(.byteCount(style: .file)))
            }
        } footer: {
            Text(model.state.media.isEmpty
                ? "Videos and photos you add to goals appear here."
                : "Export a backup first if you may want something back later.")
        }
    }

    private var leftoverSection: some View {
        Section {
            LabeledContent("Leftover files", value: size(disk.leftoverBytes))
            Button("Remove leftover files", role: .destructive) {
                // Look again, because a goal may have been saved since.
                for url in MediaStore.leftovers(keeping: model.mediaInUse) {
                    try? FileManager.default.removeItem(at: url)
                }
                measure()
            }
        } footer: {
            Text("Copies no goal uses any more.")
        }
    }

    private var safetySection: some View {
        Section {
            LabeledContent("Safety copy", value: size(disk.safetyBytes))
            Button("Delete safety copy", role: .destructive) { isAskingSafety = true }
                .confirmationDialog(
                    "Delete the safety copy?", isPresented: $isAskingSafety, titleVisibility: .visible
                ) {
                    Button("Delete safety copy", role: .destructive) {
                        do { try SafetyCopy.delete() } catch { message = error.localizedDescription }
                        measure()
                    }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("You will not be able to go back to it. The next app update makes a new one.")
                }
        } footer: {
            Text("The size counts only files you have removed since the copy was made. They are freed when it is deleted or replaced.")
        }
    }

    private func row(_ row: Row) -> some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            Button { viewed = row.item } label: {
                MediaThumbnail(url: MediaStore.url(for: row.item), kind: row.item.kind)
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("View \(row.label)")
            VStack(alignment: .leading, spacing: 2) {
                Text(row.label)
                Text("\(row.item.addedAt.formatted(.dateTime.day().month().year())), \(size(row.item.byteCount))")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !row.isCurrentWhy {
                Button("Remove", systemImage: "trash", role: .destructive) { removing = row }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .frame(minWidth: 44, minHeight: 44)
            }
        }
    }

    /// The largest first.
    private var goals: [Goal] {
        model.state.goals.values.filter { !$0.media.isEmpty }
            .sorted { (bytes($0.media), $0.id.uuidString) > (bytes($1.media), $1.id.uuidString) }
    }

    private func rows(of goal: Goal) -> [Row] {
        let whys = goal.whys.map { item in
            let isCurrent = item.id == goal.why?.id
            return Row(item: item, label: isCurrent ? "Why video, in use" : "Earlier why video", isCurrentWhy: isCurrent)
        }
        let proofs = goal.entries.compactMap(\.proof).map { item in
            Row(item: item, label: item.kind == .photo ? "Proof photo" : "Proof video", isCurrentWhy: false)
        }
        return (whys + proofs).sorted { $0.item.byteCount > $1.item.byteCount }
    }

    private func bytes(_ items: [MediaItem]) -> Int {
        items.reduce(0) { $0 + $1.byteCount }
    }

    private func size(_ bytes: Int) -> String {
        Int64(bytes).formatted(.byteCount(style: .file))
    }

    private func measure() {
        var use = DiskUse()
        use.leftovers = MediaStore.leftovers(keeping: model.mediaInUse)
        use.leftoverBytes = use.leftovers.reduce(0) { $0 + (MediaStore.byteCount(of: $1) ?? 0) }
        use.hasSafetyCopy = SafetyCopy.info != nil
        use.safetyBytes = SafetyCopy.extraBytes
        use.freeBytes = (try? URL.applicationSupportDirectory.resourceValues(
            forKeys: [.volumeAvailableCapacityForImportantUsageKey]
        ))?.volumeAvailableCapacityForImportantUsage
        disk = use
    }

    private var isAskingRemove: Binding<Bool> {
        Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
    }

    private var isShowingMessage: Binding<Bool> {
        Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    }
}
