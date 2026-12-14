import SwiftUI
import UIKit

struct TabSwipeGesture: UIGestureRecognizerRepresentable {
    enum Event {
        case began(CGFloat)
        case changed(CGFloat)
        case ended(translation: CGFloat, velocity: CGFloat)
        case cancelled
    }

    let canBegin: (CGFloat) -> Bool
    let onEvent: (Event) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator {
        Coordinator(canBegin: canBegin)
    }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.minimumNumberOfTouches = 1
        recognizer.maximumNumberOfTouches = 1
        recognizer.cancelsTouchesInView = true
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.canBegin = canBegin
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        // Use window coordinates so moving the content cannot move the touch reference.
        let translation = recognizer.translation(in: recognizer.view?.window).x
        switch recognizer.state {
        case .began:
            onEvent(.began(translation))
        case .changed:
            onEvent(.changed(translation))
        case .ended:
            onEvent(.ended(
                translation: translation,
                velocity: recognizer.velocity(in: recognizer.view?.window).x
            ))
        case .cancelled, .failed:
            onEvent(.cancelled)
        default:
            break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var canBegin: (CGFloat) -> Bool

        init(canBegin: @escaping (CGFloat) -> Bool) {
            self.canBegin = canBegin
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard !UIAccessibility.isVoiceOverRunning,
                  let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }

            let velocity = pan.velocity(in: pan.view?.window)
            let translation = pan.translation(in: pan.view?.window)
            let direction = velocity == .zero ? translation : velocity
            return abs(direction.x) > abs(direction.y) && canBegin(direction.x)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard !UIAccessibility.isVoiceOverRunning else { return false }

            // Reserve edge gestures for system and navigation transitions.
            if let window = touch.view?.window {
                let x = touch.location(in: window).x
                let edge = min(80, max(22, window.bounds.width / 6))
                if x <= edge || x >= window.bounds.width - edge { return false }
            }

            var current = touch.view
            while let view = current {
                if view is TabBarNativeView || view is UIControl
                    || view is UINavigationBar || view is UISearchBar
                    || view is UITextView {
                    return false
                }
                if let scrollView = view as? UIScrollView, ownsHorizontalPan(scrollView) {
                    return false
                }
                current = view.superview
            }
            return true
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            // A vertical scroll view may keep its own pan recognizer.
            guard let scrollView = otherGestureRecognizer.view as? UIScrollView,
                  otherGestureRecognizer === scrollView.panGestureRecognizer else { return false }
            return !ownsHorizontalPan(scrollView)
        }

        private func ownsHorizontalPan(_ scrollView: UIScrollView) -> Bool {
            let insets = scrollView.adjustedContentInset
            return scrollView.isScrollEnabled && (
                scrollView.alwaysBounceHorizontal || scrollView.isPagingEnabled
                || scrollView.contentSize.width + insets.left + insets.right
                    > scrollView.bounds.width + 1
            )
        }
    }
}
