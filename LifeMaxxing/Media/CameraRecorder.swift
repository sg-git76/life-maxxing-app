import AVFoundation
import Observation

/// Records a video with the front camera and microphone.
@MainActor
@Observable
final class CameraRecorder: NSObject {
    enum Phase: Equatable {
        case preparing, ready, recording, finishing, denied
        case failed(String)
    }

    static let longestSeconds = 90.0

    private(set) var phase = Phase.preparing
    private(set) var startedAt: Date?
    /// Set once a recording is complete.
    private(set) var result: URL?

    @ObservationIgnored let session = AVCaptureSession()
    @ObservationIgnored private let output = AVCaptureMovieFileOutput()
    /// Starting and stopping the camera takes a moment, so it happens away from the screen's thread.
    @ObservationIgnored private let queue = DispatchQueue(label: "camera")
    @ObservationIgnored private var rotation: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var isClosed = false

    func start() async {
        guard phase == .preparing else { return }
        let hasCamera = await AVCaptureDevice.requestAccess(for: .video)
        let hasMicrophone = await AVCaptureDevice.requestAccess(for: .audio)
        guard hasCamera, hasMicrophone else {
            phase = .denied
            return
        }
        guard let camera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let microphone = AVCaptureDevice.default(for: .audio) else {
            phase = .failed("No camera was found.")
            return
        }
        let session = self.session, output = self.output, queue = self.queue
        let limit = CMTime(seconds: Self.longestSeconds, preferredTimescale: 600)
        let problem: String? = await withCheckedContinuation { continuation in
            queue.async {
                do {
                    session.beginConfiguration()
                    defer { session.commitConfiguration() }
                    if session.canSetSessionPreset(.hd1280x720) { session.sessionPreset = .hd1280x720 }
                    let inputs = [try AVCaptureDeviceInput(device: camera), try AVCaptureDeviceInput(device: microphone)]
                    for input in inputs where session.canAddInput(input) { session.addInput(input) }
                    if session.canAddOutput(output) { session.addOutput(output) }
                    output.maxRecordedDuration = limit
                    let isReady = session.inputs.count == 2 && session.outputs.count == 1
                    continuation.resume(returning: isReady ? nil : "The camera could not be started.")
                } catch {
                    continuation.resume(returning: error.localizedDescription)
                }
            }
        }
        if let problem {
            phase = .failed(problem)
            return
        }
        guard !isClosed else { return }
        rotation = AVCaptureDevice.RotationCoordinator(device: camera, previewLayer: nil)
        await withCheckedContinuation { continuation in
            queue.async {
                session.startRunning()
                continuation.resume()
            }
        }
        if isClosed { stopSession() } else { phase = .ready }
    }

    func record() {
        guard phase == .ready, let connection = output.connection(with: .video) else { return }
        if let angle = rotation?.videoRotationAngleForHorizonLevelCapture,
           connection.isVideoRotationAngleSupported(angle) {
            connection.videoRotationAngle = angle
        }
        phase = .recording
        startedAt = .now
        output.startRecording(to: MediaStore.temporaryURL(extension: "mov"), recordingDelegate: self)
    }

    func finish() {
        guard phase == .recording else { return }
        phase = .finishing
        output.stopRecording()
    }

    /// Turns the camera off. A recording still running is thrown away.
    func close() {
        guard !isClosed else { return }
        isClosed = true
        if output.isRecording { output.stopRecording() }
        stopSession()
    }

    private func stopSession() {
        let session = self.session
        queue.async { if session.isRunning { session.stopRunning() } }
    }

    private func finished(_ url: URL, problem: String?) {
        if isClosed {
            try? FileManager.default.removeItem(at: url)
        } else if let problem {
            try? FileManager.default.removeItem(at: url)
            startedAt = nil
            phase = .failed(problem)
        } else {
            phase = .finishing
            result = url
        }
    }
}

extension CameraRecorder: AVCaptureFileOutputRecordingDelegate {
    nonisolated func fileOutput(
        _ output: AVCaptureFileOutput, didFinishRecordingTo url: URL,
        from connections: [AVCaptureConnection], error: Error?
    ) {
        // Reaching the time limit also arrives as an error, with a good file.
        let isUsable = error == nil
            || (error as NSError?)?.userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool == true
        let problem = isUsable ? nil : error?.localizedDescription ?? "The recording failed."
        Task { @MainActor in self.finished(url, problem: problem) }
    }
}
