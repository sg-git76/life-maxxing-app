import AVFoundation
import SwiftUI
import UIKit

/// Full-screen recording, with your face large and one button.
struct WhyRecorder: View {
    /// Called with the finished video's temporary file.
    let onRecorded: (URL) -> Void

    @State private var recorder = CameraRecorder()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(session: recorder.session, isReady: recorder.phase != .preparing)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            VStack {
                topBar
                Spacer()
                message
                recordButton
            }
            .padding()
        }
        .foregroundStyle(.white)
        .environment(\.colorScheme, .dark)
        .task { await recorder.start() }
        .onDisappear { recorder.close() }
        .onChange(of: recorder.result) { _, url in
            guard let url else { return }
            onRecorded(url)
            dismiss()
        }
        .sensoryFeedback(.impact, trigger: recorder.phase == .recording)
    }

    private var topBar: some View {
        HStack {
            Button("Cancel") { dismiss() }
                .frame(minWidth: 44, minHeight: 44)
            Spacer()
            if let start = recorder.startedAt {
                TimelineView(.periodic(from: start, by: 1)) { context in
                    let passed = min(max(context.date.timeIntervalSince(start), 0), CameraRecorder.longestSeconds)
                    Text("\(clipLength(passed)) of \(clipLength(CameraRecorder.longestSeconds))")
                        .monospacedDigit()
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(.black.opacity(0.6)))
                }
            }
        }
        .font(.body.weight(.semibold))
        .shadow(color: .black.opacity(0.6), radius: 3)
    }

    @ViewBuilder private var message: some View {
        switch recorder.phase {
        case .denied:
            VStack(spacing: 12) {
                Text("Life-Maxxing needs the camera and microphone to record your why.")
                Button("Open iPhone Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                .buttonStyle(.borderedProminent)
            }
            .multilineTextAlignment(.center)
            .padding(.bottom, 24)
        case .failed(let problem):
            Text(problem).multilineTextAlignment(.center).padding(.bottom, 24)
        case .preparing, .finishing:
            ProgressView().padding(.bottom, 24)
        case .ready:
            Text("Talk to the version of you who wants to quit.")
                .font(.headline)
                .multilineTextAlignment(.center)
                .shadow(color: .black, radius: 4)
                .padding(.bottom, 16)
        case .recording:
            EmptyView()
        }
    }

    @ViewBuilder private var recordButton: some View {
        let isRecording = recorder.phase == .recording
        if isRecording || recorder.phase == .ready {
            Button { isRecording ? recorder.finish() : recorder.record() } label: {
                ZStack {
                    Circle().strokeBorder(.white, lineWidth: 4)
                    RoundedRectangle(cornerRadius: isRecording ? 8 : 32)
                        .fill(.red)
                        .frame(width: isRecording ? 32 : 62, height: isRecording ? 32 : 62)
                }
                .frame(width: 78, height: 78)
                .animation(.snappy(duration: 0.2), value: isRecording)
            }
            .buttonStyle(SteadyButtonStyle())
            .accessibilityLabel(isRecording ? "Stop recording" : "Start recording")
        }
    }
}

private struct CameraPreview: UIViewRepresentable {
    final class PreviewView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var rotation: AVCaptureDevice.RotationCoordinator?
    }

    let session: AVCaptureSession
    let isReady: Bool

    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ view: PreviewView, context: Context) {
        guard isReady, view.previewLayer.session == nil else { return }
        view.previewLayer.session = session
        // Front cameras are not all mounted the same way up, so ask which angle is upright.
        let camera = session.inputs.lazy.compactMap { $0 as? AVCaptureDeviceInput }
            .first { $0.device.hasMediaType(.video) }?.device
        guard let camera, let connection = view.previewLayer.connection else { return }
        let rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: view.previewLayer)
        view.rotation = rotation
        let angle = rotation.videoRotationAngleForHorizonLevelPreview
        if connection.isVideoRotationAngleSupported(angle) { connection.videoRotationAngle = angle }
    }
}

/// Minutes and seconds, such as "1:05".
func clipLength(_ seconds: Double) -> String {
    Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
}
