import UIKit
import QuartzCore

extension ScreenNavigationController {
    func displayCornerRadius() -> CGFloat {
        guard let window = view.window else { return 0 }
        let screen = window.screen
        let size = window.bounds.size
        let display = screen.bounds.size
        guard abs(min(size.width, size.height) - min(display.width, display.height)) < 1,
              abs(max(size.width, size.height) - max(display.width, display.height)) < 1 else { return 0 }
        // The same display-radius lookup used by Telegram's native reference tools.
        let key = "_displayCornerRadius"
        guard screen.responds(to: NSSelectorFromString(key)),
              let value = screen.value(forKey: key) as? NSNumber else { return 0 }
        return max(0, CGFloat(value.doubleValue))
    }

    func restoreCorners() {
        for state in cornerStates {
            state.screen.layer.cornerRadius = state.radius
            state.screen.layer.cornerCurve = state.curve
            state.screen.clipsToBounds = state.clips
        }
        cornerStates.removeAll()
    }

    private func geometry(_ progress: CGFloat) -> ScreenNavigationGeometry {
        ScreenNavigationGeometry(progress: progress, width: view.bounds.width,
                                 scale: view.window?.screen.scale ?? traitCollection.displayScale,
                                 direction: direction)
    }

    func apply(_ progress: CGFloat) {
        guard let active else { return }
        let g = geometry(progress)
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        active.top.view.layer.position = CGPoint(x: center.x + g.topX, y: center.y)
        active.bottom.view.layer.position = CGPoint(x: center.x + g.bottomX, y: center.y)
        shadow.layer.position = CGPoint(x: center.x + g.topX, y: center.y)
        dim.layer.bounds = CGRect(x: 0, y: 0, width: g.dimWidth, height: view.bounds.height)
        dim.layer.position = CGPoint(x: g.dimX + g.dimWidth / 2, y: center.y)
        dim.layer.opacity = Float(g.dimAlpha)
        CATransaction.commit()
        if tracker != nil { updateSwipeStatusBar(progress) }
    }

    func updateSwipeStatusBar(_ progress: CGFloat) {
        guard let active else { return }
        let controller = progress >= 0.3 ? active.bottom : active.top
        if statusBarController !== controller {
            statusBarController = controller
            setNeedsStatusBarAppearanceUpdate()
        }
    }

    func settle(to target: CGFloat, spring: ScreenNavigationSpring, velocity: CGFloat, continuing: Bool) {
        guard let active else { return }
        stopTracking()
        updateAppearance(toward: target, animated: !UIAccessibility.isReduceMotionEnabled)
        if target == 1, stack.last === active.top {
            stack.removeLast()
        }
        if UIAccessibility.isReduceMotionEnabled || view.bounds.width <= 0 {
            barFlight?.restore()
            barFlight = nil
            finish(at: target)
            return
        }
        state.velocity = velocity
        let curve = ScreenNavigationCurve(initial: state, target: target, spring: spring,
                                          clamps: spring.dampingRatio < 1)
        let start = CACurrentMediaTime()
        running = RunningCurve(curve: curve, start: start, atCommit: !continuing)
        animationGeneration += 1
        let generation = animationGeneration
        if curve.duration <= 0 {
            barFlight?.switchToTop(target == 0, continuing: continuing)
            finish(at: target)
            return
        }
        let layouts = curve.samples.map { geometry($0) }
        let center = CGPoint(x: view.bounds.midX, y: view.bounds.midY)
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, self.animationGeneration == generation else { return }
            self.finish(at: target)
        }
        apply(target)
        func install(_ layer: CALayer, key: String, values: [Any]) {
            let animation = CAKeyframeAnimation(keyPath: key)
            animation.values = values
            animation.keyTimes = curve.keyTimes
            animation.duration = curve.duration
            // Initial motion starts at the commit, not at the time Swift entered this method.
            if continuing { animation.beginTime = layer.convertTime(start, from: nil) }
            animation.calculationMode = .linear
            animation.fillMode = .backwards
            layer.add(animation, forKey: "ascend.navigation." + key)
        }
        func point(_ x: CGFloat) -> NSValue { NSValue(cgPoint: CGPoint(x: x, y: center.y)) }
        install(active.top.view.layer, key: "position", values: layouts.map { point(center.x + $0.topX) })
        install(active.bottom.view.layer, key: "position", values: layouts.map { point(center.x + $0.bottomX) })
        install(shadow.layer, key: "position", values: layouts.map { point(center.x + $0.topX) })
        install(dim.layer, key: "position", values: layouts.map { point($0.dimX + $0.dimWidth / 2) })
        install(dim.layer, key: "bounds", values: layouts.map {
            NSValue(cgRect: CGRect(x: 0, y: 0, width: $0.dimWidth, height: view.bounds.height))
        })
        install(dim.layer, key: "opacity", values: layouts.map { NSNumber(value: Double($0.dimAlpha)) })
        CATransaction.commit()
        // Separate transaction/clock: glass may still be animating when the screens settle.
        barFlight?.switchToTop(target == 0, continuing: continuing)
        startDisplayLink()
    }

    func elapsed(_ running: RunningCurve) -> CFTimeInterval {
        if let layer = active?.top.view.layer,
           let animation = layer.animation(forKey: "ascend.navigation.position"), animation.beginTime > 0 {
            return max(0, layer.convertTime(CACurrentMediaTime(), from: nil) - animation.beginTime)
        }
        return running.atCommit ? 0 : max(0, CACurrentMediaTime() - running.start)
    }

    /// Catch an in-flight transition at its presentation time, rather than restarting
    /// from a model-layer endpoint. Invalidates the previous completion.
    func interruptMotion() {
        animationGeneration += 1
        if let running {
            state = running.curve.state(at: elapsed(running))
            // Read the presented position, not the endpoint in the model layer.
            if let top = active?.top.view.layer.presentation(), view.bounds.width > 0 {
                state.value = (top.position.x - view.bounds.midX) / (view.bounds.width * direction)
            }
        }
        running = nil
        stopTracking()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        apply(state.value)
        removeMotionAnimations()
        CATransaction.commit()
    }

    func removeMotionAnimations() {
        guard let active else { return }
        for layer in [active.top.view.layer, active.bottom.view.layer, shadow.layer, dim.layer] {
            for key in ["position", "bounds", "opacity"] {
                layer.removeAnimation(forKey: "ascend.navigation." + key)
            }
        }
    }

}
