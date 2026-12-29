import SwiftUI
import UIKit

/// Hold briefly, then drag. A quicker swipe still scrolls the calendar.
struct HoldAndDrag: UIGestureRecognizerRepresentable {
    enum Phase {
        case began, moved, ended, cancelled
    }

    let coordinateSpace: String
    let onChange: (Phase, CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = 0.25
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        let point = context.converter.location(in: .named(coordinateSpace))
        switch recognizer.state {
        case .began: onChange(.began, point)
        case .changed: onChange(.moved, point)
        case .ended: onChange(.ended, point)
        case .cancelled, .failed: onChange(.cancelled, point)
        default: break
        }
    }
}
