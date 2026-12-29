import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// Apple's camera screen, for a photo or a short video.
struct ProofCamera: UIViewControllerRepresentable {
    enum Capture {
        case photo(UIImage)
        case video(URL)
    }

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    /// Nil when cancelled.
    let onFinish: (Capture?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.image.identifier, UTType.movie.identifier]
        picker.videoMaximumDuration = 60
        picker.videoQuality = .typeHigh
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
            if let image = info[.originalImage] as? UIImage {
                onFinish(.photo(image))
            } else if let url = info[.mediaURL] as? URL {
                // Take a copy, because the camera may clear its own file.
                let copy = MediaStore.temporaryURL(extension: url.pathExtension)
                let isCopied = (try? FileManager.default.copyItem(at: url, to: copy)) != nil
                onFinish(.video(isCopied ? copy : url))
            } else {
                onFinish(nil)
            }
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            onFinish(nil)
        }
    }
}
