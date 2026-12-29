import AVFoundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum CameraMode {
    /// A video of you, up to 90 seconds.
    case why
    /// A photo or a video, up to 60 seconds.
    case proof
}

extension View {
    /// Opens Apple's camera when `isRequested` turns true, after asking for permission.
    /// Put this on a whole screen, never on a form section: iOS may repeat it for every row.
    func camera(
        _ mode: CameraMode, isRequested: Binding<Bool>,
        onPick: @escaping (PendingMedia) -> Void, onError: @escaping (String) -> Void
    ) -> some View {
        modifier(CameraPresenter(mode: mode, isRequested: isRequested, onPick: onPick, onError: onError))
    }
}

private struct CameraPresenter: ViewModifier {
    let mode: CameraMode
    @Binding var isRequested: Bool
    let onPick: (PendingMedia) -> Void
    let onError: (String) -> Void

    @State private var isShown = false
    @State private var isDenied = false
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content
            .onChange(of: isRequested) { _, requested in
                if requested { Task { await open() } }
            }
            .fullScreenCover(isPresented: $isShown) {
                CameraScreen(mode: mode) { capture in
                    isShown = false
                    if let capture { Task { await use(capture) } }
                }
                .ignoresSafeArea()
                .background(Color.black.ignoresSafeArea())
            }
            .alert("Camera or microphone is off", isPresented: $isDenied) {
                Button("Open iPhone Settings") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Turn both on for Life-Maxxing. iOS restarts the app when you do, so save what you typed first.")
            }
    }

    private func open() async {
        defer { isRequested = false }
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else {
            onError("This device has no camera available.")
            return
        }
        let hasCamera = await AVCaptureDevice.requestAccess(for: .video)
        let hasMicrophone = await AVCaptureDevice.requestAccess(for: .audio)
        if hasCamera && hasMicrophone { isShown = true } else { isDenied = true }
    }

    private func use(_ capture: CameraScreen.Capture) async {
        do {
            switch capture {
            case .photo(let image):
                guard let data = image.jpegData(compressionQuality: 0.95) else { throw MediaError.unreadable }
                onPick(try await MediaStore.photo(from: data))
            case .video(let url):
                onPick(try await MediaStore.video(at: url))
            }
        } catch {
            onError(error.localizedDescription)
        }
    }
}

private struct CameraScreen: UIViewControllerRepresentable {
    enum Capture {
        case photo(UIImage)
        case video(URL)
    }

    let mode: CameraMode
    /// Nil when cancelled.
    let onFinish: (Capture?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.videoQuality = .typeHigh
        switch mode {
        case .why:
            picker.mediaTypes = [UTType.movie.identifier]
            picker.cameraCaptureMode = .video
            picker.videoMaximumDuration = 90
            if UIImagePickerController.isCameraDeviceAvailable(.front) { picker.cameraDevice = .front }
        case .proof:
            picker.mediaTypes = [UTType.image.identifier, UTType.movie.identifier]
            picker.videoMaximumDuration = 60
        }
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let onFinish: (Capture?) -> Void

        init(onFinish: @escaping (Capture?) -> Void) {
            self.onFinish = onFinish
        }

        func imagePickerController(
            _ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let url = info[.mediaURL] as? URL {
                // Take a copy, because the camera may clear its own file.
                let copy = MediaStore.temporaryURL(extension: url.pathExtension)
                let isCopied = (try? FileManager.default.copyItem(at: url, to: copy)) != nil
                onFinish(.video(isCopied ? copy : url))
            } else if let image = info[.originalImage] as? UIImage {
                onFinish(.photo(image))
            } else {
                onFinish(nil)
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(nil)
        }
    }
}
