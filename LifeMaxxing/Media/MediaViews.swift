import AVKit
import PlannerCore
import SwiftUI

/// Plays one video, with sound even when the phone is set to silent.
struct ClipPlayer: View {
    let url: URL
    var startsAtOnce = false
    var onEnd: () -> Void = {}

    @State private var player: AVPlayer?

    var body: some View {
        VideoPlayer(player: player)
            .background(Color.black)
            .task(id: url) {
                try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
                let player = AVPlayer(url: url)
                self.player = player
                if startsAtOnce { player.play() }
            }
            .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification)) { note in
                if let item = player?.currentItem, note.object as? AVPlayerItem === item { onEnd() }
            }
            .onDisappear { player?.pause() }
    }
}

struct MediaThumbnail: View {
    let url: URL
    let kind: MediaKind

    @State private var image: UIImage?
    @State private var isMissing = false

    var body: some View {
        Color(.secondarySystemFill)
            .overlay {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill()
                } else if isMissing {
                    Image(systemName: "questionmark").foregroundStyle(.secondary)
                }
            }
            .overlay {
                if kind == .video, image != nil {
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                        .foregroundStyle(.white, .black.opacity(0.5))
                }
            }
            .clipped()
            .task(id: url) {
                image = await MediaStore.thumbnail(of: url, kind: kind, side: 400)
                isMissing = image == nil
            }
    }
}

/// One photo or video, filling the screen.
struct MediaViewer: View {
    let item: MediaItem

    @Environment(\.dismiss) private var dismiss
    @State private var photo: UIImage?

    var body: some View {
        NavigationStack {
            Group {
                switch item.kind {
                case .video:
                    ClipPlayer(url: MediaStore.url(for: item), startsAtOnce: true)
                case .photo:
                    if let photo {
                        Image(uiImage: photo).resizable().scaledToFit().accessibilityLabel("Proof photo")
                    } else {
                        ProgressView()
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .environment(\.colorScheme, .dark)
        .task {
            if item.kind == .photo { photo = UIImage(contentsOfFile: MediaStore.url(for: item).path) }
        }
    }
}
