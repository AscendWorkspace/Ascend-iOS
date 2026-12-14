import UIKit
import QuartzCore

extension ScreenNavigationBarFlight {
    /// Shared pulse clock for both a matched platter and a returning standalone
    /// platter. The model transform stays at identity throughout the keyframes.
    @MainActor
    final class PlatterPulse {
        private var pulse: ScreenNavigationScalePulse?
        private var start: CFTimeInterval = 0
        private var awaitingCommit = false
        private var generation = 0
        private static let animationKey = "ascend.bar.scalePulse"

        var isAnimating: Bool { pulse != nil }

        func animate(on layer: CALayer, size: CGSize, continuing: Bool,
                     amplitude: CGFloat = 1, settled: @escaping () -> Void) {
            guard !UIAccessibility.isReduceMotionEnabled, size.width > 0, size.height > 0 else { return }
            let now = CACurrentMediaTime()
            let oldAnimation = layer.animation(forKey: Self.animationKey)
            let current: (scale: CGSize, velocity: CGSize)
            if let pulse {
                let elapsed: CFTimeInterval
                if let oldAnimation, oldAnimation.beginTime > 0 {
                    elapsed = max(0, layer.convertTime(now, from: nil) - oldAnimation.beginTime)
                } else {
                    elapsed = awaitingCommit ? 0 : max(0, now - start)
                }
                current = pulse.state(at: elapsed)
            } else {
                current = (CGSize(width: 1, height: 1), .zero)
            }
            let hadPendingCommit = awaitingCommit && (oldAnimation?.beginTime ?? 0) == 0
            let next = ScreenNavigationScalePulse(size: size,
                                                 initialScale: current.scale,
                                                 initialVelocity: current.velocity)
            generation += 1
            let token = generation
            pulse = next
            start = now
            awaitingCommit = !continuing || hadPendingCommit
            let times = next.sampleTimes
            let animation = CAKeyframeAnimation(keyPath: "transform")
            animation.values = times.map { time in
                let scale = next.state(at: time).scale
                return NSValue(caTransform3D: CATransform3DMakeScale(
                    1 + (scale.width - 1) * amplitude,
                    1 + (scale.height - 1) * amplitude, 1))
            }
            animation.keyTimes = times.map { NSNumber(value: $0 / next.duration) }
            animation.duration = next.duration
            animation.calculationMode = .linear
            animation.fillMode = .backwards
            if !awaitingCommit { animation.beginTime = layer.convertTime(now, from: nil) }

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            CATransaction.setCompletionBlock { [weak self] in
                guard let self, self.generation == token else { return }
                self.pulse = nil
                self.awaitingCommit = false
                settled()
            }
            layer.transform = CATransform3DIdentity
            layer.add(animation, forKey: Self.animationKey)
            CATransaction.commit()
        }
    }
}
