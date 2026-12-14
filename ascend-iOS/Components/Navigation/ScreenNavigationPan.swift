import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A directional full-width pan. Horizontal controls retain centre gestures;
/// the leading 16-point edge remains available for navigation.
final class ScreenNavigationPan: UIPanGestureRecognizer {
    var canStart: (() -> Bool)?
    var restrictionHitTest: ((CGPoint, UIEvent?) -> UIView?)?
    var direction: CGFloat = 1
    private var origin = CGPoint.zero
    private var accepted = false
    private var edge = false
    private var minimumMovement: CGFloat = 2

    override func reset() {
        super.reset()
        accepted = false
        edge = false
        minimumMovement = 2
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let view, let touch = touches.first, canStart?() == true else {
            state = .failed
            return
        }
        origin = touch.location(in: view)
        let leading = direction > 0 ? origin.x : view.bounds.width - origin.x
        edge = leading < 16
        if leading > view.bounds.width - 16 { state = .failed; return }
        var candidate = restrictionHitTest?(origin, event) ?? view.hitTest(origin, with: event)
        while let current = candidate, current !== view {
            if current is UIControl { minimumMovement = 10 }
            if !edge {
                if current is UISlider { state = .failed; return }
                if let scroll = current as? UIScrollView, scroll.isScrollEnabled,
                   scroll.alwaysBounceHorizontal || scroll.contentSize.width + scroll.adjustedContentInset.left
                   + scroll.adjustedContentInset.right > scroll.bounds.width + 1 {
                    state = .failed
                    return
                }
            }
            candidate = current.superview
        }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first, let view else { return }
        let point = touch.location(in: view)
        let x = (point.x - origin.x) * direction
        let y = abs(point.y - origin.y)
        var beginNow = false
        if !accepted {
            if edge {
                accepted = true
            } else if x < 0 {
                state = .failed
                return
            } else if hypot(x, y) > 10 {
                guard x >= y else { state = .failed; return }
                accepted = true
                beginNow = true
            } else if y > 2 && y > abs(x) * 2 {
                state = .failed
                return
            } else if x > minimumMovement && x > y * 2 {
                accepted = true
                beginNow = true
            }
        }
        if accepted {
            super.touchesMoved(touches, with: event)
            if beginNow && state == .possible { state = .began }
        }
    }
}
