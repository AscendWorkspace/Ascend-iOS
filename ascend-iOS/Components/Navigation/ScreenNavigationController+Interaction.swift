import UIKit
import QuartzCore

extension ScreenNavigationController {
    @objc func handlePan(_ recognizer: UIPanGestureRecognizer) {
        let width = max(1, view.bounds.width)
        let translation = recognizer.translation(in: view).x * direction
        let velocity = recognizer.velocity(in: view).x * direction
        let time = CACurrentMediaTime()
        switch recognizer.state {
        case .began:
            guard stack.count > 1 else { return }
            if let active {
                guard running?.curve.target == 0 else { return }
                interruptMotion()
                // A caught push starts its pop from zero; a returning pop keeps its current phase.
                dragBase = active.isPush ? 0 : state.value
            } else {
                beginTransition(top: stack[stack.count - 1], bottom: stack[stack.count - 2], initial: 0)
                dragBase = 0
            }
            dragTarget = min(1, max(0, dragBase))
            tracker = ScreenPopTracker(width: width)
            tracker?.record(time: time, translation: translation, velocity: velocity, changed: false)
            updateAppearance(toward: 1, animated: true)
            trackFinger()
        case .changed:
            guard tracker != nil else { return }
            dragTarget = min(1, max(0, dragBase + translation / width))
            tracker?.record(time: time, translation: translation, velocity: velocity, changed: true)
            trackFinger()
        case .ended:
            guard var tracker else { return }
            tracker.record(time: time, translation: translation, velocity: velocity, changed: false)
            let decision = tracker.release(progress: dragTarget, velocity: velocity)
            self.tracker = nil
            settle(to: decision.finish ? 1 : 0, spring: .release, velocity: decision.velocity, continuing: true)
        case .cancelled, .failed:
            guard tracker != nil else { return }
            tracker = nil
            settle(to: 0, spring: .tap, velocity: 0, continuing: true)
        default: break
        }
    }

    private func trackFinger() {
        if UIAccessibility.isReduceMotionEnabled { return }
        startDisplayLink()
    }

    func startDisplayLink() {
        guard trackingLink == nil else { return }
        let proxy = ScreenNavigationDisplayLinkTarget(owner: self)
        let link = CADisplayLink(target: proxy, selector: #selector(ScreenNavigationDisplayLinkTarget.tick(_:)))
        let maximum = Float(view.window?.screen.maximumFramesPerSecond ?? 60)
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: maximum, preferred: maximum)
        trackingTime = nil
        trackingLink = link
        link.add(to: .main, forMode: .common)
    }

    fileprivate func trackingFrame(_ link: CADisplayLink) {
        if let running, tracker == nil {
            updateSwipeStatusBar(running.curve.state(at: elapsed(running)).value)
            return
        }
        guard tracker != nil else { stopTracking(); return }
        let dt = trackingTime.map { CGFloat(link.timestamp - $0) } ?? 0
        trackingTime = link.timestamp
        state = ScreenNavigationSpring.tracking.step(state, toward: dragTarget, dt: dt, clampAtTarget: true)
        apply(state.value)
        if state.isResting(at: dragTarget) {
            state = .init(value: dragTarget)
            apply(dragTarget)
        }
    }

    func stopTracking() {
        trackingLink?.invalidate()
        trackingLink = nil
        trackingTime = nil
    }

    private func presentedHit(_ controller: UIViewController, point: CGPoint, event: UIEvent?) -> UIView? {
        let screen = controller.view!
        var local = view.convert(point, to: screen)
        if let presented = screen.layer.presentation() {
            local.x -= presented.position.x - screen.layer.position.x
            local.y -= presented.position.y - screen.layer.position.y
        }
        return screen.hitTest(local, with: event)
    }

    func gestureHitTest(_ point: CGPoint, event: UIEvent?) -> UIView? {
        if let capsule = barFlight?.restrictionView(at: point) { return capsule }
        if let active { return presentedHit(active.top, point: point, event: event) }
        return stack.last.flatMap { presentedHit($0, point: point, event: event) }
    }

    func transitionHitTest(_ point: CGPoint, event: UIEvent?) -> UIView? {
        guard let active else {
            // A Back press is another navigation transition, not an ordinary
            // bar interaction. Keep the existing renderer for the ensuing pop.
            if let back = barFlight?.lingeringBackHit(at: point, event: event) { return back }
            // During a glass linger the original control, not the flight's
            // transparent forwarding button, must receive a new press.
            if barFlight?.handOverIfNeeded(at: point, event: event) == true,
               let destination = stack.last {
                return presentedHit(destination, point: point, event: event)
            }
            return nil
        }
        if tracker == nil, let running {
            // Like Telegram's back hole, the incoming back action can reverse a push.
            if running.curve.target == 0, let back = barFlight?.backHit(at: point) { return back }
            if elapsed(running) >= 0.25 {
                let heading = running.curve.target == 0 ? active.top : active.bottom
                if let hit = barFlight?.destinationHit(at: point) { return hit }
                return presentedHit(heading, point: point, event: event) ?? view
            }
        }
        return view
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan, pan.numberOfTouches == 0 else { return true }
        let v = pan.velocity(in: view)
        let x = v.x * direction
        return stack.count > 1 && x >= 4 && !(abs(v.y) > 4 && abs(v.y) > abs(x) * 2.5)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        gestureRecognizer === pan && otherGestureRecognizer is UIPanGestureRecognizer && !(otherGestureRecognizer is ScreenNavigationPan)
    }
}

private final class ScreenNavigationDisplayLinkTarget: NSObject {
    weak var owner: ScreenNavigationController?
    init(owner: ScreenNavigationController) { self.owner = owner }
    @objc func tick(_ link: CADisplayLink) {
        guard let owner else { link.invalidate(); return }
        owner.trackingFrame(link)
    }
}
